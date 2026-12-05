extends "res://scripts/skills/skill.gd"
const Effects = preload("res://scripts/skills/services/zerg_support_effects.gd")

func on_frame(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if owner.get("tactic","assault") != "support" or sim.tick < int(state.get("ready_tick",0)) or not can_pay_energy(sim):
		return
	var target: Dictionary = {}
	var largest := int(config.min_targets) - 1
	var nearest := INF
	for enemy in sim.visible_enemies_near(owner.pos, config.range, owner.team):
		if not Effects.cloud_eligible(sim, enemy):
			continue
		var count := 0
		for neighbor in sim.visible_enemies_near(enemy.pos, config.radius, owner.team):
			if Effects.cloud_eligible(sim, neighbor) and sim.tick >= int(neighbor.get("cloud_until",0)) and sim.catalog[neighbor.kind].get("food", 0) >= config.min_food:
				count += 1
		var distance: float = owner.pos.distance_squared_to(enemy.pos)
		if count >= int(config.min_targets) and (count > largest or (count == largest and (distance < nearest or (distance == nearest and enemy.id < target.id)))):
			target = enemy
			largest = count
			nearest = distance
	if target.is_empty() or not pay_energy(sim):
		return
	var field := {"type":"cloud", "pos":target.pos, "radius":config.radius, "team":owner.team,
		"until":sim.tick + ceili(float(config.duration) * sim.rules.tick_rate), "range_loss":config.range_loss,
		"hold_units":config.hold_units}
	sim.support_fields.append(field)
	Effects.mark_cloud(sim, field)
	state.ready_tick = sim.tick + ceili(float(config.cooldown) * sim.rules.tick_rate)
	sim.events.append({"type":"area_cast", "from":owner.pos, "to":target.pos, "team":owner.team, "kind":owner.kind, "radius":config.radius})
