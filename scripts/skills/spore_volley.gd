extends "res://scripts/skills/skill.gd"
const Projectiles = preload("res://scripts/skills/services/projectile_service.gd")

func modify_weapon(_sim, weapon: Dictionary) -> Dictionary:
	if owner.get("tactic","assault") != "support":
		return weapon
	return config.support_weapon

func on_spawn(sim) -> void:
	config.support_weapon = sim.definitions[owner.kind].weapons[str(config.support_mode)].to_data()

func before_target(ctx: Dictionary) -> bool:
	if owner.get("tactic","assault") != "support":
		return false
	# The original support tactic uses a harmless stop weapon with range 8.
	var goal: Vector2 = ctx.sim.march_goal(owner)
	var nearest := INF
	for enemy in ctx.sim.visible_enemies_near(owner.pos, float(config.support_weapon.range) * 1.5, owner.team):
		var distance: float = owner.pos.distance_squared_to(enemy.pos)
		if distance < nearest:
			nearest = distance
			goal = enemy.pos
	var travel := float(ctx.sim._movement_speed(owner)) * float(ctx.dt)
	if nearest < INF:
		travel = minf(travel, maxf(0.0, sqrt(nearest) - float(config.support_weapon.range)))
	ctx.moves[owner.id] = owner.pos.move_toward(goal, travel)
	return true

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
