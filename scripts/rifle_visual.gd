# Presentation only: observes units/events, never writes simulation state.
extends RefCounted
const ASSAULT := "expedition_assault"
const FRAME_SCALE := 3.0 # 原枪兵的图集倍率。
# 远征军按站立模型高度标定。整帧另含透明边距、脱手武器与枪口焰。
const ASSAULT_HEIGHT := 1.90
const ASSAULT_DENSITY := 45.5
const ASSAULT_FRAME_SCALE := 192.0 / (ASSAULT_HEIGHT * ASSAULT_DENSITY)
const ASSAULT_COUNTS := {"idle":6, "move":10, "limp":14, "fire":8, "death":16, "burn":34, "corrode":27}
const ASSAULT_FPS := {"idle":6.0, "move":10.0/0.56, "limp":14.0/0.88, "fire":24.0, "death":16.0, "burn":10.0, "corrode":10.0}
const STRIDES := {"move":1.26, "limp":0.99}
const ASSAULT_TEXTURES := {
	"idle": preload("res://assets/units/expedition_assault/idle.png"),
	"move": preload("res://assets/units/expedition_assault/move.png"),
	"limp": preload("res://assets/units/expedition_assault/limp.png"),
	"fire": preload("res://assets/units/expedition_assault/fire.png"),
	"death": preload("res://assets/units/expedition_assault/death.png")
}
const TEXTURES := {
	"idle": preload("res://assets/units/rifle/idle.png"),
	"move": preload("res://assets/units/rifle/move.png"),
	"fire": preload("res://assets/units/rifle/fire.png"),
	"death": preload("res://assets/units/rifle/death.png")
}
const COUNTS := {"idle":6, "move":8, "fire":8, "death":16}
const FPS := {"idle":6.0, "move":12.0, "fire":24.0, "death":16.0}
const MIN_BURST := 0.66
var clock := 0.0
var poses: Dictionary = {}
var corpses: Array = []
var _carried: Dictionary = {}
# 两张较大的死亡图集在首次绘制时分别加载，离开战斗后释放。
var _death_textures: Dictionary = {}
# 只索引本步的表现快照，不能使用已移动/删去死者的模拟器空间桶。
const IMPACT_CELL := 4.0
var _event_before: Dictionary = {}
var _impact_buckets: Dictionary = {}
var _max_impact_radius := 0.0

static func frame_scale(kind: String) -> float:
	return ASSAULT_FRAME_SCALE if kind == ASSAULT else FRAME_SCALE

static func supports(kind: String) -> bool:
	return kind == "rifle" or kind == ASSAULT

func reset() -> void:
	clock = 0.0
	poses.clear()
	corpses.clear()
	_carried.clear()
	_death_textures.clear()
	_event_before = {}
	_impact_buckets.clear()
	_max_impact_radius = 0.0

func update(delta: float) -> void:
	clock += delta
	corpses = corpses.filter(func(c):
		if c.get("hold",false):return true
		match c.get("death_style","death"):
			"corrode": return true
			"burn": return clock - c.at < 3.7
			_: return clock - c.at < 1.4
	)

## 预约期间仍留在地面，吸附后保留朝向和死亡时间，掉落时只改变位置。
func sync_recovery(bodies: Dictionary) -> void:
	for id in _carried.keys():
		if not bodies.has(id):
			_carried.erase(id)
		elif not bodies[id].has("remaining_ticks"):
			corpses.append(_carried[id])
			_carried.erase(id)
	for index in range(corpses.size()-1,-1,-1):
		var corpse: Dictionary = corpses[index]
		if not corpse.has("id"):continue
		var body: Dictionary = bodies.get(corpse.id,{})
		if body.is_empty():
			if corpse.get("hold",false):corpses.remove_at(index)
			continue
		corpse.hold = true
		corpse.impulse = Vector2.ZERO
		corpse.pos = body.pos
		if body.has("remaining_ticks"):
			_carried[corpse.id] = corpses.pop_at(index)

## 只移交已完成腐蚀的身体。返回朝向和位置供转化衔接，不改变单位或战斗状态。
func take_corroded(id: int) -> Dictionary:
	for i in corpses.size():
		var corpse: Dictionary = corpses[i]
		if corpse.get("death_style") == "corrode" and corpse.id == id:
			if frame_for(ASSAULT,"corrode",clock-corpse.at) == ASSAULT_COUNTS.corrode-1:
				return corpses.pop_at(i)
			break
	return {}

