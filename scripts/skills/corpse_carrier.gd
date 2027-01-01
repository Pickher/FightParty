extends "res://scripts/skills/skill.gd"
## 每具遗体只由一个验尸官搬运。吸附前继续腐败，吸附后收舌、返航、从后口交付。
func _init() -> void:
	view_fields = ["carry_phase", "corpse_id", "corpse_kind", "carrying_corpse", "factory_id",
		"transfer_until_tick", "corpse_hook_ready_tick"]

func on_spawn(sim) -> void:
	state.corpse_hook_ready_tick = 0
	reset()
	sim.assimilation.carriers[owner.id] = self

func on_removed(sim) -> void:
	sim.assimilation.release(sim, self)
	sim.assimilation.carriers.erase(owner.id)

func reset() -> void:
	state.carry_phase = "idle"
	state.corpse_id = 0
	state.corpse_kind = ""
	state.carrying_corpse = false
	state.factory_id = 0
	state.transfer_until_tick = 0

func reserve(corpse: Dictionary, factory_id: int) -> void:
	corpse.carrier_id = owner.id
	state.corpse_id = corpse.id
	state.corpse_kind = corpse.kind
	state.factory_id = factory_id
	if state.carry_phase in ["retract","hook","pickup"]:return
	state.carry_phase = "return" if state.carrying_corpse else "retrieve"
	state.transfer_until_tick = 0

## 空载时，只有尚未开始拾取的泥上预约可以让位给活体捕获。
func busy_for_hook(sim) -> bool:
	if state.corpse_id == 0:return false
	var body: Dictionary = sim.assimilation.corpses.get(state.corpse_id,{})
	return state.carry_phase != "retrieve" or not body.get("on_sludge",false)

func movement_multiplier(sim) -> float:
	return float(config.loaded_speed) / sim.definitions[owner.kind].speed if state.carrying_corpse else 1.0

func _flight_ticks(sim, distance: float) -> int:
	return maxi(1,ceili(distance * sim.rules.tick_rate / config.tongue_speed))

## 飞到最早能出舌的位置即可，目标身边有敌兵时不必贴身。
func _approach(body: Dictionary, reach: float) -> Vector2:
	var distance: float = owner.pos.distance_to(body.pos)
	return owner.pos.move_toward(body.pos,maxf(0.0,distance-reach))

func can_rescue(sim, body: Dictionary, threats: Array) -> bool:
	var hook := can_pay_energy(sim)
	var reach: float = config.range if hook else config.pickup_radius
	var point := _approach(body,reach)
	var travel: float = owner.pos.distance_to(point)
	var speed: float = sim._march_speed(owner)
	if travel > 0 and speed <= 0:return false
	var arrival: int = sim.tick + (ceili(travel * sim.rules.tick_rate / speed) if travel > 0 else 0)
	if hook:
		arrival = maxi(arrival,state.corpse_hook_ready_tick) + _flight_ticks(sim,point.distance_to(body.pos))
	else:
		arrival += ceili(config.pickup_seconds * sim.rules.tick_rate)
	if arrival >= body.expires_tick:return false
	# 只检查实际需要飞过的线段，舌头本身通过防空区不受伤。
	for threat in threats:
		var closest: Vector2 = owner.pos if travel == 0 else Geometry2D.get_closest_point_to_segment(threat.pos,owner.pos,point)
		if closest.distance_squared_to(threat.pos) <= threat.range_squared:return false
	return true

# 后口始终背向进攻方向。母体倒退时仍从同一侧交付。
func _intake(sim, mother: Dictionary) -> Vector2:
	var rear := Vector2.LEFT if mother.team == 0 else Vector2.RIGHT
	return sim.clamp_to_field(mother.pos + rear * sim.body_radius(mother))

func _destination(sim) -> Vector2:
	var service = sim.assimilation
	if state.carry_phase in ["hook","pickup","retract"]:return owner.pos
	if state.factory_id != 0 and service.factories.has(state.factory_id):
		if state.carrying_corpse:
			return _intake(sim,service.factories[state.factory_id].owner)
		return _approach(service.corpses[state.corpse_id],config.range if can_pay_energy(sim) else config.pickup_radius)
	# 待命时留在地面部队后方，给捕获之舌留出接敌机会。没有支援部队则跟随母体。
	var home: Dictionary = service.nearest_factory(owner.team, owner.pos)
	if state.carrying_corpse:return owner.pos if home.is_empty() else _intake(sim,home)
	var nearest := INF
	for ally in sim.units:
		if ally.team != owner.team or sim.is_structure(ally) or sim.definitions[ally.kind].layer != "ground":continue
		if service.factories.has(ally.id):continue
		var distance: float = owner.pos.distance_squared_to(ally.pos)
		if distance < nearest:
			home = ally
			nearest = distance
	if home.is_empty():return owner.pos
	var back := Vector2.LEFT if owner.team == 0 else Vector2.RIGHT
	return sim.clamp_to_field(home.pos + back * float(config.follow_distance))

