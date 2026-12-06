extends "res://scripts/skills/mobile_attack.gd"

## 按指定的远程武器保持距离。近程武器仍按自己的射程开火。
var outer_weapon: Dictionary

func on_spawn(sim) -> void:
	outer_weapon = sim.definitions[owner.kind].weapons[config.mode_id].to_data()
	state.withdrawing = false

func modify_search(_sim, _weapon: Dictionary) -> Dictionary:
	return outer_weapon

func on_frame(ctx: Dictionary) -> void:
	# 同一步不同波次的旗舰共享场上兵力统计，宝库和防御塔不算援军。
	if not ctx.has("fleet_unit_counts"):
		var counts := [0, 0]
		for unit in ctx.sim.units:
			if unit.hp > 0 and not ctx.sim.is_structure(unit):
				counts[unit.team] += 1
		ctx.fleet_unit_counts = counts
	state.withdrawing = int(ctx.fleet_unit_counts[owner.team]) <= 1

func select_target(sim, target: Dictionary) -> Dictionary:
	state.erase("nearest_position")
	if target.is_empty() or state.withdrawing:
		return target
	var nearest := target
	var nearest_sq: float = owner.pos.distance_squared_to(target.pos)
	# 锁定目标还在时，也要看见逼得更近的对手，避免为了追着原目标而冲进敌群。
	for other in sim.visible_enemies_near(owner.pos, minf(sqrt(nearest_sq), outer_weapon.range), owner.team):
		if other.hp <= 0 or not sim._weapon_affects_unit(owner, other, outer_weapon):
			continue
		var dist_sq: float = owner.pos.distance_squared_to(other.pos)
		if dist_sq < nearest_sq or (is_equal_approx(dist_sq, nearest_sq) and other.id < nearest.id):
			nearest = other
			nearest_sq = dist_sq
	state.nearest_position = nearest.pos
	return target

func after_action(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if state.withdrawing:
		var home: Vector2 = sim.base_pos(owner.team)
		var step_distance: float = sim._movement_speed(owner) * float(ctx.dt)
		ctx.moves[owner.id] = sim.clamp_to_field(owner.pos.move_toward(home, step_distance))
		return
	# 留很小的浮点容差，使停在外圈时武器能持续开火。
	var reach: float = maxf(0.0, float(outer_weapon.range) - 0.01)
	if state.has("nearest_position"):
		maintain_distance(ctx, state.nearest_position, reach)
	elif ctx.goal.is_equal_approx(sim.base_pos(1 - int(owner.team))):
		maintain_distance(ctx, ctx.goal, reach + float(sim.rules.layout.base_radius))