func observe(units: Array, prune_missing: bool = true) -> void:
	var living: Dictionary = {}
	for unit in units:
		if not supports(unit.kind):
			continue
		living[unit.id] = true
		if not poses.has(unit.id):
			poses[unit.id] = {"direction":0 if unit.team == 0 else 4,"fire_at":-10.0,"state":"idle","since":clock}
		var pose: Dictionary = poses[unit.id]
		var motion: Vector2 = unit.pos - unit.prev
		var next_state := "idle"
		var shooting: bool = unit.kind == ASSAULT and unit.get("attack_phase", "") == "firing" and pose.state == "fire"
		if motion.length_squared() > 0.0001 and not shooting:
			next_state = "limp" if unit.kind == ASSAULT and unit.get("injured", false) else "move"
			pose.direction = direction(motion)
		elif pose.state == "fire":
			var hold := MIN_BURST
			# 保持锁定时跨过两轮之间的等待，避免枪口熄灭、横枪再瞄准。
			# 仅延长画面，轮次与射速仍由攻击事件决定。
			var target := int(unit.get("locked_target_id", 0))
			if target != 0 and target == int(unit.get("attack_target_id", 0)):
				var rate := float(unit.get("attack_rate", 1.0))
				if rate > 0.0:
					var cycle := (float(unit.get("attack_interval", 0.0)) + 0.10) / rate
					hold = maxf(hold, cycle + float(unit.get("attack_frame_dt", 0.0)))
			if clock - float(pose.fire_at) < hold:
				next_state = "fire"
		if pose.state != next_state:
			pose.state = next_state
			pose.since = clock
		if unit.kind == ASSAULT:
			# 从实际位移换算步频，受伤和小组行军的速度修正已在位移内。
			var rate := 1.0
			var dt := float(unit.get("attack_frame_dt", 0.0))
			if STRIDES.has(next_state) and dt > 0.0:
				var cycles := motion.length() / (dt * float(STRIDES[next_state]))
				rate = clampf(cycles * ASSAULT_COUNTS[next_state] / ASSAULT_FPS[next_state], 0.1, 1.6)
			elif next_state == "fire":
				rate = maxf(0.0, float(unit.get("attack_rate", 1.0)))
			# 变速时保持当前帧。同一个时刻重复采样不会推进动画。
			var previous := float(pose.get("rate", 1.0))
			if not is_equal_approx(previous, rate):
				pose.since = clock - (clock - float(pose.since)) * previous / rate if rate > 0.0 else clock
				pose.rate = rate
	if prune_missing:
		for id in poses.keys():
			if not living.has(id):
				poses.erase(id)

func direction(vector: Vector2) -> int:
	return posmod(roundi(vector.angle() / (PI / 4.0)),8)

## main 在补齐本步新生单位快照后、消费事件前调用一次。快照之后不再变动。
func prepare_events(before: Dictionary, _units: Array) -> void:
	_event_before = before
	_impact_buckets.clear()
	_max_impact_radius = 0.0
	for id in before:
		var unit: Dictionary = before[id]
		_max_impact_radius = maxf(_max_impact_radius,float(unit.get("body_radius",0.4)))
		var cell := Vector2i(floori(unit.pos.x/IMPACT_CELL),floori(unit.pos.y/IMPACT_CELL))
		if not _impact_buckets.has(cell):_impact_buckets[cell]=[]
		_impact_buckets[cell].append(unit)

func _record_impacts(event_data: Dictionary, before: Dictionary) -> void:
	var candidates: Array = []
	var splash := float(event_data.get("splash",0))
	var radius := maxf(_max_impact_radius,splash)
	var low := Vector2i(floori((event_data.to.x-radius)/IMPACT_CELL),floori((event_data.to.y-radius)/IMPACT_CELL))
	var high := Vector2i(floori((event_data.to.x+radius)/IMPACT_CELL),floori((event_data.to.y+radius)/IMPACT_CELL))
	# 未准备索引的旧调用仍然有效；超大范围改扫快照，避免遍历大量空桶。
	if not is_same(_event_before,before) or (high.x-low.x+1)*(high.y-low.y+1)>before.size():
		candidates=before.values()
	else:
		for x in range(low.x,high.x+1):
			for y in range(low.y,high.y+1):
				var bucket = _impact_buckets.get(Vector2i(x,y))
				if bucket!=null:candidates.append_array(bucket)
	var impulse: Vector2 = (event_data.to-event_data.from).normalized()
	for victim in candidates:
		var impact_radius: float = maxf(float(victim.get("body_radius",0.4)),splash)
		if victim.team != event_data.team and victim.pos.distance_to(event_data.to) <= impact_radius and poses.has(victim.id):
			poses[victim.id]["impact"] = impulse

