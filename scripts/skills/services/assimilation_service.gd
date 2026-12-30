extends RefCounted
## 每场独立。尸体沿用原单位编号，只是搬运记录，不进入战场单位、索敌或伤亡统计。
var factories := {}
var carriers := {}
var corpses := {}

func _free(sim, point: Vector2, definition) -> bool:
	if point != sim.clamp_to_field(point):return false
	for other in sim.units:
		if sim.definitions[other.kind].layer != definition.layer:continue
		if point.distance_to(other.pos) < definition.collision_radius + sim.body_radius(other):
			return false
	return true

func escort(sim, mother: Dictionary) -> void:
	var kind: String = factories[mother.id].config.escort
	var definition = sim.definitions[kind]
	var back := Vector2.LEFT if mother.team == 0 else Vector2.RIGHT
	var center: Vector2 = sim.clamp_to_field(mother.pos + back * float(definition.skills.corpse_carrier.follow_distance))
	# 随行单位与母体独立，不占地面位置。连续调试派遣时避开已停留的空军。
	for ring in range(sim.units.size() + 1):
		var count := maxi(1, ring * 8)
		for i in count:
			var point: Vector2 = center + back.rotated(TAU * i / count) * (ring * (definition.collision_radius * 2.0 + 0.1))
			if _free(sim, point, definition):
				var unit: Dictionary = sim.spawn_unit(mother.team, kind, point)
				unit.force_id = "assimilator"
				return

func exit_point(sim, mother: Dictionary, kind: String) -> Vector2:
	var definition = sim.definitions[kind]
	var radius: float = sim.body_radius(mother) + definition.collision_radius + 0.001
	var count := ceili(TAU * radius / definition.collision_radius)
	for i in count:
		var angle := TAU * i / count
		var normal := Vector2(cos(angle) * (1 if mother.team == 0 else -1), sin(angle))
		var point: Vector2 = mother.pos + normal * radius
		if _free(sim, point, definition):return point
	return Vector2.INF

func nearest_factory(team: int, point: Vector2, slots: Dictionary = {}) -> Dictionary:
	var nearest := INF
	var best := {}
	for factory in factories.values():
		var mother: Dictionary = factory.owner
		if mother.team != team or slots.get(mother.id, 1) <= 0:continue
		var distance: float = point.distance_squared_to(mother.pos)
		if distance < nearest:
			best = mother
			nearest = distance
	return best

func remove_factory(factory) -> void:
	factories.erase(factory.owner.id)
	# 同队还有母体则允许改送。最后一只离场后，残留记录在下一只出生前立即清空。
	var team: int = factory.owner.team
	if not nearest_factory(team, factory.owner.pos).is_empty():return
	for body in corpses.values():
		if body.team != team:continue
		if carriers.has(body.carrier_id):carriers[body.carrier_id].reset()
		corpses.erase(body.id)

func release(sim, carrier) -> void:
	var body: Dictionary = corpses.get(carrier.state.corpse_id, {})
	if not body.is_empty():
		body.carrier_id = 0
		if carrier.state.carrying_corpse:
			body.pos = carrier.owner.pos
			body.expires_tick = sim.tick + body.remaining_ticks
			body.erase("remaining_ticks")
			sim.events.append({"type":"corpse_dropped", "id":carrier.owner.id, "team":body.team,
				"pos":body.pos, "corpse_id":body.id, "kind":body.kind})
	carrier.reset()

func _record(sim) -> void:
	# 只接受地表服务在死亡当步标记的原兵种。不会补记，也不读取后续变化的泥面。
	for event in sim.events:
		if event.type != "death" or not event.has("sludge_team") or event.tick != sim.tick or corpses.has(event.id):continue
		var mother := nearest_factory(event.sludge_team, event.pos)
		if mother.is_empty():continue
		var config: Dictionary = factories[mother.id].config
		if not config.recipes.has(event.kind):continue
		# 只有致死一击能烧毁指定兵种的遗体。单独的燃烧表现不影响回收。
		if event.get("death_style") == "burn" and sim.definitions[event.kind].burn_destroys_corpse:continue
		corpses[event.id] = {"id":event.id, "kind":event.kind, "team":event.sludge_team,
			"pos":event.pos, "carrier_id":0, "expires_tick":sim.tick + ceili(config.corpse_seconds * sim.rules.tick_rate)}

func _nearest_carrier(sim, body: Dictionary):
	var nearest := INF
	var best = null
	for carrier in carriers.values():
		var flyer: Dictionary = carrier.owner
		if flyer.team != body.team or carrier.state.corpse_id != 0 or sim.is_interfered(flyer):continue
		var distance: float = flyer.pos.distance_squared_to(body.pos)
		if distance < nearest:
			best = carrier
			nearest = distance
	return best

## 先结算本步幸存的工厂和飞行单位，再接收新的死亡记录，最后处理预约和交付。
func settle(sim) -> void:
	if factories.is_empty():return
	var slots := {}
	for factory in factories.values():
		factory.advance(sim)
		slots[factory.owner.id] = factory.free_slots()
	_record(sim)
	# 运输位与工位同时独占。已预约者先扣位，避免后来者把在途尸体的仓位占满。
	for body in corpses.values():
		var carrier = carriers.get(body.carrier_id)
		if not body.has("remaining_ticks") and sim.tick >= body.expires_tick:
			if carrier != null:carrier.reset()
			corpses.erase(body.id)
			continue
		if carrier == null:continue
		if carrier.owner.team != body.team:
			release(sim, carrier)
			continue
		var id: int = carrier.state.factory_id
		if factories.has(id) and factories[id].owner.team == body.team:
			slots[id] -= 1
		else:
			carrier.state.factory_id = 0
			carrier.state.transfer_until_tick = 0
			if carrier.state.carrying_corpse:carrier.state.carry_phase = "return"
	# 目的地损毁时先为在途尸体改派。其余工厂满仓则携尸等待，不再取新尸。
	for carrier in carriers.values():
		if not carrier.state.carrying_corpse or carrier.state.factory_id != 0:continue
		var home := nearest_factory(carrier.owner.team, carrier.owner.pos, slots)
		if home.is_empty():continue
		carrier.reserve(corpses[carrier.state.corpse_id], home.id)
		slots[home.id] -= 1
	for body in corpses.values():
		var carrier = carriers.get(body.carrier_id)
		if carrier == null or carrier.state.factory_id == 0:
			var home := nearest_factory(body.team, body.pos, slots)
			if home.is_empty():
				if carrier != null and not carrier.state.carrying_corpse:release(sim, carrier)
				continue
			if carrier == null:carrier = _nearest_carrier(sim, body)
			if carrier == null:continue
			carrier.reserve(body, home.id)
			slots[home.id] -= 1
		carrier.transfer(sim, body, factories[carrier.state.factory_id])
