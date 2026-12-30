extends "res://scripts/skills/skill.gd"
## 只在出舱时设置一次寿命，沿用现有到期离场逻辑，不计击杀、不触发死亡技能。
func on_spawn(sim) -> void:
	owner.expires_tick = owner.born + ceili(config.lifetime * sim.rules.tick_rate)

func has_target_priority() -> bool:
	return true

func target_priority(sim, victim: Dictionary) -> int:
	# 只在武器射程内改选目标，避免为追击远处空军离开防线。
	var weapon: Dictionary = sim.definitions[owner.kind].primary_weapon_data
	if owner.pos.distance_to(victim.pos) > sim.attack_reach(owner,victim,weapon):return 0
	var stats = sim.definitions[victim.kind]
	if config.priority == "heavy":return int(stats.armor_type == "heavy")
	if stats.layer != "air":return 0
	# 上一次开火的目标编号会保留到下次出手，脱战后不再视作威胁。
	for target_id in [victim.locked_target_id, victim.attack_target_id if victim.attack_phase == "firing" else 0]:
		var ally: Dictionary = sim.by_id.get(target_id,{})
		if ally.is_empty() or ally.team != owner.team:continue
		var abilities: Dictionary = sim.definitions[ally.kind].skills
		if abilities.has("assimilation_factory") or abilities.has("corpse_carrier"):return 1
	return 0