func _attack_source(event_data: Dictionary, before: Dictionary) -> Dictionary:
	if event_data.has("source_id"):
		var unit: Dictionary = before.get(int(event_data.source_id),{})
		if not unit.is_empty() and unit.kind == event_data.kind and unit.team == event_data.team and poses.has(unit.id):return unit
		return {}
	# 旧战报按近似位置匹配，保留快照插入顺序及同位单位的选择规则。
	for id in before:
		var unit: Dictionary = before[id]
		if unit.kind == event_data.kind and unit.team == event_data.team and unit.pos.is_equal_approx(event_data.from) and poses.has(unit.id):return unit
	return {}

func event(event_data: Dictionary, before: Dictionary, _units: Array, revealed: bool) -> void:
	if event_data.type == "attack":
		_record_impacts(event_data,before)
	if event_data.type == "death" and before.has(event_data.id):
		var unit: Dictionary = before[event_data.id]
		if unit.team != 0 and not revealed:
			return
		var pose: Dictionary = poses.get(unit.id,{})
		var facing := int(pose.get("direction",0 if unit.team == 0 else 4))
		var impulse: Vector2 = pose.get("impact",-Vector2.from_angle(facing*PI/4.0))
		var corpse := {"pos":event_data.pos,"direction":facing,"at":clock,"impulse":impulse}
		if unit.kind == ASSAULT:
			corpse.kind = ASSAULT
			corpse.id = unit.id
			corpse.team = unit.team
			var style: String = event_data.get("death_style","death")
			corpse.death_style = style if style in ["burn","corrode"] else "death"
			if corpse.death_style != "death":
				corpse.impulse = Vector2.ZERO
		corpses.append(corpse)
	if event_data.type == "attack" and supports(event_data.kind):
		var unit := _attack_source(event_data,before)
		if not unit.is_empty():
			var pose: Dictionary = poses[unit.id]
			pose.direction = direction(event_data.to - event_data.from)
			pose.fire_at = clock
			if pose.state != "fire":
				pose.since = clock
			pose.state = "fire"

func assault_texture(state: String) -> Texture2D:
	if ASSAULT_TEXTURES.has(state):
		return ASSAULT_TEXTURES[state]
	if not _death_textures.has(state):
		_death_textures[state] = load("res://assets/units/expedition_assault/%s.png" % state)
	return _death_textures[state]

static func frame_for(kind: String, state: String, age: float) -> int:
	var count := int(ASSAULT_COUNTS[state] if kind == ASSAULT else COUNTS[state])
	var fps := float(ASSAULT_FPS[state] if kind == ASSAULT else FPS[state])
	var frame := int(maxf(0,age) * fps)
	return mini(frame,count-1) if state in ["death","burn","corrode"] else frame % count

func draw_frame(canvas: CanvasItem, point: Vector2, state: String, facing: int, age: float, size := 66.0, kind := "rifle") -> void:
	var frame := frame_for(kind,state,age)
	var texture: Texture2D = assault_texture(state) if kind == ASSAULT else TEXTURES[state]
	canvas.draw_texture_rect_region(texture,Rect2(point-Vector2(96,114.5)*size/192.0,Vector2.ONE*size),Rect2(frame*192,facing*192,192,192))

func draw_unit(canvas: CanvasItem, point: Vector2, unit: Dictionary, size: float = 66.0, heading := NAN) -> void:
	var pose: Dictionary = poses.get(unit.id,{"state":"idle","direction":0 if unit.team == 0 else 4,"since":clock})
	var facing := int(pose.direction)
	if not is_nan(heading) and not STRIDES.has(pose.state):
		facing = direction(Vector2.from_angle(heading))
	var age := (clock - float(pose.since)) * float(pose.get("rate", 1.0))
	draw_frame(canvas,point,pose.state,facing,age,size,unit.kind)

func draw_corpse(canvas: CanvasItem, point: Vector2, corpse: Dictionary, size: float = 66.0) -> void:
	var age: float = clock-float(corpse.at)
	var progress := clampf(age/0.72,0.0,1.0)
	var scale: float = size/66.0
	var offset: Vector2 = corpse.impulse * 32.0 * scale * (1.0-pow(1.0-progress,2))
	canvas.draw_circle(point+offset+Vector2(0,4)*scale,7.0*scale,Color(0.02,0.03,0.04,0.3))
	draw_frame(canvas,point+offset,corpse.get("death_style","death"),corpse.direction,age,size,corpse.get("kind","rifle"))
