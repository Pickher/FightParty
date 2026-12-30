extends "res://scripts/skills/skill.gd"
## 活体炮击。只在出手前选落点，弹道和实际命中交给普通射弹系统。
func _init() -> void:
	view_fields = ["shell_aim", "shell_launch_tick", "shell_retreating"]

func moves_while_attacking() -> bool:
	return true

func _priority(sim, victim: Dictionary) -> int:
	if sim.is_structure(victim):return 0
	var stats: Dictionary = sim.catalog[victim.kind]
	var light: bool = stats.armor_type == "light"
	if light and stats.tags.has("biological"):return 4
	if stats.tags.has("caster") or stats.skills.has("healing") or float(stats.range) > 1.5:return 3
	return 2 if light else 1

## 使用上一步的实际速度估计相遇点。
func _lead(sim, weapon: Dictionary, point: Vector2, velocity: Vector2) -> Vector2:
	var delta: Vector2 = point - owner.pos
	var speed := float(weapon.delivery.speed)
	var a := speed * speed - velocity.length_squared()
	if a > 0.0001:
		var b := delta.dot(velocity)
		delta += velocity * ((b + sqrt(b*b + a * delta.length_squared())) / a)
	return sim.clamp_to_field(owner.pos + delta.limit_length(weapon.range))

## 已经飞出的爆鼠和友方母体本步排定的炮击都占用预期伤害。
func _incoming(sim, weapon: Dictionary) -> Array:
	var result := []
	var now := float(sim.tick - 1) / float(sim.rules.tick_rate)
	for shell in sim.projectiles:
		if shell.team == owner.team and shell.weapon.id == weapon.id:
			result.append({"point":shell.goal, "time":maxf(0.0, shell.impact_time - now), "scale":shell.damage_multiplier})
	for sequence in sim.attack_sequences:
		if sequence.team == owner.team and sequence.weapon.id == weapon.id:
			var source: Dictionary = sim.by_id.get(sequence.source_id, {})
			var point: Vector2 = source.get("shell_aim", sequence.goal)
			var time: float = sequence.start_offset + sequence.source.distance_to(point) / weapon.delivery.speed
			result.append({"point":point, "time":time, "scale":sequence.damage_multiplier})
	return result

func _covered(sim, weapon: Dictionary, victim: Dictionary, velocity: Vector2, reach: float, pending: Array) -> bool:
	var health := float(victim.hp) + float(victim.shield)
	for shell in pending:
		var point: Vector2 = victim.pos + velocity * shell.time
		if point.distance_squared_to(shell.point) <= reach * reach:
			health -= sim.expected_damage(weapon, victim) * shell.scale
			if health <= 0:return true
	return false

func on_target(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if owner.brood_ammo <= 0 or owner.cooldown > ctx.dt * sim.skill_system.attack_rate(sim,owner) + 0.00001:
		return
	var weapon: Dictionary = sim._weapon_stats(owner)
	var enemies: Array = sim.visible_enemies_near(owner.pos, weapon.range, owner.team)
	if enemies.is_empty():return
	var pending := _incoming(sim, weapon)
	var candidates := []
	var has_target := false
	for enemy in enemies:
		if enemy.hp <= 0 or not sim._weapon_affects_unit(owner, enemy, weapon):continue
		has_target = true
		var velocity: Vector2 = ctx.get("motion",{}).get(enemy.id, Vector2.ZERO) / ctx.dt
		# 瞬移等异常位移不用于外推。
		if velocity.length() >= weapon.delivery.speed:velocity = Vector2.ZERO
		var reach := float(weapon.splash) + float(sim.body_radius(enemy))
		if _covered(sim, weapon, enemy, velocity, reach, pending):continue
		var point := _lead(sim, weapon, enemy.pos, velocity)
		candidates.append({"unit":enemy, "point":point, "reach":reach})
	if candidates.is_empty():
		# 不因已有足量在途炮弹而放弃当前阵位、向敌阵冲锋。
		if has_target:ctx.armed = false
		return
	var best := -1
	var farthest := -1.0
	for primary in candidates:
		# 只看和主目标爆炸范围相交的小群。相隔略大于半径的两人可以瞄准中点。
		var neighbors := []
		var center := Vector2.ZERO
		for other in candidates:
			if primary.point.distance_to(other.point) <= primary.reach + other.reach:
				neighbors.append(other)
				center += other.point
		center /= neighbors.size()
		var tier := _priority(sim, primary.unit)
		var distance: float = owner.pos.distance_squared_to(primary.unit.pos)
		for aim in [primary.point, center]:
			if aim.distance_to(primary.point) > primary.reach:continue
			var count := 0
			for other in neighbors:
				if aim.distance_to(other.point) <= other.reach:count += 1
			var score := count * 5 + tier
			if score < best:continue
			if score == best and (distance < farthest or (distance == farthest and primary.unit.id >= ctx.target.id)):continue
			best = score
			farthest = distance
			ctx.target = primary.unit
			state.shell_aim = aim
			state.aim_target = primary.unit.id
			state.aim_tick = sim.tick

func before_action(ctx: Dictionary) -> void:
	if owner.brood_ammo <= 0:ctx.armed = false

func after_action(ctx: Dictionary) -> void:
	var sim = ctx.sim
	state.shell_retreating = false
	if owner.brood_ammo <= 0:ctx.moves.erase(owner.id)
	var preferred := float(config.preferred_distance)
	var threat := {}
	var nearest := preferred
	for enemy in sim.visible_enemies_near(owner.pos, preferred, owner.team):
		if enemy.hp <= 0 or sim.is_structure(enemy) or not sim._weapon_affects_unit(owner, enemy, ctx.weapon):continue
		var distance: float = owner.pos.distance_to(enemy.pos)
		if distance < nearest or (distance == nearest and enemy.id < threat.get("id", INF)):
			nearest = distance
			threat = enemy
	if threat.is_empty():return
	# 退让距离按最近的地面敌人计算，炮口仍可以瞄准远处的后排。
	var rear := Vector2.LEFT if owner.team == 0 else Vector2.RIGHT
	var away: Vector2 = (threat.pos.direction_to(owner.pos) + rear).normalized()
	# 受到正后方夹击时先侧移，不反向冲进敌方阵地。
	if away.is_zero_approx():away = Vector2.UP
	var step := minf(preferred - nearest, sim._march_speed(owner) * ctx.dt)
	if step <= 0:return
	ctx.moves[owner.id] = sim.clamp_to_field(owner.pos + away * step)
	state.shell_retreating = ctx.moves[owner.id] != owner.pos

func drive_interfered(ctx: Dictionary, _destination: Vector2, _stop: float) -> void:
	state.shell_retreating = false
	if owner.brood_ammo <= 0:ctx.moves.erase(owner.id)

func on_attack(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if sim.is_interfered(owner):return true
	if not ctx.target.is_empty():
		if ctx.target.hp <= 0 or not sim._can_hit_unit(owner, ctx.target, ctx.weapon):return true
		if state.get("aim_tick") == sim.tick and state.aim_target == ctx.target.id:
			ctx.goal = state.shell_aim
	elif not ctx.goal.is_equal_approx(sim.base_pos(1-int(owner.team))):
		return true
	# 到真正出膛时才扣弹。返回 false 让攻击序列继续创建固定落点的弹体。
	if not sim.skill_system.get_component(owner, "brood_ammo").consume(sim):return true
	state.shell_launch_tick = sim.tick
	state.shell_aim = ctx.goal
	publish()
	return false
