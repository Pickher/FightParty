extends "res://scripts/skills/skill.gd"
## 一次性真菌增生。以可见目标选点，瞬发命中时再按实际站位检查敌军。
const Status = preload("res://scripts/skills/services/status_service.gd")

func _init() -> void:
	priority = 10

func contributes_damage() -> bool:
	return not state.get("spent", false) and float(config.damage) > 0.0

func _eligible(sim, unit: Dictionary) -> bool:
	if unit.hp <= 0 or Status.is_protected(unit, sim.tick) or sim.is_structure(unit) or not config.target_layers.has(sim.definitions[unit.kind].layer):
		return false
	if sim.tick < int(unit.get("fungal_until_tick", 0)) or sim.tick < int(unit.get("invulnerable_until_tick", 0)):
		return false
	return not (sim.has_tag(unit, "massive") or sim.has_tag(unit, "heroic") or sim.has_tag(unit, "frenzied") or sim.has_tag(unit, "unstoppable"))

func _cluster(sim) -> Dictionary:
	var reach := float(config.range)
	var search := float(config.search_radius)
	var minimum := int(config.min_targets)
	var centers: Array = []
	var eligible_ids := {}
	# 簇中心必须在施法距离内，簇边缘的单位可以在施法距离外。
	for enemy in sim.visible_enemies_near(owner.pos, reach + search, owner.team):
		if not _eligible(sim, enemy):
			continue
		eligible_ids[enemy.id] = true
		if owner.pos.distance_squared_to(enemy.pos) <= reach * reach:
			centers.append(enemy)
	if eligible_ids.size() < minimum:
		return {}
	var best := {}
	var best_count := minimum - 1
	var nearest := INF
	for center in centers:
		var count := 0
		for enemy in sim.nearby_team(center.pos, search, 1 - int(owner.team)):
			if eligible_ids.has(enemy.id):
				count += 1
		if count < minimum:
			continue
		var distance: float = owner.pos.distance_squared_to(center.pos)
		if count > best_count or (count == best_count and (distance < nearest or (distance == nearest and center.id < best.id))):
			best = center
			best_count = count
			nearest = distance
	return best

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if state.get("spent", false) or int(owner.get("neural_target_id", 0)) > 0:
		return false
	if owner.get("last_spell_tick", -1) == sim.tick or not can_pay_energy(sim):
		return false
	var target := _cluster(sim)
	if target.is_empty() or not pay_energy(sim):
		return false
	state.spent = true
	owner.last_spell_tick = sim.tick
	sim.mark_engaged(owner)
	var duration := float(config.duration)
	var rate := float(sim.rules.tick_rate)
	var ticks := maxi(1, ceili(duration * rate))
	for victim in sim.nearby_team(target.pos, float(config.radius), 1 - int(owner.team)):
		if not _eligible(sim, victim):
			continue
		# 标记立即生效，阻止同一步其他施法者重复选中。伤害与定身从下一步开始。
		victim.fungal_until_tick = sim.tick + ticks + 1
		sim.reveal_unit(victim, float(ticks + 1) / rate)
		Status.queue_root(sim, victim, duration)
		Status.queue_dot(sim, victim, {"per_second":sim.raw_damage(config, victim.kind) * rate / ticks,
				"duration":duration, "max_stacks":1}, owner)
	sim.events.append({"type":"skill_used", "skill":id, "id":owner.id, "target":target.id, "team":owner.team})
	sim.events.append({"type":"area_impact", "from":target.pos, "to":target.pos, "team":owner.team,
			"kind":owner.kind, "source_id":owner.id, "skill":id, "radius":config.radius})
	return true
