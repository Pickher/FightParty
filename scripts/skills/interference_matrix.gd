extends "res://scripts/skills/disruption_missile.gd"

func find_target(sim) -> Dictionary:
	var best: Dictionary = {}
	var nearest := INF
	for enemy in sim.visible_enemies_near(owner.pos, config.range, owner.team):
		if not eligible(sim, enemy) or sim.has_tag(enemy, "heroic") or sim.catalog[enemy.kind].get("food", 0) < config.min_food:
			continue
		if sim.tick < int(enemy.get("interference_reserved", 0)) or sim.is_interfered(enemy):
			continue
		var distance: float = enemy.pos.distance_squared_to(owner.pos)
		if distance < nearest or (distance == nearest and enemy.id < best.id):
			best = enemy
			nearest = distance
	return best

func reserve(_sim, target: Dictionary, until: int) -> void:
	target.interference_reserved = until

func on_hit(ctx: Dictionary) -> void:
	var sim = ctx.sim
	var victim: Dictionary = ctx.victim
	if not eligible(sim, victim):
		return
	victim.interference_until_tick = sim.tick + ceili(float(config.duration) * float(sim.rules.tick_rate))
	sim.reveal_unit(victim, float(config.duration))
	sim.unit_model(victim).cancel_attack()
	sim.skill_system.interrupt(sim, victim)
