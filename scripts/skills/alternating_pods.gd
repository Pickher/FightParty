extends "res://scripts/skills/skill.gd"
## 一轮只用一个弹仓。武器负责段数与轮间隔，两侧分别从自己的末发开始装填。
func _init() -> void:
	view_fields = ["salvo_side", "salvo_heading"]

func on_spawn(_sim) -> void:
	state.next_pod = 0
	state.ready_at = [0.0, 0.0]

func _firing() -> bool:
	return owner.attack_phase == "firing" and owner.attack_weapon_id == config.mode_id

func on_frame(_ctx: Dictionary) -> void:
	if not _firing():
		_clear_aim()

func on_interrupted(_sim) -> void:
	_clear_aim()

func _clear_aim() -> void:
	state.erase("salvo_side")
	state.erase("salvo_heading")

func select_target(sim, target: Dictionary) -> Dictionary:
	# 序列始终使用原目标 ID。目标离开射程或阵亡后，车体也不能提前转向下一人。
	if not _firing() or target.get("id",0) == owner.attack_target_id:
		return target
	var original: Dictionary = sim.by_id.get(owner.attack_target_id,{})
	if original.is_empty() or original.hp <= 0 or original.team == owner.team or not sim.is_visible_to(owner.team,original):
		return {}
	return original

func before_action(ctx: Dictionary) -> void:
	if ctx.weapon.id != config.mode_id or not ctx.weapon_engaged or not ctx.armed or owner.attack_phase != "idle":
		return
	# 装填与换仓等待并行。即使攻速被提高，也不能绕过独立的装填时间。
	var start: float = float(ctx.sim.tick - 1) * ctx.dt
	var wait: float = state.ready_at[state.next_pod] - start
	if wait > float(ctx.dt) + 0.000001:
		ctx.armed = false
	elif wait > 0.0:
		# 公共时钟随后扣除当步时间，并保留步内实际开火偏移。
		owner.cooldown = maxf(owner.cooldown, wait * ctx.sim.skill_system.attack_rate(ctx.sim, owner))

func on_attack(ctx: Dictionary) -> bool:
	if ctx.weapon.id != config.mode_id:
		return false
	if ctx.strike == 0:
		state.salvo_side = -1 if state.next_pod == 0 else 1
		state.next_pod = 1 - state.next_pod
	var now: float = float(ctx.sim.tick - 1) * ctx.dt + ctx.fire_offset
	state.ready_at[1 - state.next_pod] = now + float(config.reload_seconds)
	var heading: Vector2 = ctx.source_position.direction_to(ctx.goal)
	if heading.is_zero_approx():
		heading = state.get("salvo_heading",Vector2.RIGHT if owner.team == 0 else Vector2.LEFT)
	state.salvo_heading = heading
	var lateral := Vector2(-heading.y,heading.x)
	ctx.source_position += heading * float(config.muzzle_forward) + lateral * float(config.muzzle_lateral) * int(state.salvo_side)
	# 保留通用追踪弹与每发独立的护甲结算。
	return false
