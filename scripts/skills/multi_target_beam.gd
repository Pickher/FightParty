extends "res://scripts/skills/skill.gd"

const Projectiles = preload("res://scripts/skills/services/projectile_service.gd")

## 母舰普通光束每段保留主目标，另对射程内的至多三个敌人发射。
func on_attack(ctx: Dictionary) -> bool:
	if ctx.weapon.id != config.mode_id:
		return false
	var sim = ctx.sim
	var extra := []
	for enemy in sim.visible_enemies_near(owner.pos, float(ctx.weapon.range), int(owner.team)):
		if enemy.id != ctx.target.get("id", -1) and enemy.hp > 0 and sim._weapon_affects_unit(owner, enemy, ctx.weapon):
			extra.append(enemy)
	extra.sort_custom(func(a,b):
		var ad: float = owner.pos.distance_squared_to(a.pos)
		var bd: float = owner.pos.distance_squared_to(b.pos)
		return int(a.id) < int(b.id) if is_equal_approx(ad, bd) else ad < bd)
	for i in range(mini(int(config.max_targets) - 1, extra.size())):
		var victim: Dictionary = extra[i]
		var sequence := {"source_id":owner.id, "kind":owner.kind, "team":owner.team, "weapon":ctx.weapon,
			"target_id":victim.id, "impact_skills":ctx.impact_skills, "damage_multiplier":ctx.damage_multiplier}
		Projectiles.launch(sim, sequence, ctx.source_position, victim.pos, int(ctx.strike), float(ctx.fire_offset))
	return false
