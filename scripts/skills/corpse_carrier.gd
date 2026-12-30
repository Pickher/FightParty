extends "res://scripts/skills/skill.gd"
## 飞行和空中避让按普通单位处理。拾取、交付在双方移动和伤亡都已结算后确认。
func _init() -> void:
	view_fields = ["carry_phase", "corpse_id", "corpse_kind", "carrying_corpse", "factory_id", "transfer_until_tick"]

func on_spawn(sim) -> void:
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
	state.carry_phase = "return" if state.carrying_corpse else "retrieve"
	state.factory_id = factory_id
	state.transfer_until_tick = 0

func movement_multiplier(sim) -> float:
	return float(config.loaded_speed) / sim.definitions[owner.kind].speed if state.carrying_corpse else 1.0

# 后口始终背向进攻方向。母体倒退时仍从同一侧交付。
func _intake(sim, mother: Dictionary) -> Vector2:
	var rear := Vector2.LEFT if mother.team == 0 else Vector2.RIGHT
	return sim.clamp_to_field(mother.pos + rear * sim.body_radius(mother))

func _destination(sim) -> Vector2:
	var service = sim.assimilation
	if state.factory_id != 0 and service.factories.has(state.factory_id):
		if state.carrying_corpse:
			return _intake(sim,service.factories[state.factory_id].owner)
		return service.corpses[state.corpse_id].pos
	# 没有母体时只跟随地面友军，不主动接敌。
	var home: Dictionary = service.nearest_factory(owner.team, owner.pos)
	if home.is_empty():
		var nearest := INF
		for ally in sim.units:
			if ally.team != owner.team or sim.is_structure(ally) or sim.definitions[ally.kind].layer != "ground":
				continue
			var distance: float = owner.pos.distance_squared_to(ally.pos)
			if distance < nearest:
				home = ally
				nearest = distance
	if home.is_empty():return owner.pos
	var back := Vector2.LEFT if owner.team == 0 else Vector2.RIGHT
	return sim.clamp_to_field(home.pos + back * float(config.follow_distance))

func before_target(ctx: Dictionary) -> bool:
	var goal := _destination(ctx.sim)
	ctx.moves[owner.id] = owner.pos.move_toward(goal, ctx.sim._march_speed(owner) * ctx.dt)
	return true

func transfer(sim, corpse: Dictionary, factory) -> void:
	var loaded: bool = state.carrying_corpse
	var point: Vector2 = _intake(sim,factory.owner) if loaded else corpse.pos
	var reach: float = config.delivery_radius if loaded else config.pickup_radius
	if sim.is_interfered(owner) or owner.pos.distance_to(point) > reach:
		state.carry_phase = "return" if loaded else "retrieve"
		state.transfer_until_tick = 0
		return
	if state.transfer_until_tick == 0:
		state.carry_phase = "deliver" if loaded else "pickup"
		var seconds: float = config.delivery_seconds if loaded else config.pickup_seconds
		state.transfer_until_tick = sim.tick + ceili(seconds * sim.rules.tick_rate)
	if sim.tick < state.transfer_until_tick:return
	sim.events.append({"type":"corpse_delivered" if loaded else "corpse_collected", "id":owner.id,
		"team":owner.team, "pos":owner.pos, "factory_id":factory.owner.id, "corpse_id":corpse.id, "kind":corpse.kind})
	if loaded:
		factory.accept(sim, corpse)
		sim.assimilation.corpses.erase(corpse.id)
		reset()
	else:
		# 载尸后冻结剩余时间。若被击落，掉落处按同一份剩余时间重新开始倒数。
		corpse.remaining_ticks = corpse.expires_tick - sim.tick
		state.carrying_corpse = true
		state.carry_phase = "return"
		state.transfer_until_tick = 0
