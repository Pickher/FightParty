extends "res://scripts/skills/skill.gd"

## 仅在有效法术因缺能无法施放时调用。多条飞蛇共享本步的生命扣费预留。
func refill(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	var caster = sim.unit_model(owner)
	var missing: float = caster.definition.max_energy - caster.energy
	var conversion := float(config.energy_per_health)
	if missing <= 0.0 or conversion <= 0.0:
		return false
	var health_needed := missing / conversion
	var best: Dictionary = {}
	var best_health := 0.0
	var best_rank: Array = []
	for ally in sim.nearby_team(owner.pos, float(config.range), owner.team):
		if ally.id == owner.id or sim.is_structure(ally) or sim.self_destruct.has(ally.id):
			continue
		var stats: Dictionary = sim.catalog[ally.kind]
		if stats.race != "zerg":
			continue
		var health := float(ally.hp) - float(ctx.self_costs.get(ally.id, 0.0))
		if health <= 0.0:
			continue
		var value := float(stats.cost) / maxi(1, int(stats.get("spawn_count", 1)))
		# 按能否存活、单只矿价、剩余生命和稳定 ID 依次排序。
		var rank := [int(health <= health_needed), value, -health, int(ally.id)]
		if best_rank.is_empty() or rank < best_rank:
			best = ally
			best_health = health
			best_rank = rank
	if best.is_empty():
		return false
	var spent := minf(health_needed, best_health)
	ctx.self_costs[best.id] = float(ctx.self_costs.get(best.id, 0.0)) + spent
	if spent >= best_health:
		ctx.get_or_add("sacrifices", {})[best.id] = true
	caster.energy += spent * conversion
	sim.events.append({"type":"skill_used", "id":owner.id, "skill":id, "target_id":best.id,
		"from":owner.pos, "to":best.pos, "health_cost":spent, "energy_gain":spent * conversion})
	return true
