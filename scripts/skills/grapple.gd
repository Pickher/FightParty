extends "res://scripts/skills/skill.gd"
## 抓钩落在目标面向施法者的一侧；落地点仍交给地面碰撞服务处理。

func _init() -> void:
	priority = 55

func discovery_radius(_sim, value: float) -> float:
	return maxf(value, float(config.range))

func before_action(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if ctx.handled or not ctx.can_act or sim.tick < int(owner.get("root_until_tick", 0)):
		return
	if sim.tick < int(state.get("ready_tick", 0)):
		return
	var best: Dictionary = {}
	var nearest := INF
	for enemy in sim.visible_enemies_near(owner.pos, float(config.range), int(owner.team)):
		var target_stats: Dictionary = sim.catalog[enemy.kind]
		if enemy.hp <= 0 or sim.is_structure(enemy) or target_stats.layer != "ground":
			continue
		if float(target_stats.get("food", 0)) < float(config.minimum_food) or sim.has_tag(enemy, "hallucination"):
			continue
		var distance: float = owner.pos.distance_to(enemy.pos)
		# 已经可以近战命中的敌人无需再抓；优先抓取最近的有效敌人。
		if distance <= sim.body_radius(owner) + sim.body_radius(enemy) + float(ctx.weapon.range):
			continue
		if distance < nearest or (is_equal_approx(distance, nearest) and int(enemy.id) < int(best.get("id", 2147483647))):
			nearest = distance
			best = enemy
	if best.is_empty() or not pay_energy(sim):
		return
	var away: Vector2 = best.pos.direction_to(owner.pos)
	var destination: Vector2 = best.pos + away * (sim.body_radius(owner) + sim.body_radius(best))
	ctx.moves[owner.id] = sim.clamp_to_field(destination)
	sim.teleports[owner.id] = true
	owner.locked_target_id = 0
	state.ready_tick = sim.tick + ceili(float(config.cooldown) * float(sim.rules.tick_rate))
	ctx.handled = true
	sim.events.append({"type":"mobility", "from":owner.pos, "to":ctx.moves[owner.id], "team":owner.team, "kind":owner.kind})
