extends "res://scripts/skills/skill.gd"
## 地面炮弹出膛后的下一步允许立即转火，但转火同样遵守炮舰的索敌优先级。

func on_attack(ctx: Dictionary) -> bool:
	if ctx.weapon.id == config.trigger_weapon:
		state.followup_pending = true
	return false

func select_target(sim, current: Dictionary) -> Dictionary:
	if not state.erase("followup_pending") or current.is_empty():
		return current
	if not _eligible(sim, current) or owner.pos.distance_to(current.pos) > float(config.range):
		return current
	owner.attack_phase = "idle"
	owner.attack_phase_left = 0.0
	owner.cooldown = 0.0
	owner.locked_target_id = 0
	return current

func _eligible(sim, unit: Dictionary) -> bool:
	return (unit.hp > 0 and sim.catalog[unit.kind].layer == "air" and not sim.has_tag(unit, "hallucination")
			and sim.tick >= int(unit.get("invulnerable_until_tick", 0)))
