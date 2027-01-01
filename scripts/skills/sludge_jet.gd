extends "res://scripts/skills/skill.gd"
## 连续喷射的锁定目标、喷流端点和本周期的实际命中者可以不同。
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")
const Slow = preload("res://scripts/skills/services/slow_service.gd")

var _trail_start := Vector2.INF
var _pools: Array[Vector2] = []

func _init() -> void:
	view_fields = ["jet_phase", "jet_target_id", "jet_tip", "jet_band", "jet_started_tick"]

func on_spawn(sim) -> void:
	on_interrupted(sim)

func on_interrupted(_sim) -> void:
	_trail_start = Vector2.INF
	state.jet_phase = "idle"
	state.jet_target_id = 0
	state.jet_tip = owner.pos
	state.jet_band = ""
	state.jet_started_tick = -1
	state.crossed_id = 0
	state.pool_target = 0
	state.next_pool_tick = 0
	owner.locked_target_id = 0
	if owner.has("beam_state"):
		owner.beam_state.target_id = 0
		owner.beam_state.accumulator = 0.0

func can_target(sim, victim: Dictionary) -> bool:
	if victim.is_empty() or victim.hp <= 0 or victim.team == owner.team or sim.is_structure(victim):return false
	if sim.definitions[victim.kind].layer != "air" or sim.tick < victim.get("invulnerable_until_tick",0):return false
	return sim.sludge.contains(owner.team,owner.pos) and sim.is_visible_to(owner.team,victim) \
		and owner.pos.distance_squared_to(victim.pos) <= sim._weapon_stats(owner).range ** 2

func discovery_radius(sim, _value: float) -> float:
	return sim._weapon_stats(owner).range

func has_target_priority() -> bool:
	# 正在转向时不因优先级波动来回扫，目标消失或脱离射程仍会重新选敌。
	return state.jet_phase != "sweep"

func _attacks_mother(sim, victim: Dictionary) -> bool:
	var factories: Dictionary = sim.assimilation.factories
	if factories.is_empty():return false
	if factories.has(victim.get("locked_target_id",0)):return true
	# 多炮位载体可同时攻击不同目标，载体自身的锁定不能代表对地炮位。
	var skills: Dictionary = victim.get("skill_states",{})
	for mount in skills.get("independent_weapons",{}).get("mounts",[]):
		if factories.has(mount.locked_target_id):return true
	return factories.has(skills.get("gamma_wave",{}).get("target_id",0))

func target_priority(sim, victim: Dictionary) -> int:
	var forward := 1.0 if owner.team == 0 else -1.0
	if (victim.pos.x - owner.pos.x) * forward <= 0 or owner.pos.distance_to(victim.pos) <= config.near_range:return 5
	if _attacks_mother(sim,victim):return 4
	if sim.is_stunned(victim) and sim.tick < victim.get("tongue_immune_until_tick",0):return 3
	var weapon := _at_range(sim._weapon_stats(owner),owner.pos.distance_to(victim.pos))
	return 2 if victim.hp + victim.shield <= sim.expected_damage(weapon,victim) else 1

func _band(distance: float) -> String:
	if distance <= config.near_range:return "near"
	if distance <= config.mid_range:return "mid"
	return "far"

func _at_range(weapon: Dictionary, distance: float) -> Dictionary:
	var band := _band(distance)
	if band == "far":return weapon
	# 射程和命中方式沿用本步武器。只替换这一发的伤害，不改兵种共享模板。
	var adjusted := weapon.duplicate()
	adjusted.damage = config[band + "_damage"]
	adjusted.bonus = {"heavy":config[band + "_heavy_bonus"]}
	return adjusted

## 25 格/秒的端点可能一步跨过整架飞机，检查完整线段。每个伤害周期只保留首个交点。
func _crossed(sim, start: Vector2, finish: Vector2, target_id: int) -> int:
	var length := start.distance_to(finish)
	if length <= 0.00001:return 0
	var direction := (finish-start)/length
	var best := INF
	var result := 0
	for candidate in sim.visible_enemies_near(start.lerp(finish,0.5),length*0.5+sim.max_body_radius,owner.team):
		if candidate.id == target_id or candidate.id == state.jet_target_id or not can_target(sim,candidate):continue
		var offset: Vector2 = candidate.pos - start
		var radius: float = sim.body_radius(candidate)
		var half_chord := radius * radius - direction.cross(offset) ** 2
		if half_chord < 0.0:continue
		var center := offset.dot(direction)
		var first := maxf(0.0,center-sqrt(half_chord))
		if first > length or center+sqrt(half_chord)<0.0:continue
		if first < best or (first == best and candidate.id < result):
			result = candidate.id
			best = first
	return result

