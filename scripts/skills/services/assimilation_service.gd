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
	spawn_near(sim,mother.team,kind,center,1)

## 随行验尸官和落地爆鼠都是独立单位。逐圈找同层空位，已落地的单位也参与避让。
func spawn_near(sim, team: int, kind: String, center: Vector2, amount: int) -> Array[Dictionary]:
	var spawned: Array[Dictionary] = []
	var definition = sim.definitions[kind]
	var back := Vector2.LEFT if team == 0 else Vector2.RIGHT
	var spacing: float = definition.collision_radius * 2.0 + 0.1
	# 第一圈等分为八个落点，成组放置时保证相邻两点至少相隔一个直径。
	if amount > 1:spacing = maxf(spacing, definition.collision_radius / sin(PI / 8) + 0.001)
	for ring in range(sim.units.size() + amount + ceili(sim.max_body_radius / spacing)):
		var count := maxi(1, ring * 8)
		for i in count:
			var point := center + back.rotated(TAU * i / count) * (ring * spacing)
			# 成组落在地图边角时也利用边线上的空位，避免浮点误差把整排落点判到场外。
			if amount > 1:point = sim.clamp_to_field(point)
			if _free(sim, point, definition):
				var unit: Dictionary = sim.spawn_unit(team, kind, point)
				unit.force_id = "assimilator"
				spawned.append(unit)
				if spawned.size() == amount:return spawned
	return spawned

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
		if event.type != "death" or not event.get("biological",false) or event.get("tick",-1) != sim.tick or corpses.has(event.id):continue
		var team := 1 - int(event.team)
		var on_sludge: bool = event.get("sludge_team",-1) == team
		var mother := nearest_factory(team, event.pos)
		if mother.is_empty():continue
		var config: Dictionary = factories[mother.id].config
		if not config.recipes.has(event.kind):continue
		# 只有致死一击能烧毁指定兵种的遗体。单独的燃烧表现不影响回收。
		if event.get("death_style") == "burn" and sim.definitions[event.kind].burn_destroys_corpse:continue
		var seconds: float = config.corpse_seconds if on_sludge else config.dry_corpse_seconds
		corpses[event.id] = {"id":event.id, "kind":event.kind, "team":team, "on_sludge":on_sludge,
			"pos":event.pos, "carrier_id":0, "expires_tick":sim.tick + ceili(seconds * sim.rules.tick_rate)}

## 评估当前位置到出舌点的防空威胁。防御层独立于场上单位，一并检查。
func air_threats(sim, flyer: Dictionary) -> Array:
	var threats := []
	var enemy := 1 - int(flyer.team)
	if sim.base_has_defense(enemy) and sim.definitions.gate_tower.can_damage_layer("air"):
		threats.append({"pos":sim.base_pos(enemy),"range_squared":sim.definitions.gate_tower.primary_weapon.range ** 2})
	for unit in sim.units:
		if unit.team != enemy or unit.hp <= 0 or not sim.is_visible_to(flyer.team,unit):continue
		var reach := 0.0
		for weapon in sim.definitions[unit.kind].weapons.values():
			if weapon.damage <= 0 or not weapon.target_layers.has("air"):continue
			var margin: float = sim.body_radius(unit) + sim.body_radius(flyer) if weapon.range_from_edge else 0.0
			reach = maxf(reach,weapon.range + margin)
		if reach > 0:threats.append({"pos":unit.pos,"range_squared":reach * reach})
	return threats

func _assign(sim, slots: Dictionary) -> void:
	var available := []
	for carrier in carriers.values():
		if carrier.state.corpse_id == 0 and not carrier.owner.get("tongue_busy",false) and not sim.is_interfered(carrier.owner):
			available.append(carrier)
	if available.is_empty():return
	var waiting := []
	for body in corpses.values():
		if body.carrier_id == 0:waiting.append(body)
	# 先抢救可及的泥外遗体，再处理泥上遗体。同类按腐败时间、原单位编号稳定排序。
	waiting.sort_custom(func(a,b):
		if a.on_sludge != b.on_sludge:return not a.on_sludge
		if a.expires_tick != b.expires_tick:return a.expires_tick < b.expires_tick
		return a.id < b.id)
	var threats := {}
	for body in waiting:
		if available.is_empty():break
		var home := nearest_factory(body.team,body.pos,slots)
		if home.is_empty():continue
		var best = null
		var nearest := INF
		for carrier in available:
			var flyer: Dictionary = carrier.owner
			if flyer.team != body.team:continue
			var distance: float = flyer.pos.distance_squared_to(body.pos)
			if distance >= nearest:continue
			if not threats.has(body.team):threats[body.team] = air_threats(sim,flyer)
			if not carrier.can_rescue(sim,body,threats[body.team]):continue
			nearest = distance
			best = carrier
		if best != null:
			best.reserve(body,home.id)
			slots[home.id] -= 1
			available.erase(best)

## 先结算本步幸存的工厂和飞行单位，再接收新的死亡记录，最后处理预约和交付。
func settle(sim) -> void:
	if factories.is_empty():return
	var slots := {}
	for factory in factories.values():
		factory.advance(sim)
		slots[factory.owner.id] = factory.free_slots()
	_record(sim)
	var approaching := {}
	# 运输位与工位同时独占。已预约者先扣位，避免后来者把在途尸体的仓位占满。
	for body in corpses.values():
		var carrier = carriers.get(body.carrier_id)
		if not body.has("remaining_ticks") and sim.tick >= body.expires_tick:
			if carrier != null:carrier.reset()
			corpses.erase(body.id)
			continue
		if carrier == null:continue
		# 还在接近时逐步复核安全、时限和优先级。已经出舌或正在拾取时保留工位。
		if carrier.state.carry_phase == "retrieve":approaching[carrier.owner.id] = body.id
		if carrier.owner.team != body.team or (not carrier.state.carrying_corpse and (
				carrier.state.carry_phase == "retrieve" or sim.is_interfered(carrier.owner) or carrier.owner.get("tongue_busy",false))):
			release(sim, carrier)
			continue
		var id: int = carrier.state.factory_id
		if factories.has(id) and factories[id].owner.team == body.team:
			slots[id] -= 1
		else:
			carrier.state.factory_id = 0
			if carrier.state.carry_phase == "deliver":
				carrier.state.transfer_until_tick = 0
				carrier.state.carry_phase = "return"
	# 目的地损毁时优先改派在途尸体，工厂满仓时允许持尸等待。
	for loaded in [true,false]:
		for carrier in carriers.values():
			if carrier.state.corpse_id == 0 or carrier.state.factory_id != 0 or carrier.state.carrying_corpse != loaded:continue
			var home := nearest_factory(carrier.owner.team, carrier.owner.pos, slots)
			if home.is_empty():
				if not loaded:release(sim,carrier)
				continue
			carrier.reserve(corpses[carrier.state.corpse_id],home.id)
			slots[home.id] -= 1
	if corpses.is_empty():return
	_assign(sim,slots)
	for carrier in carriers.values():
		if carrier.state.corpse_id == 0 or carrier.owner.get("tongue_busy",false):continue
		var body: Dictionary = corpses[carrier.state.corpse_id]
		# 泥上初次预约让出一次选敌机会。泥外抢救、已出舌和载尸交付不等。
		if body.on_sludge and carrier.state.carry_phase == "retrieve" and approaching.get(carrier.owner.id) != body.id:continue
		carrier.transfer(sim,body,factories.get(carrier.state.factory_id))
