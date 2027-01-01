extends RefCounted
## 在固定步的边界转移原实体。只有在场实体进入索敌、碰撞、效果和经济结算。
const Planner = preload("res://scripts/skills/services/airlift_planner.gd")
var carriers := {} # 运输机 ID → 技能组件
var off_map := {} # 乘员及跨场中的飞机，仍保留 Unit 和技能实例
var claims := {} # 正在走向后舱的单位 ID → 运输机 ID

func clear() -> void:
	carriers.clear()
	claims.clear()
	off_map.clear()

func snapshot(viewer: int) -> Array:
	var result := []
	for unit in off_map.values():
		if unit.team == viewer:
			result.append(unit.duplicate(true))
	return result

func combat_count(sim, team: int) -> int:
	var count := 0
	for unit in off_map.values():
		if unit.team == team and (sim.catalog[unit.kind].damage > 0.0 or sim.skill_system.contributes_damage(unit)):
			count += 1
	return count

## 只在真正的出兵入口检查新成员。待命中的上波飞机也能接走新一波部队。
func preload_wave(sim, team: int, first_id: int) -> void:
	if carriers.is_empty():
		return
	var intel := {}
	for carrier in carriers.values():
		var plane: Dictionary = carrier.owner
		if plane.team != team or not carrier.ready() or carrier.evading(sim) or sim.is_interfered(plane):
			continue
		if intel.is_empty():
			intel = Planner.scan(sim, team, carrier.config)
		if not Planner.advanced(sim, team, intel.front, carrier.config):
			continue
		var fresh := []
		for unit in sim.units:
			if unit.id < first_id or unit.born != sim.tick or not available(plane, unit, carrier.config):
				continue
			if plane.pos.distance_to(unit.pos) <= float(carrier.config.pickup_radius):
				fresh.append(unit)
		for member in Planner.pack(fresh, int(carrier.config.capacity), carrier.config):
			board(sim, carrier, member)
		if plane.cargo_used > 0:
			carrier.takeoff(sim, intel.front, false)

func available(plane: Dictionary, unit: Dictionary, config: Dictionary) -> bool:
	return unit.team == plane.team and unit.hp > 0 and config.cargo_sizes.has(unit.kind) \
		and unit.get("siege_state", "mobile") == "mobile" \
		and not claims.has(unit.id) and not off_map.has(unit.id) and not unit.has("neural_original_team")

func advance(sim) -> void:
	if carriers.is_empty():
		return
	# 按需共享本轮情报。登机、投放会改变在场成员，此时下一架需重新评估。
	var reports := {}
	for carrier in carriers.values():
		if sim.is_stunned(carrier.owner):continue
		var team: int = carrier.owner.team
		var before: int = sim.units.size()
		var needs_intel: bool = carrier.needs_report(sim)
		if needs_intel and not reports.has(team):
			reports[team] = Planner.scan(sim, team, carrier.config)
		carrier.advance(sim, reports[team] if needs_intel else {})
		carrier.publish()
		if before != sim.units.size():
			reports.clear()

func approach(ctx: Dictionary) -> bool:
	var unit: Dictionary = ctx.unit
	var carrier = carriers.get(claims.get(unit.id))
	if carrier == null or unit.team != carrier.owner.team or (Planner.fighting(ctx.sim, unit) and not carrier.state.evacuating):
		claims.erase(unit.id)
		return false
	var point: Vector2 = carrier.ramp(ctx.sim)
	var delta: Vector2 = unit.pos.direction_to(point)
	var step: float = ctx.sim._march_speed(unit) * ctx.dt
	ctx.moves[unit.id] = ctx.sim.clamp_to_field(unit.pos + delta * minf(step, unit.pos.distance_to(point)))
	return true

func release_claims(plane: Dictionary) -> void:
	for id in claims.keys():
		if claims[id] == plane.id:
			claims.erase(id)

func hide_unit(sim, unit: Dictionary) -> void:
	sim.unit_model(unit).cancel_attack()
	unit.locked_target_id = 0
	unit.erase("engage_id")
	sim.ground_detours.erase(unit.id)
	sim.units.erase(unit)
	off_map[unit.id] = unit

func restore(sim, id: int, position: Vector2) -> void:
	var unit: Dictionary = off_map[id]
	off_map.erase(id)
	unit.pos = position
	unit.prev = position
	unit.erase("march_stage")
	sim.units.append(unit)

func board(sim, carrier, unit: Dictionary) -> void:
	var plane: Dictionary = carrier.owner
	claims.erase(unit.id)
	hide_unit(sim, unit)
	# 同组成员可能分乘两架或留在出发点。各自行军，避免跨越整张地图互相牵制。
	if unit.has("squad_ids"):
		var old: Array = unit.squad_ids
		if not unit.has("lift_squad"):
			unit.lift_squad = old[0] if not old.is_empty() else unit.id
			for id in old:
				if sim.unit_instances.has(id):
					sim.unit_instances[id].state.lift_squad = unit.lift_squad
		old.erase(unit.id)
		unit.squad_ids = [unit.id]
		for id in carrier.cargo:
			var other: Dictionary = off_map[id]
			if other.get("lift_squad", -1) == unit.lift_squad:
				unit.squad_ids = other.squad_ids
				unit.squad_ids.append(unit.id)
				break
	carrier.cargo.append(unit.id)
	plane.cargo_kinds.append(unit.kind)
	plane.cargo_used += int(carrier.config.cargo_sizes[unit.kind])

## 先找后舱正下方，再向两侧找空地。战场拥堵时宁可晚一拍也不叠放乘员。
func unload(sim, carrier) -> bool:
	var plane: Dictionary = carrier.owner
	var id: int = carrier.cargo.front()
	var unit: Dictionary = off_map[id]
	var radius: float = sim.body_radius(unit)
	var origin: Vector2 = carrier.ramp(sim)
	var side := Vector2(-plane.airlift_heading.y, plane.airlift_heading.x)
	for ring in 5:
		for step in maxi(1, ring * 8):
			var offset := side.rotated(TAU * step / maxi(1,ring * 8)) * (ring * (radius + 0.5))
			var point: Vector2 = sim.clamp_to_field(origin + offset)
			var clear_point := true
			for other in sim.units:
				if sim.definitions[other.kind].layer == "ground" and point.distance_to(other.pos) < radius + sim.body_radius(other):
					clear_point = false
					break
			if not clear_point:
				continue
			restore(sim, id, point)
			carrier.cargo.pop_front()
			plane.cargo_kinds.pop_front()
			plane.cargo_used -= int(carrier.config.cargo_sizes[unit.kind])
			return true
	return false

func remove(sim, carrier, destroyed: bool) -> void:
	var plane: Dictionary = carrier.owner
	release_claims(plane)
	carriers.erase(plane.id)
	off_map.erase(plane.id)
	for id in carrier.cargo:
		if not off_map.has(id):
			continue
		var unit: Dictionary = off_map[id]
		off_map.erase(id)
		if destroyed:
			unit.hp = 0
			sim.losses[unit.team] += 1
			sim.kills[1 - unit.team] += 1
	carrier.cargo.clear()
	plane.cargo_kinds.clear()
	plane.cargo_used = 0
