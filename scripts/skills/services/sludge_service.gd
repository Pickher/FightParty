extends RefCounted
## 旧的整格铺泥与 γ 清除接口按地图格工作。圆形泥迹在每格内用 4×4 个采样点，
## 画面和移动读取同一批点。双方分别计时，不用对方的淤泥提速。
const SCALE := 4
var cells: Dictionary = {}
var pixels: Dictionary = {}
var _ends: Array[Dictionary] = [{}, {}]
var _due: Dictionary = {}
var _melted: Dictionary = {}
var _melt_tick := -1
var emitters: Array = []

func clear() -> void:
	cells.clear()
	pixels.clear()
	for layer in _ends:layer.clear()
	_due.clear()
	_melted.clear()
	emitters.clear()

func snapshot() -> Dictionary:
	return {"scale":SCALE, "pixels":pixels.duplicate(), "end_ticks":_ends.duplicate(true)}

static func center(pixel: Vector2i) -> Vector2:
	return (Vector2(pixel) + Vector2(0.5, 0.5)) / SCALE

static func disk(sim, point: Vector2, radius: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var low := Vector2i(((point - Vector2.ONE * radius) * SCALE).floor())
	var high := Vector2i(((point + Vector2.ONE * radius) * SCALE).floor())
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			var pixel := Vector2i(x, y)
			var p := center(pixel)
			if p.distance_squared_to(point) <= radius * radius and p == sim.clamp_to_field(p):
				result.append(pixel)
	return result

func contains(team: int, point: Vector2) -> bool:
	return _ends[team].has(Vector2i((point * SCALE).floor())) or cells.get(Vector2i(point.floor())) == team

func ally_speed(sim, unit: Dictionary) -> float:
	# 铺泥者按自身的覆盖率独立变速。其他同化者只检查脚下，不重复叠加。
	var stats = sim.definitions[unit.kind]
	if stats.layer != "ground" or not stats.has_tag("assimilator") or stats.skills.has("sludge_trail") or sim.is_structure(unit):
		return 1.0
	if not contains(unit.team, unit.pos):return 1.0
	# 技能指定的泥上移速替代通用加成，过载和减速仍按原倍率结算。
	var skill: Dictionary = stats.skills.get("sludge_positioning",
		stats.skills.get("sludge_ambush", stats.skills.get("assimilated", {})))
	if skill.has("sludge_speed"):
		return float(skill.sludge_speed) / float(stats.speed)
	return float(sim.rules.get("sludge_speed_multiplier", 1.0))

func record_death(sim, unit: Dictionary, event: Dictionary) -> void:
	# 仅在死亡当步标记，其他单位稍后留下的死亡淤泥不能追溯改变资格。
	var enemy := 1 - int(unit.team)
	if sim.definitions[unit.kind].layer != "ground" or not sim.has_tag(unit, "biological"):return
	event.merge({"kind":unit.kind, "tick":sim.tick, "biological":true})
	if contains(enemy, unit.pos):event.sludge_team = enemy

func coverage(sim, team: int, point: Vector2, radius: float) -> float:
	if _ends[team].is_empty() and cells.is_empty():return 0.0
	var samples := disk(sim, point, radius)
	var count := 0
	for pixel in samples:
		if _ends[team].has(pixel) or cells.get(pixel / SCALE) == team:
			count += 1
	return float(count) / maxi(1, samples.size())

## 每个单位先按步初地表定速，等碰撞和绕行确定实际位移后再铺泥。
func after_movement(sim, moves: Dictionary) -> void:
	for emitter in emitters:
		emitter.spread(sim, moves.get(emitter.owner.id, emitter.owner.pos))
	emitters.clear()

func was_melted(pixel: Vector2i, tick: int) -> bool:
	return _melt_tick == tick and _melted.has(pixel / SCALE)

func paint(team: int, pixel: Vector2i, end_tick: int, tick: int) -> void:
	if was_melted(pixel, tick):return
	var previous: int = _ends[team].get(pixel, -1)
	if previous >= end_tick:return
	# 反复覆盖只延长寿命。到旧期限时再排下次检查，不为静止单位逐步堆计时器。
	if previous < 0:
		_schedule(team, pixel, end_tick)
	_ends[team][pixel] = end_tick
	# 俯视图优先保留玩家一侧的颜色，隐藏敌军时不会在我方地表漏出空洞。
	pixels[pixel] = 0 if _ends[0].has(pixel) else 1

func _schedule(team: int, pixel: Vector2i, end_tick: int) -> void:
	if not _due.has(end_tick):_due[end_tick] = {}
	_due[end_tick][Vector3i(pixel.x, pixel.y, team)] = true

func expire(tick: int) -> void:
	if not _due.has(tick):return
	var batch: Dictionary = _due[tick]
	_due.erase(tick)
	for key in batch:
		var pixel := Vector2i(key.x, key.y)
		var team: int = key.z
		var end_tick: int = _ends[team].get(pixel, -1)
		if end_tick < 0:continue
		if end_tick > tick:
			_schedule(team, pixel, end_tick)
			continue
		_ends[team].erase(pixel)
		if _ends[1 - team].has(pixel):
			pixels[pixel] = 1 - team
		else:
			pixels.erase(pixel)

## 落点周围整格（含四角）两方都清。记录本步清理范围，阻止随后死亡的单位立即盖回。
func melt(point: Vector2, size: int, tick: int) -> void:
	if tick != _melt_tick:
		_melted.clear()
		_melt_tick = tick
	var corner := Vector2i(point.floor()) - Vector2i.ONE * floori(size * 0.5)
	for x in size:
		for y in size:
			var cell := corner + Vector2i(x,y)
			cells.erase(cell)
			_melted[cell] = true
			for dx in SCALE:
				for dy in SCALE:
					var pixel := cell * SCALE + Vector2i(dx, dy)
					pixels.erase(pixel)
					for layer in _ends:layer.erase(pixel)
