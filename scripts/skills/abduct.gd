extends "res://scripts/skills/targeted_spell.gd"

func find_target(sim) -> Dictionary:
	var best: Dictionary = {}
	var nearest := INF
	for enemy in sim.visible_enemies_near(owner.pos, config.range, owner.team):
		var stats: Dictionary = sim.catalog[enemy.kind]
		if sim.is_structure(enemy) or sim.definitions[enemy.kind].has_tag("heroic") or stats.get("food",0) < config.min_food:
			continue
		if config.excluded_units.has(stats.get("source_profile",{}).get("map_unit","")) or sim.tick < int(enemy.get("abduct_until",0)) or sim.tick < int(enemy.get("invulnerable_until_tick",0)):
			continue
		if maxf(float(enemy.hp), float(enemy.shield)) < float(config.min_health_or_shield):
			continue
		var distance: float = owner.pos.distance_to(enemy.pos)
		if distance >= float(config.min_distance) and (distance < nearest or (distance == nearest and enemy.id < best.id)):
			best = enemy
			nearest = distance
	return best

func cast(sim, best: Dictionary) -> void:
	best.abduct_until = sim.tick + ceili(float(config.immunity_seconds) * sim.rules.tick_rate)
	sim.support_fields.append({"type":"pull", "target_id":best.id, "pos":owner.pos,
		"delay":owner.pos.distance_to(best.pos) / float(config.tongue_speed), "remaining":config.pull_duration})
	sim.events.append({"type":"mobility", "from":best.pos, "to":owner.pos, "kind":owner.kind, "team":owner.team})
