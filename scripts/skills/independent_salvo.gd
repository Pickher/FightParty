extends "res://scripts/skills/skill.gd"

const Projectiles = preload("res://scripts/skills/services/projectile_service.gd")

var weapon: Dictionary

func on_spawn(sim) -> void:
	weapon = sim.definitions[owner.kind].weapons[config.mode_id].to_data()
	state.random_state = posmod(int(sim.journal.seed) + int(owner.id) * 104729, 2147483646) + 1
	state.elapsed = 0.0
	state.remaining = 0
	state.cooldown = 0.0

## 每段重新搜索一个可见敌人。独立计时，不改变普通武器的锁定、冷却或移动。
func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	var dt: float = float(ctx.dt) * sim.skill_system.attack_rate(sim, owner)
	if dt <= 0.0:
		return false
	var frame_time := dt
	if float(state.cooldown) > 0.0:
		frame_time = maxf(0.0, dt - float(state.cooldown))
		state.cooldown = maxf(0.0, float(state.cooldown) - dt)
	if int(state.remaining) == 0 and float(state.cooldown) > 0.0:
		return false
	var targets := []
	for enemy in sim.visible_enemies_near(owner.pos, float(weapon.range), int(owner.team)):
		if enemy.hp > 0 and sim._weapon_affects_unit(owner, enemy, weapon):
			targets.append(enemy)
	var attack_base: bool = bool(weapon.attacks_base) and owner.pos.distance_to(sim.base_pos(1-int(owner.team))) <= float(weapon.range) + float(sim.rules.layout.base_radius)
	if int(state.remaining) == 0:
		if targets.is_empty() and not attack_base:
			return false
		state.remaining = int(weapon.hit_count)
		state.elapsed = 0.0
		state.cooldown = float(weapon.attack_duration) + float(weapon.interval) - frame_time
	else:
		frame_time = dt
	targets.sort_custom(func(a,b): return int(a.id) < int(b.id))
	var gap: float = float(weapon.attack_duration) / float(weapon.hit_count)
	state.elapsed += frame_time
	while int(state.remaining) > 0 and float(state.elapsed) + 0.000001 >= gap:
		state.elapsed -= gap
		var index: int = int(weapon.hit_count) - int(state.remaining)
		state.remaining -= 1
		if targets.is_empty() and not attack_base:
			continue
		var target_id: int = -1 - (1-int(owner.team))
		var goal: Vector2 = sim.base_pos(1-int(owner.team))
		if not targets.is_empty():
			state.random_state = (int(state.random_state) * 48271) % 2147483647
			var chosen: Dictionary = targets[int(state.random_state) % targets.size()]
			target_id = int(chosen.id)
			goal = chosen.pos
		var sequence := {"source_id":owner.id, "kind":owner.kind, "team":owner.team, "weapon":weapon,
			"target_id":target_id, "impact_skills":{}, "damage_multiplier":1.0}
		var offset := clampf(float(ctx.dt) * (1.0 - float(state.elapsed)/dt), 0.0, float(ctx.dt))
		Projectiles.launch(sim, sequence, owner.pos, goal, index, offset)
		sim.mark_engaged(owner)
	return false
