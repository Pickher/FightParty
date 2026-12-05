extends "res://scripts/skills/skill.gd"
## 黑暗圣堂的突袭按敌方补给和距离选落点。短时标记让后来的友军转选其他目标。

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if owner.shield >= sim.definitions[owner.kind].max_shield or sim.tick < int(state.get("ready_tick", 0)):
		return false
	if sim.tick < int(owner.get("root_until_tick", 0)) or owner.has("channeling_skill") or not can_pay_energy(sim):
		return false
	var target: Dictionary = {}
	var nearest: float = INF
	for enemy in sim.visible_enemies_near(owner.pos, float(config.range), int(owner.team)):
		var stats: Dictionary = sim.catalog[enemy.kind]
		if enemy.hp <= 0 or stats.layer != "ground" or float(stats.get("food", 0)) < float(config.min_food):
			continue
		if sim.has_tag(enemy, "hallucination") or sim.has_tag(enemy, "summon") or enemy.get("summoned", false):
			continue
		if sim.tick < int(enemy.get("invulnerable_until_tick", 0)) or sim.tick < int(enemy.get("blink_reserved_until_tick", 0)):
			continue
		var distance: float = owner.pos.distance_to(enemy.pos)
		if distance < float(config.min_range):
			continue
		if distance < nearest or (distance == nearest and int(enemy.id) < int(target.get("id", 2147483647))):
			nearest = distance
			target = enemy
	if target.is_empty():
		return false
	var clearance: float = sim.body_radius(target) + sim.body_radius(owner)
	var travel: float = minf(float(config.distance), maxf(0, nearest - clearance))
	if travel <= 0.0 or not pay_energy(sim):
		return false
	ctx.moves[owner.id] = sim.clamp_to_field(owner.pos.move_toward(target.pos, travel))
	sim.teleports[owner.id] = true
	owner.locked_target_id = 0
	target.blink_reserved_until_tick = sim.tick + ceili(float(config.reservation_seconds) * sim.rules.tick_rate)
	state.ready_tick = sim.tick + ceili(float(config.cooldown) * sim.rules.tick_rate)
	sim.events.append({"type":"mobility", "kind":owner.kind, "team":owner.team, "from":owner.pos, "to":ctx.moves[owner.id]})
	return true
