extends RefCounted
## 验尸官只读取战斗快照。活体由原单位表现，遗体在回收成功后才切换成吊挂替身。
const KIND := "assimilator_coroner"
const MODEL := "res://assets/models/assimilator_coroner/assimilator_coroner.glb"
const CARGO := "res://assets/models/expedition_assault/expedition_assault.glb"
const RIG := "res://scripts/visuals/assimilator_coroner.gd"
const Motion := preload("res://scripts/visuals/capture_motion.gd")
const Fog := preload("res://scripts/visuals/coroner_fog.gd")
const SCALE := .87 # 翼展约 1.7 格，躯干与碰撞圈相近。
var entries := {}
var clouds := {}
var _fallen := {}

func active() -> bool:
	return not entries.is_empty() or not clouds.is_empty()

func _discard(nodes: Dictionary, keep: Dictionary) -> void:
	for id in nodes.keys():
		if keep.has(id):continue
		var actor: Node3D = nodes[id].actor
		actor.hide()
		actor.queue_free()
		nodes.erase(id)

func reset() -> void:
	_discard(entries,{})
	_discard(clouds,{})
	_fallen.clear()

func observe(events: Array, before: Dictionary, game) -> void:
	for event in events:
		if event.type != "death":continue
		var old: Dictionary = before.get(event.id,{})
		if old.get("kind") != KIND or game._hidden_team(old.team):continue
		_fallen[event.id] = {"pos":event.pos,"team":old.team,"tick":game.sim.tick}

func _entry(scene: Node3D, id: int, team: int) -> Dictionary:
	if not entries.has(id):
		var actor = load(RIG).new()
		scene.add_child(actor)
		actor.setup()
		actor.skin.set_shader_parameter("battle_highlight",1.)
		entries[id] = {"actor":actor,"heading":0. if team == 0 else PI,"victim":0,"settle":-1.}
	return entries[id]

func _place(entry: Dictionary, pos: Vector2, view) -> void:
	var point: Vector2 = view.point(pos)
	var basis := Basis(Vector3.UP,PI*.5-float(entry.heading))
	entry.actor.transform = Transform3D(basis.scaled(Vector3.ONE*view.pixels(SCALE)),Vector3(point.x,0.,point.y))

# 施法冷却从出舌步开始。命中和释放用实际结算步，近距离不能仍按满射程播放。
func _capture(entry: Dictionary, unit: Dictionary, pos: Vector2, game, alpha: float, frame: float, rate: float, plates: Dictionary, view) -> bool:
	var sim = game.sim
	var release: int = unit.tongue_release_tick
	if unit.tongue_busy:
		entry.victim = unit.tongue_target_id
	elif sim.tick < release or frame >= release+.25*rate or unit.carry_phase not in ["idle","retrieve"]:
		entry.victim = 0
	if entry.victim == 0:return false
	var target: Dictionary = sim.by_id.get(entry.victim,{})
	if target.is_empty() or not game._unit_visible(target):
		entry.victim = 0
		return false
	var skill: Dictionary = sim.catalog[KIND].skills.capture_tongue
	var start := int(unit.tongue_ready_tick)-ceili(skill.cooldown*rate)
	var hit: int = unit.tongue_hit_tick
	# 地面单位到达抛物线顶点就松开吸盘，剩余行程由目标自行完成。
	var to: Vector2 = target.prev.lerp(target.pos,alpha) if frame < release else unit.tongue_land
	# 远征军步兵的斜投影以脚底定位，吸盘落在躯干迎面一侧。
	var radius: float = sim.body_radius(target)
	if target.kind in ["expedition_assault","expedition_medic","expedition_demolisher"]:
		to.y -= radius*.74
	var lift := Motion.offset(Motion.progress(target,sim,alpha))
	var offset := to+Vector2(lift.x,lift.z)-pos
	var height := 1.62 if sim.catalog[target.kind].layer == "air" else 1.16+lift.y/SCALE
	if not offset.is_zero_approx():entry.heading = offset.angle()
	var contact := Vector3(0.,height,maxf(0.,offset.length()-radius*.68)/SCALE)
	# Prefer a skinned attachment when the target has supplied it this frame.
	if plates.has(target.id):
		var plate: Vector3 = plates[target.id]
		var delta: Vector2 = Vector2(plate.x,plate.z)-view.point(pos)
		if not delta.is_zero_approx():entry.heading = delta.angle()
		contact = Vector3(0.,plate.y,delta.length())/view.pixels(SCALE)
	entry.actor.cast_live((frame-start)/rate,(hit-start)/rate,(release-hit)/rate,contact,Vector3.FORWARD)
	return true

