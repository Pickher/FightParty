extends "res://scripts/skills/skill.gd"
## 车头与武器朝向分离。用公共攻击时钟切换进退，转弯半径随实际车速变化。

var turn_rate: float

func _init() -> void:
	view_fields = ["bike_heading"]

func on_spawn(sim) -> void:
	turn_rate = deg_to_rad(float(config.turn_degrees))
	state.bike_heading = Vector2.RIGHT if owner.team == 0 else Vector2.LEFT
	state.speed = float(sim.definitions[owner.kind].speed)
	state.serial = int(owner.attack_serial)
	state.side = 0.0
	state.budget = 0.0

func moves_while_attacking() -> bool:
	return true

## 只在入弯或遇阻时检查侧面空间。优先避开场边和密集的地面单位。
func _open_side(sim) -> float:
	var heading: Vector2 = state.bike_heading
	var radius := maxf(float(state.speed) / turn_rate, 1.0)
	var best := INF
	var side := 1.0
	for sign_value in [1.0, -1.0]:
		var probe: Vector2 = owner.pos + heading.rotated(sign_value * PI / 2.0) * radius * 1.5
		var cost: float = 10.0 * probe.distance_to(sim.clamp_to_field(probe))
		for other in sim._nearby(probe, radius):
			if other.id == owner.id or sim.catalog[other.kind].layer != "ground":
				continue
			if other.team == owner.team or sim.is_visible_to(owner.team, other):
				cost += sim.body_radius(other)
		if cost < best:
			best = cost
			side = sign_value
	return side

func after_action(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if int(owner.attack_serial) != int(state.serial):
		# 记录重新切入的地点，避免冷却结束后追踪已经丢失的敌人。
		state.serial = int(owner.attack_serial)
		state.front = ctx.goal
		state.danger = ctx.goal
		state.threat_id = 0
		state.safe = float(config.min_distance)
		state.erase("detour")
		if state.side == 0.0:
			state.side = _open_side(sim)
		if ctx.target.is_empty() and sim.base_has_defense(1 - int(owner.team)):
			state.safe = maxf(float(state.safe), float(sim.catalog.gate_tower.range) + float(config.range_margin))
	if _withdrawing(ctx):
		return

	var goal: Vector2 = ctx.goal
	var attacking: bool = not ctx.target.is_empty() or goal.is_equal_approx(sim.base_pos(1 - int(owner.team)))
	if state.has("front"):
		# 撤到索敌范围外后，先回到上次交战位置。重新发现目标就交给常规索敌。
		if ctx.target.is_empty() and not goal.is_equal_approx(state.front) and owner.pos.distance_to(state.front) > float(ctx.weapon.range):
			goal = state.front
			attacking = false
		else:
			state.erase("front")
	var direction: Vector2 = owner.pos.direction_to(goal)
	var limit: float = sim._march_speed(owner)
	var speed := minf(limit, float(state.speed) + limit * float(ctx.dt))
	var lead := speed * float(config.lead_seconds)
	if attacking and float(ctx.distance) <= float(ctx.reach) + lead:
		if state.side == 0.0:
			state.side = _open_side(sim)
			state.turn_left = float(config.lead_seconds) + float(ctx.dt)
		# 预转一次。敌人后退导致错过投掷距离时恢复追近。
		if float(state.get("turn_left", 0.0)) > 0.00001 and state.bike_heading.dot(direction) > 0.75:
			direction = direction.rotated(float(state.side) * PI / 2.0)
			state.turn_left -= float(ctx.dt)
	else:
		state.side = 0.0
	_drive(ctx, direction, speed)

func _withdrawing(ctx: Dictionary) -> bool:
	if not state.has("front") or float(owner.cooldown) <= 0.00001:
		return false
	# 仅从本步常规索敌读取追兵。目标脱离视野后沿用最后可见位置。
	if not ctx.target.is_empty():
		state.danger = ctx.target.pos
		if int(state.threat_id) != int(ctx.target.id):
			state.threat_id = int(ctx.target.id)
			var enemy_range: float = ctx.sim._weapon_stats(ctx.target).range
			state.safe = maxf(float(config.min_distance), enemy_range + float(config.range_margin))
	var away: Vector2 = owner.pos - state.danger
	var distance := away.length()
	var direction: Vector2 = away.normalized() if distance > 0.001 else state.bike_heading
	# 在安全距离附近沿切线巡行，冷却期间不因新的索敌结果突然回头。
	if distance >= float(state.safe):
		direction = direction.rotated(-float(state.side) * PI / 2.0)
	elif state.bike_heading.dot(direction) < -0.98:
		direction = state.bike_heading.rotated(float(state.side) * PI / 2.0)
	var limit: float = ctx.sim._march_speed(owner)
	var cruise := minf(limit, float(config.cruise_speed))
	_drive(ctx, direction, minf(limit, move_toward(float(state.speed), cruise, 2.0 * float(ctx.dt))))
	return true

func drive_interfered(ctx: Dictionary, destination: Vector2, stop: float) -> void:
	if stop > 0.0 and state.has("front"):
		state.danger = destination
	if _withdrawing(ctx):
		return
	var distance: float = maxf(0.0, owner.pos.distance_to(destination) - stop)
	var speed: float = minf(ctx.sim._march_speed(owner), distance / float(ctx.dt))
	_drive(ctx, owner.pos.direction_to(destination), speed)

func _drive(ctx: Dictionary, direction: Vector2, speed: float) -> void:
	# 由地面占位系统截停撞车的一步，后续绕行也受转向角速度限制。
	ctx.combat_detour_goals.erase(owner.id)
	ctx.spacing_only[owner.id] = true
	ctx.moves.erase(owner.id)
	var heading: Vector2 = state.bike_heading
	var dt := float(ctx.dt)
	var motion: Vector2 = ctx.motion.get(owner.id, Vector2.ZERO)
	if float(state.budget) > 0.001 and motion.length() < float(state.budget) * 0.25 and not state.has("detour"):
		state.detour = heading.rotated(_open_side(ctx.sim) * deg_to_rad(100.0))
		state.detour_time = deg_to_rad(100.0) / turn_rate + 0.4
	if state.has("detour"):
		direction = state.detour
		speed = minf(speed, float(config.cruise_speed))
		state.detour_time -= dt
		if state.detour_time <= 0.0:
			state.erase("detour")
	if direction.is_zero_approx():
		speed = 0.0
	state.speed = speed
	state.budget = speed * dt
	if speed <= 0.0:
		if motion.is_zero_approx() and not direction.is_zero_approx():
			state.bike_heading = direction
		return
	# 这一步按圆弧的弦推进，使用中点航向。场边无法走完整步时刹停再绕行。
	var turn := clampf(heading.angle_to(direction), -turn_rate * dt, turn_rate * dt)
	state.bike_heading = heading.rotated(turn).normalized()
	var travel := speed * dt
	if absf(turn) > 0.00001:
		travel *= 2.0 * sin(0.5 * turn) / turn
	var next: Vector2 = owner.pos + heading.rotated(turn * 0.5) * travel
	if next == ctx.sim.clamp_to_field(next):
		ctx.moves[owner.id] = next
