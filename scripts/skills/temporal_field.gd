extends "res://scripts/skills/skill.gd"

const Areas = preload("res://scripts/skills/services/area_service.gd")

func _qualifies(sim, unit: Dictionary) -> bool:
	return (unit.hp > 0 and sim.catalog[unit.kind].layer == "ground" and not sim.has_tag(unit, "heroic")
		and float(sim.catalog[unit.kind].get("food", 0)) >= float(config.min_food)
		and int(unit.get("temporal_field_until_tick", 0)) <= sim.tick)

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if sim.tick < int(state.get("ready_tick", 0)):
		return false
	for enemy in sim.visible_enemies_near(owner.pos, float(config.search_range), int(owner.team)):
		if not _qualifies(sim, enemy) or owner.pos.distance_to(enemy.pos) > float(config.range):
			continue
		var count := 0
		for neighbor in sim.visible_enemies_near(enemy.pos, float(config.radius), int(owner.team)):
			if _qualifies(sim, neighbor):
				count += 1
		if count >= int(config.min_targets):
			Areas.launch(sim, owner, enemy.pos, config)
			state.ready_tick = sim.tick + ceili(float(config.cooldown) * float(sim.rules.tick_rate))
			break
	return false