func on_frame(ctx: Dictionary) -> void:
	if state.carry_phase != "idle" or owner.get("tongue_busy",false):return
	if not ctx.has("coroner_threats"):ctx.coroner_threats = {}
	if not ctx.coroner_threats.has(owner.team):
		ctx.coroner_threats[owner.team] = ctx.sim.assimilation.air_threats(ctx.sim,owner)

func before_target(ctx: Dictionary) -> bool:
	var step: float = ctx.sim._march_speed(owner) * ctx.dt
	var goal: Vector2 = owner.pos.move_toward(_destination(ctx.sim),step)
	# 空载跟队时不主动冲进防空火力，已被敌人追上就往射界外退。
	if state.carry_phase == "idle":
		for threat in ctx.get("coroner_threats",{}).get(owner.team,[]):
			if goal.distance_squared_to(threat.pos) > threat.range_squared:continue
			if owner.pos.distance_squared_to(threat.pos) > threat.range_squared:
				goal = owner.pos
			else:
				var away: Vector2 = threat.pos.direction_to(owner.pos)
				if away.is_zero_approx():away = Vector2.LEFT if owner.team == 0 else Vector2.RIGHT
				goal = ctx.sim.clamp_to_field(owner.pos + away * step)
			break
	ctx.moves[owner.id] = goal
	return true

func _pickup(sim, corpse: Dictionary) -> void:
	var distance: float = owner.pos.distance_to(corpse.pos)
	if state.carry_phase == "retrieve":
		if can_pay_energy(sim):
			if distance > config.range + 0.00001 or sim.tick < state.corpse_hook_ready_tick or not pay_energy(sim):return
			state.carry_phase = "hook"
			state.corpse_hook_ready_tick = sim.tick + ceili(config.cooldown * sim.rules.tick_rate)
			state.transfer_until_tick = sim.tick + _flight_ticks(sim,distance)
			sim.events.append({"type":"corpse_hooked","id":owner.id,"team":owner.team,"corpse_id":corpse.id,
				"kind":corpse.kind,"from":owner.pos,"to":corpse.pos,"hit_tick":state.transfer_until_tick})
		elif distance <= config.pickup_radius + 0.00001:
			state.carry_phase = "pickup"
			state.transfer_until_tick = sim.tick + ceili(config.pickup_seconds * sim.rules.tick_rate)
		return
	if state.carry_phase == "pickup" and distance > config.pickup_radius + 0.00001:
		state.carry_phase = "retrieve"
		state.transfer_until_tick = 0
		return
	if sim.tick < state.transfer_until_tick:return
	# 收舌途中被击落，也只恢复吸附时冻结的剩余时间。
	corpse.remaining_ticks = corpse.expires_tick - sim.tick
	state.carrying_corpse = true
	if state.carry_phase == "hook":
		state.carry_phase = "retract"
		state.transfer_until_tick = sim.tick + ceili(config.retract_seconds * sim.rules.tick_rate)
	else:
		state.carry_phase = "return"
		state.transfer_until_tick = 0
	sim.events.append({"type":"corpse_collected","id":owner.id,"team":owner.team,"pos":owner.pos,
		"factory_id":state.factory_id,"corpse_id":corpse.id,"kind":corpse.kind,"from":corpse.pos,"to":owner.pos})

func transfer(sim, corpse: Dictionary, factory) -> void:
	if not state.carrying_corpse:
		_pickup(sim,corpse)
		return
	if state.carry_phase == "retract":
		if sim.tick < state.transfer_until_tick:return
		state.carry_phase = "return"
		state.transfer_until_tick = 0
	if factory == null or sim.is_interfered(owner) or owner.pos.distance_to(_intake(sim,factory.owner)) > config.delivery_radius:
		state.carry_phase = "return"
		state.transfer_until_tick = 0
		return
	if state.carry_phase != "deliver":
		state.carry_phase = "deliver"
		state.transfer_until_tick = sim.tick + ceili(config.delivery_seconds * sim.rules.tick_rate)
	if sim.tick < state.transfer_until_tick:return
	sim.events.append({"type":"corpse_delivered","id":owner.id,"team":owner.team,"pos":owner.pos,
		"factory_id":factory.owner.id,"corpse_id":corpse.id,"kind":corpse.kind})
	factory.accept(sim, corpse)
	sim.assimilation.corpses.erase(corpse.id)
	reset()
