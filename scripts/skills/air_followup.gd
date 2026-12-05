extends "res://scripts/skills/skill.gd"
## 对地炮真正出膛时搜索一次空军。下一步以对空武器开火，保留已发射的地面炮弹。

func on_attack(ctx: Dictionary) -> bool:
	if ctx.weapon.id != config.trigger_weapon:
		return false
	var sim = ctx.sim
	var nearest: float = INF
	var target_id := 0
	for enemy in sim.visible_enemies_near(owner.pos, float(config.range), int(owner.team)):
		if not _eligible(sim, enemy):
			continue
		var distance: float = owner.pos.distance_squared_to(enemy.pos)
		if distance < nearest or (distance == nearest and int(enemy.id) < target_id):
			nearest = distance
			target_id = int(enemy.id)
	if target_id != 0:
		state.followup_target = target_id
	return false

func select_target(sim, current: Dictionary) -> Dictionary:
	if not state.has("followup_target"):
		return current
	var target: Dictionary = sim.by_id.get(state.followup_target, {})
	state.erase("followup_target")
	if target.is_empty() or not _eligible(sim, target) or not sim.is_visible_to(int(owner.team), target):
		return current
	if owner.pos.distance_to(target.pos) > float(config.range):
		return current
	owner.attack_phase = "idle"
	owner.attack_phase_left = 0.0
	owner.cooldown = 0.0
	owner.locked_target_id = 0
	return target

func _eligible(sim, unit: Dictionary) -> bool:
	return (unit.hp > 0 and sim.catalog[unit.kind].layer == "air" and not sim.has_tag(unit, "hallucination")
			and sim.tick >= int(unit.get("invulnerable_until_tick", 0)))