func _corpse(entry: Dictionary, unit: Dictionary, pos: Vector2, sim, frame: float, rate: float) -> bool:
	var actor = entry.actor
	var skill: Dictionary = sim.catalog[KIND].skills.corpse_carrier
	var phase: String = unit.carry_phase
	if phase in ["hook","pickup","retract"]:
		var corpse: Dictionary = sim.assimilation.corpses.get(unit.corpse_id,{})
		if corpse.is_empty():return false
		var offset: Vector2 = corpse.pos-pos
		if not offset.is_zero_approx():entry.heading = offset.angle()
		var retract := ceili(skill.retract_seconds*rate)
		var start := int(unit.corpse_hook_ready_tick)-ceili(skill.cooldown*rate)
		var hit: int = unit.transfer_until_tick
		if phase == "retract":hit -= retract
		if phase == "pickup":
			# 能量不足时在近身拾取的时间内完成探舌和抬升。
			start = hit-ceili(skill.pickup_seconds*rate)
			hit -= retract
		entry.settle = hit+retract
		actor.cast_corpse((frame-start)/rate,(hit-start)/rate,retract/rate,Vector3(0.,0.,offset.length()/SCALE))
		actor.cargo.visible = unit.carrying_corpse
		return true
	if not unit.carrying_corpse:
		entry.settle = -1.
		return false
	var age := (frame-float(entry.settle))/rate
	if phase == "deliver":
		var fraction := 1.-(float(unit.transfer_until_tick)-frame)/ceili(skill.delivery_seconds*rate)
		actor.sample("release",1.26*clampf(fraction,0.,1.))
	elif entry.settle >= 0. and age < .24:
		# 刚收至腹下时保留吸盘松脱和爪子合拢的尾帧。
		var retract: float = skill.retract_seconds
		actor.cast_corpse(retract+age,0.,retract,Vector3.ZERO)
	else:
		actor.sample("carry",fposmod(age-.24,2.4))
		actor.cargo.position.z -= actor.body.position.z
		actor.body.position.z = 0.
	return true

func _pose(entry: Dictionary, unit: Dictionary, pos: Vector2, game, alpha: float, frame: float, rate: float, plates: Dictionary, view) -> void:
	var actor = entry.actor
	var motion: Vector2 = unit.pos-unit.prev
	if not motion.is_zero_approx():entry.heading = motion.angle()
	var skill: Dictionary = game.sim.catalog[KIND].skills.defensive_fog
	var fog_age := (frame-float(unit.fog_ready_tick)+ceili(skill.cooldown*rate))/rate
	var vent: bool = unit.fog_ready_tick > 0 and fog_age >= 0. and fog_age < .74
	var hit_age := (frame-float(unit.last_hit_tick))/rate
	var t := frame/rate+float(unit.id)*.37
	if _capture(entry,unit,pos,game,alpha,frame,rate,plates,view) or _corpse(entry,unit,pos,game.sim,frame,rate):
		if vent:actor.pulse_fog(fog_age)
	elif vent:
		actor.vent(fog_age)
	elif not motion.is_zero_approx():
		actor.sample("move",fposmod(t,1.6))
		actor.body.position.z = 0.
	elif hit_age >= 0. and hit_age < .7:
		actor.sample("hit",hit_age)
	else:
		actor.sample("idle",fposmod(t,2.4))

# 雾区属于战场，施法者移动、死亡或离开镜头均不改变雾心和持续时间。
func _fog(scene: Node3D, game, view, bounds: Rect2, frame: float, rate: float) -> void:
	var keep := {}
	for area in game.sim.skill_areas:
		if area.config.get("effect") != "defensive_fog" or game._hidden_team(area.team):continue
		if not bounds.has_point(area.pos) or game.sim.tick >= area.expires_tick:continue
		var id: int = area.source_id
		keep[id] = true
		if not clouds.has(id):
			var mist := Fog.new()
			scene.add_child(mist)
			mist.setup()
			if entries.has(id):mist.rotation.y = PI*.5-float(entries[id].heading)
			clouds[id] = {"actor":mist}
		var actor = clouds[id].actor
		var point: Vector2 = view.point(area.pos)
		actor.position = Vector3(point.x,0.,point.y)
		actor.sample(maxf(0.,(frame-area.born)/rate),view.pixels(area.config.radius),area.config.duration)
	_discard(clouds,keep)

func sync(scene: Node3D, units: Array, game, view, alpha: float, plates := {}) -> void:
	var sim = game.sim
	if units.is_empty() and not active() and _fallen.is_empty() and not sim.get("skill_areas"):return
	if not ResourceLoader.exists(MODEL) or not ResourceLoader.exists(CARGO):return
	var rate := float(sim.rules.tick_rate)
	# 命中步内原目标已从 prev 开始牵引，所以 alpha=0 时吸盘必须已经贴上。
	var frame := float(sim.tick)+alpha
	var bounds: Rect2 = game._camera_rect().grow(2.5)
	var keep := {}
	for unit in units:
		if not game._unit_visible(unit):continue
		var pos: Vector2 = unit.prev.lerp(unit.pos,alpha)
		if not bounds.has_point(pos):
			if not unit.tongue_busy and unit.carry_phase not in ["hook","retract"]:continue
			if not bounds.grow(sim.catalog[KIND].skills.capture_tongue.range).has_point(pos):continue
		keep[unit.id] = true
		var entry := _entry(scene,unit.id,unit.team)
		_pose(entry,unit,pos,game,alpha,frame,rate,plates,view)
		_place(entry,pos,view)
	for id in _fallen.keys():
		var body: Dictionary = _fallen[id]
		var age := maxf(0.,(frame-body.tick)/rate)
		if age >= 2.2:
			_fallen.erase(id)
			continue
		if not bounds.has_point(body.pos) or game._hidden_team(body.team):continue
		keep[id] = true
		var entry := _entry(scene,id,body.team)
		entry.actor.sample("death",age)
		_place(entry,body.pos,view)
	_discard(entries,keep)
	_fog(scene,game,view,bounds,frame,rate)
