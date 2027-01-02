extends "res://scripts/skills/skill.gd"
## 连续喷射的锁定目标、喷流端点和本周期的实际命中者可以不同。
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")
const Slow = preload("res://scripts/skills/services/slow_service.gd")

var _trail := PackedVector2Array()
var _pools: Array[Vector2] = []

func _init() -> void:
	view_fields = ["jet_phase", "jet_target_id", "jet_tip", "jet_heading", "jet_band", "jet_started_tick"]

func on_spawn(sim) -> void:
	state.jet_heading = 0.0 if owner.team == 0 else PI
	on_interrupted(sim)

func on_interrupted(_sim) -> void:
	_trail = PackedVector2Array()
	state.jet_phase = "idle"
	state.jet_target_id = 0
	state.jet_tip = owner.pos
	state.jet_radius = 0.0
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

## 只有换敌才限转速。每步用新目标的实时方位算最短转角，射距随角度进度一起变化。
func _aim(goal: Vector2, dt: float) -> void:
	var offset: Vector2 = goal - owner.pos
	var radius := offset.length()
	var heading: float = state.jet_heading
	var desired := offset.angle() if radius > 0.00001 else heading
	if state.jet_phase != "sweep":
		state.jet_phase = "spray"
		state.jet_heading = desired
		state.jet_radius = radius
		state.jet_tip = goal
		return
	var delta := angle_difference(heading,desired)
	# 正后方两条路径等长，固定按阵营镜像，避免浮点误差决定方向。
	if is_equal_approx(absf(delta),PI):delta = PI if owner.team == 0 else -PI
	var limit := deg_to_rad(float(config.turn_degrees_per_second)) * dt
	var reached := absf(delta) <= limit + 0.00001
	var turn := delta if reached else signf(delta) * limit
	var start_radius: float = state.jet_radius
	var end_radius := radius if reached else lerpf(start_radius,radius,turn/delta)
	# 每个子段至多转 3°，同向换距只需一段径向泥迹。显示、命中和地表共用本步路径。
	var count := maxi(1,ceili(absf(turn)/deg_to_rad(3.0)))
	if count > 1:count = maxi(count,ceili(absf(end_radius-start_radius)))
	_trail.resize(count+1)
	for i in count:
		var t := float(i) / count
		_trail[i] = owner.pos + Vector2.from_angle(heading+turn*t) * lerpf(start_radius,end_radius,t)
	state.jet_heading = desired if reached else wrapf(heading+turn,-PI,PI)
	state.jet_radius = end_radius
	state.jet_tip = goal if reached else owner.pos + Vector2.from_angle(state.jet_heading) * end_radius
	_trail[count] = state.jet_tip
	if reached:state.jet_phase = "spray"

## 按喷流端点扫过的先后检查，每个伤害周期只保留首个交点。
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
	_aim(target.pos,ctx.dt)
	var victim: Dictionary = sim.by_id.get(state.crossed_id,{})
	if not can_target(sim,victim):
		state.crossed_id = 0
		victim = {}
	if victim.is_empty():
		for i in range(1,_trail.size()):
			state.crossed_id = _crossed(sim,_trail[i-1],_trail[i],target.id)
			if state.crossed_id != 0:
				victim = sim.by_id[state.crossed_id]
				break
	state.jet_target_id = target.id
	if victim.is_empty() and state.jet_phase == "spray":victim = target
	ctx.beam_trace = {"prev":previous,"pos":state.jet_tip,"victim":victim}
	if not _trail.is_empty():ctx.beam_trace.path = _trail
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
	if _trail.is_empty():return
	for i in range(1,_trail.size()):
		_paint_segment(sim,_trail[i-1],_trail[i],end)
	_trail = PackedVector2Array()

func _paint_segment(sim, start: Vector2, finish: Vector2, end: int) -> void:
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
