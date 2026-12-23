extends "res://scripts/skills/skill.gd"
const Summons = preload("res://scripts/skills/services/summon_service.gd")
const SECTORS := 8

func on_frame(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if sim.tick < int(state.get("ready_tick", 0)) or not can_pay_energy(sim):
		return
	var radius := float(sim.catalog[config.kind].skills.point_defense.radius)
	var cast_range := float(config.range)
	var centers: Array[Vector2] = []
	for drone in sim.point_defenses[owner.team].values():
		if drone.owner.hp > 0:
			centers.append(drone.owner.pos)
	# 同一步较早施放的标靶尚未出场，也要占用它的覆盖区。
	for request in sim.spawn_queue:
		if request.team == owner.team and request.kind == config.kind:
			centers.append(request.pos)

	var allies: Array[Vector2] = []
	var uncovered: Array[Vector2] = []
	for ally in sim.nearby_team(owner.pos, cast_range + radius, owner.team):
		if ally.id == owner.id or ally.hp <= 0 or sim.is_structure(ally):
			continue
		allies.append(ally.pos)
		if _closest_distance_sq(ally.pos, centers) > radius * radius:
			uncovered.append(ally.pos)
	var retreating := allies.is_empty()
	if retreating:
		allies.append(owner.pos)
	var heading: Vector2 = ctx.motion.get(owner.id, Vector2.ZERO)
	if heading.is_zero_approx():
		var destination: Vector2 = sim.base_pos(owner.team if retreating else 1 - int(owner.team))
		heading = owner.pos.direction_to(destination)
	if heading.is_zero_approx():
		heading = Vector2.RIGHT if owner.team == 0 else Vector2.LEFT

	heading = heading.normalized()

	# 优先给未覆盖的队友选点；全员已有保护时，在行军方向上拉开阵线。
	var new_area := not uncovered.is_empty()
	var soldiers := uncovered if new_area else allies
	var position: Vector2 = owner.pos
	var best_rank: Array = []
	for candidate in _candidates(sim, soldiers, heading, cast_range):
		var count := 0
		for point in soldiers:
			if candidate.distance_squared_to(point) <= radius * radius:
				count += 1
		if count == 0:
			continue
		var spacing := _closest_distance_sq(candidate, centers)
		var ahead: float = heading.dot(candidate - Vector2(owner.pos))
		var rank := [count, spacing, ahead] if new_area else [spacing, count, ahead]
		if best_rank.is_empty() or rank > best_rank:
			best_rank = rank
			position = candidate
	var accepted := Summons.queue(sim, owner, str(config.kind), 1, position,
			{"spawn_radius":0.0, "lifetime":config.lifetime})
	if accepted > 0:
		pay_energy(sim)
		state.ready_tick = sim.tick + ceili(float(config.cooldown) * sim.rules.tick_rate)
		sim.events.append({"type":"skill_used", "skill":id, "id":owner.id, "team":owner.team, "to":position})

## 固定候选数。除队伍重心、施法者当前位置和环形采样外，每个方向保留一个指向远处友军的点。
func _candidates(sim, soldiers: Array[Vector2], heading: Vector2, cast_range: float) -> Array[Vector2]:
	var mean := Vector2.ZERO
	var farthest := {}
	for point in soldiers:
		mean += point
		var offset: Vector2 = point - owner.pos
		var sector := posmod(roundi(offset.angle() * SECTORS / TAU), SECTORS)
		if not farthest.has(sector) or offset.length_squared() > Vector2(farthest[sector]).length_squared():
			farthest[sector] = offset
	var result: Array[Vector2] = [owner.pos, owner.pos.move_toward(mean / soldiers.size(), cast_range)]
	for i in range(SECTORS):
		var direction := heading.rotated(TAU * i / SECTORS)
		for fraction in [0.5, 1.0]:
			result.append(sim.clamp_to_field(owner.pos + direction * cast_range * float(fraction)))
		if farthest.has(i):
			result.append(owner.pos + Vector2(farthest[i]).limit_length(cast_range))
	return result

func _closest_distance_sq(point: Vector2, centers: Array[Vector2]) -> float:
	var nearest := INF
	for center in centers:
		nearest = minf(nearest, center.distance_squared_to(point))
	return nearest
