extends "res://scripts/skills/skill.gd"

func on_frame(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if owner.get("tactic","assault") != "assault" or not can_pay_energy(sim):
		return
	var best: Dictionary = {}
	var nearest := INF
	for enemy in sim.visible_enemies_near(owner.pos, config.range, owner.team):
		if enemy.hp <= 0 or sim.catalog[enemy.kind].layer != "air" or sim.is_structure(enemy):
			continue
		if sim.tick < int(enemy.get("bomb_until",0)) or sim.tick < int(enemy.get("invulnerable_until_tick",0)):
			continue
		var distance: float = owner.pos.distance_squared_to(enemy.pos)
		if distance < nearest or (distance == nearest and int(enemy.id) < int(best.id)):
			best = enemy
			nearest = distance
	if best.is_empty() or not pay_energy(sim):
		return
	best.bomb_until = sim.tick + ceili(float(config.duration) * sim.rules.tick_rate)
	best.bomb_range_loss = config.range_loss
	sim.support_fields.append({"type":"bomb", "target_id":best.id, "pos":best.pos, "team":owner.team,
		"elapsed":0.0, "period":config.period, "pulses":config.pulses, "damage":config.pulse_damage,
		"radius":config.radius, "max_stacks":config.max_stacks})
	sim.events.append({"type":"area_cast", "from":owner.pos, "to":best.pos, "team":owner.team, "kind":owner.kind, "radius":config.radius})
