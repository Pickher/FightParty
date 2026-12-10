extends "res://scripts/skills/skill.gd"

func on_spawn(_sim) -> void:
	if config.has("charges"):
		state.charges = int(config.charges)

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if state.get("charges", -1) == 0 or sim.tick < int(state.get("ready_tick", 0)) or not can_pay_energy(sim):
		return false
	var nearest := {}
	var distance := INF
	for enemy in sim.nearby_team(owner.pos, float(config.search_range), 1 - int(owner.team)):
		if enemy.hp <= 0 or sim.has_tag(enemy, "hallucination") or sim.tick < int(enemy.get("invulnerable_until_tick", 0)):
			continue
		if not sim.is_cloaked(enemy) or int(enemy.get("revealed_until_tick", 0)) > sim.tick:
			continue
		var d: float = owner.pos.distance_squared_to(enemy.pos)
		if d < distance or (is_equal_approx(d, distance) and enemy.id < nearest.id):
			nearest = enemy
			distance = d
	if nearest.is_empty():
		return false
	if distance > float(config.range) * float(config.range):
		if ctx.get("support_attacking", false):
			return false
		ctx.moves[owner.id] = owner.pos.move_toward(nearest.pos, sim._movement_speed(owner) * float(ctx.dt))
		return true
	if not pay_energy(sim):
		return false
	if state.has("charges"):
		state.charges -= 1
	for enemy in sim.nearby_team(nearest.pos, float(config.radius), 1 - int(owner.team)):
		if enemy.hp > 0 and sim.tick >= int(enemy.get("invulnerable_until_tick", 0)):
			sim.reveal_unit(enemy, float(config.duration))
	state.ready_tick = sim.tick + ceili(float(config.cooldown) * float(sim.rules.tick_rate))
	sim.events.append({"type":"area_cast","from":owner.pos,"to":nearest.pos,"team":owner.team,"kind":owner.kind,"radius":config.radius})
	return false
