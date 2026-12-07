extends "res://scripts/skills/disruption_missile.gd"

func find_target(sim) -> Dictionary:
	var reach := float(config.range)
	var radius := float(config.radius)
	var nearby: Array = sim.visible_enemies_near(owner.pos, reach + radius, owner.team)
	var candidates: Array = []
	for enemy in nearby:
		if not eligible(sim, enemy) or sim.has_tag(enemy, "hallucination") or sim.has_tag(enemy, "worker"):
			continue
		if sim.catalog[enemy.kind].get("status") == "summoned" or sim.has_tag(enemy, "summoned"):
			continue
		if sim.tick >= int(enemy.get("armor_reduction_until_tick", 0)) and sim.tick >= int(enemy.get("armor_missile_reserved", 0)):
			candidates.append(enemy)
	if candidates.size() < int(config.min_targets):
		return {}
	var best: Dictionary = {}
	var best_count := int(config.min_targets) - 1
	var nearest := INF
	for center in candidates:
		var distance: float = center.pos.distance_squared_to(owner.pos)
		if distance > reach * reach:
			continue
		var count := 0
		for enemy in candidates:
			if center.pos.distance_squared_to(enemy.pos) <= radius * radius:
				count += 1
		if count > best_count or (count == best_count and not best.is_empty() and
				(distance < nearest or (distance == nearest and center.id < best.id))):
			best = center
			best_count = count
			nearest = distance
	return best

func reserve(sim, target: Dictionary, until: int) -> void:
	for enemy in sim.nearby_team(target.pos, config.radius, 1 - int(owner.team)):
		enemy.armor_missile_reserved = until

func on_hit(ctx: Dictionary) -> void:
	if eligible(ctx.sim, ctx.victim):
		ctx.victim.armor_reduction = float(config.armor_reduction)
		ctx.victim.armor_reduction_until_tick = ctx.sim.tick + ceili(float(config.duration) * float(ctx.sim.rules.tick_rate))
