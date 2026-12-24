extends "res://scripts/skills/skill.gd"
## 发射后利用武器冷却折返。只记录开火点和撤退点，弹体及其弹射独立结算。

func on_attack(ctx: Dictionary) -> bool:
	var origin: Vector2 = ctx.source_position
	var home: Vector2 = ctx.sim.base_pos(owner.team)
	var direction := origin.direction_to(home)
	var away: Vector2 = ctx.goal.direction_to(origin)
	# 敌人绕到后方时，不能迎着它撤。重合时按阵营选择退路。
	if direction.dot(away) < 0.0 or direction.is_zero_approx():
		direction = away
	if direction.is_zero_approx():
		direction = Vector2.LEFT if owner.team == 0 else Vector2.RIGHT
	state.origin = origin
	state.destination = ctx.sim.clamp_to_field(origin + direction * float(config.retreat_distance))
	return false

func after_action(ctx: Dictionary) -> void:
	if state.is_empty():
		return
	if owner.attack_phase != "idle":
		return
	if not owner.attack_emitted or owner.cooldown <= 0.0:
		state.clear()
		return
	# 此时攻击时钟已推进一步。最多用前半段冷却后撤，受阻时也要按时折返。
	var step: float = ctx.dt
	var remaining := float(owner.cooldown) + step * float(owner.attack_rate)
	if state.has("destination"):
		if remaining > float(owner.attack_interval) * 0.5 and not owner.pos.is_equal_approx(state.destination):
			_move(ctx, state.destination)
			return
		state.erase("destination")
	# 退到发现范围外时沿原路切回。一旦重新发现目标就交回常规索敌。
	if not ctx.target.is_empty() or ctx.weapon_engaged or owner.pos.is_equal_approx(state.origin):
		state.clear()
		return
	_move(ctx, state.origin)

func _move(ctx: Dictionary, destination: Vector2) -> void:
	var travel: float = ctx.sim._march_speed(owner) * ctx.dt
	ctx.moves[owner.id] = ctx.sim.clamp_to_field(owner.pos.move_toward(destination, travel))

func on_interrupted(_sim) -> void:
	state.clear()
