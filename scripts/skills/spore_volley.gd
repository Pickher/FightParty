extends "res://scripts/skills/skill.gd"
const Projectiles = preload("res://scripts/skills/services/projectile_service.gd")

## 空中目标交给正常武器 AI；只有地面敌人时仍停在施法距离支援部队。
func before_action(ctx: Dictionary) -> void:
	if not ctx.target.is_empty():
		return
	var sim = ctx.sim
	var standoff := float(config.ground_standoff)
	var nearest := INF
	var target: Dictionary = {}
	for enemy in sim.visible_enemies_near(owner.pos, standoff * 1.5, owner.team):
		if sim.definitions[enemy.kind].layer != "ground" or enemy.hp <= 0:
			continue
		var distance: float = owner.pos.distance_to(enemy.pos)
		if distance < nearest or (distance == nearest and enemy.id < target.id):
			target = enemy
			nearest = distance
	if not target.is_empty():
		var travel := minf(sim._movement_speed(owner) * ctx.dt, maxf(0.0, nearest - standoff))
		ctx.moves[owner.id] = owner.pos.move_toward(target.pos, travel)
		ctx.handled = true

func on_attack(ctx: Dictionary) -> bool:
	if int(ctx.strike) == 0 or ctx.target.is_empty():
		return false
	var options: Array = []
	for enemy in ctx.sim.visible_enemies_near(ctx.goal, config.scatter_radius, owner.team):
		if ctx.sim._can_hit_unit(owner, enemy, ctx.weapon):
			options.append(enemy)
	if options.is_empty():
		return true
	options.sort_custom(func(a,b): return int(a.id) < int(b.id))
	var index := posmod(hash([ctx.sim.journal.seed, owner.id, owner.attack_serial, ctx.strike]), options.size())
	var target: Dictionary = options[index]
	var sequence := {"source_id":owner.id, "team":owner.team, "kind":owner.kind, "target_id":target.id,
		"weapon":ctx.weapon, "impact_skills":ctx.impact_skills, "damage_multiplier":ctx.damage_multiplier}
	Projectiles.launch(ctx.sim, sequence, ctx.source_position, target.pos, ctx.strike, ctx.fire_offset)
	return true