func before_action(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if not ctx.weapon_engaged or sim.is_interfered(owner) or not can_target(sim,ctx.target):
		on_interrupted(sim)
		ctx.handled = true
		return
	var target: Dictionary = ctx.target
	if state.jet_phase == "idle":
		state.jet_started_tick = sim.tick
		state.jet_tip = target.pos
	elif state.jet_target_id != target.id:
		state.jet_phase = "sweep"
	var previous: Vector2 = state.jet_tip
	var tip: Vector2 = target.pos
	var victim: Dictionary = sim.by_id.get(state.crossed_id,{})
	if not can_target(sim,victim):
		state.crossed_id = 0
		victim = {}
	if state.jet_phase == "sweep":
		tip = previous.move_toward(target.pos,config.sweep_speed * ctx.dt)
		_trail_start = previous
		if victim.is_empty():
			state.crossed_id = _crossed(sim,previous,tip,target.id)
			victim = sim.by_id.get(state.crossed_id,{})
	state.jet_target_id = target.id
	state.jet_tip = tip
	state.jet_phase = "spray" if tip == target.pos else "sweep"
	if victim.is_empty() and state.jet_phase == "spray":victim = target
	ctx.beam_trace = {"prev":previous,"pos":tip,"victim":victim}
	if not victim.is_empty():
		var distance: float = owner.pos.distance_to(victim.pos)
		ctx.weapon = _at_range(ctx.weapon,distance)
		state.jet_band = _band(distance)
	else:
		state.jet_band = ""
	# 与常规铺泥者一起在位移结算后写地表，不让本步较晚行动的管虫提前利用新泥。
	sim.sludge.emitters.append(self)

func on_hit(ctx: Dictionary) -> void:
	if ctx.weapon.get("id") != id:return
	var sim = ctx.sim
	var victim: Dictionary = ctx.victim
	state.crossed_id = 0
	var scale: float = config.massive_speed_multiplier if sim.has_tag(victim,"massive") else config.speed_multiplier
	Slow.queue_hit(sim,victim,{"speed_multiplier":scale,"duration":config.duration},ctx.pending_slows)
	if state.pool_target != victim.id or sim.tick >= state.next_pool_tick:
		_pools.append(victim.pos)
		state.pool_target = victim.id
		state.next_pool_tick = sim.tick + ceili(config.pool_interval * sim.rules.tick_rate)

func spread(sim, _point: Vector2) -> void:
	var end: int = sim.tick + ceili(config.sludge_duration * sim.rules.tick_rate)
	for point in _pools:
		for pixel in Sludge.disk(sim,point,config.pool_radius):
			sim.sludge.paint(owner.team,pixel,end,sim.tick)
	_pools.clear()
	if not _trail_start.is_finite():return
	var start := _trail_start
	_trail_start = Vector2.INF
	var finish: Vector2 = state.jet_tip
	if start.is_equal_approx(finish):return
	var radius: float = config.trail_width * 0.5
	var low := Vector2i(((start.min(finish)-Vector2.ONE*radius)*Sludge.SCALE).floor())
	var high := Vector2i(((start.max(finish)+Vector2.ONE*radius)*Sludge.SCALE).floor())
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			var pixel := Vector2i(x,y)
			var p := Sludge.center(pixel)
			if p != sim.clamp_to_field(p):continue
			var closest := Geometry2D.get_closest_point_to_segment(p,start,finish)
			if p.distance_squared_to(closest) <= radius*radius:sim.sludge.paint(owner.team,pixel,end,sim.tick)

func on_survived(ctx: Dictionary) -> void:
	# 本步后段 γ 冲击波可能清除脚下的泥，不能将半次喷射留到重新踏上淤泥时。
	if state.jet_phase != "idle" and not ctx.sim.sludge.contains(owner.team,owner.pos):
		on_interrupted(ctx.sim)
		for index in range(ctx.sim.active_beams.size()-1,-1,-1):
			if ctx.sim.active_beams[index].source_id == owner.id:
				ctx.sim.active_beams.remove_at(index)
				break
