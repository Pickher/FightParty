extends "res://scripts/skills/skill.gd"
## 外部爆鼠只在接到护卫任务或没有母体时作战。已经点燃的爆鼠不再参与调度。
const Areas = preload("res://scripts/skills/services/area_service.gd")

func _init() -> void:
	view_fields = ["rat_phase", "brood_id", "load_ticks"]

func on_spawn(_sim) -> void:
	state.rat_phase = "roll"
	state.brood_id = 0
	state.load_ticks = 0

func _release(sim) -> void:
	var carrier = sim.brood_carriers.get(state.brood_id)
	if carrier != null:carrier.reservations.erase(owner.id)
	state.brood_id = 0
	state.load_ticks = 0

func on_removed(sim) -> void:
	_release(sim)

func on_interrupted(sim) -> void:
	_release(sim)
	state.rat_phase = "roll"

func _choose(sim):
	var best = null
	var best_rank := 0
	var nearest := INF
	for carrier in sim.brood_carriers.values():
		var mother: Dictionary = carrier.owner
		if mother.team != owner.team or mother.hp <= 0:continue
		var distance: float = owner.pos.distance_to(mother.pos)
		var rank := 1
		if carrier.state.brood_alert and distance <= config.guard_radius:
			rank = 4
		elif carrier.can_reserve(owner.id) and not sim.is_interfered(mother):
			rank = 3 if carrier.reservations.has(owner.id) else 2
		if rank > best_rank or (rank == best_rank and distance < nearest):
			best = carrier
			nearest = distance
			best_rank = rank
	return best

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if state.rat_phase == "fuse":return false
	var carrier = _choose(sim)
	if carrier == null:
		_release(sim)
		state.rat_phase = "roll"
		return false
	var mother: Dictionary = carrier.owner
	if state.brood_id != mother.id:_release(sim)
	var distance: float = owner.pos.distance_to(mother.pos)
	if carrier.state.brood_alert and distance <= config.guard_radius:
		_release(sim)
		state.brood_id = mother.id
		state.rat_phase = "guard"
		return false
	state.brood_id = mother.id
	var stop: float = config.standby_distance
	if carrier.can_reserve(owner.id) and not sim.is_interfered(mother):
		carrier.reservations[owner.id] = true
		stop = sim.body_radius(owner) + sim.body_radius(mother)
		if carrier.can_reach(sim,owner):
			state.rat_phase = "load"
			state.load_ticks += 1
			if state.load_ticks >= ceili(config.load_seconds * sim.rules.tick_rate):
				carrier.pending.append(int(owner.id))
		else:
			state.rat_phase = "approach"
			state.load_ticks = 0
	else:
		carrier.reservations.erase(owner.id)
		state.load_ticks = 0
		state.rat_phase = "standby"
	if distance > stop:
		var stride: float = minf(distance - stop, sim._march_speed(owner) * ctx.dt)
		ctx.moves[owner.id] = owner.pos.move_toward(mother.pos, stride)
		ctx.combat_detour_goals[owner.id] = mother.pos
	return true

func discovery_radius(_sim, value: float) -> float:
	return maxf(value, config.search_radius)

func has_target_priority() -> bool:
	return state.rat_phase == "roll"

func target_priority(sim, victim: Dictionary) -> int:
	var weapon: Dictionary = sim.definitions[owner.kind].primary_weapon_data
	if owner.pos.distance_to(victim.pos) <= sim.attack_reach(owner, victim, weapon):return 100
	if sim.is_structure(victim):return 0
	var score := 1 + int(sim.has_tag(victim,"biological")) + int(sim.has_tag(victim,"light"))
	for other in sim.visible_enemies_near(victim.pos, weapon.splash + sim.max_body_radius, owner.team):
		if other.id == victim.id or sim.definitions[other.kind].layer != "ground":continue
		if victim.pos.distance_to(other.pos) <= weapon.splash + sim.body_radius(other):score += 3
	return score

func select_target(sim, target: Dictionary) -> Dictionary:
	if state.rat_phase != "guard":return target
	var carrier = sim.brood_carriers.get(state.brood_id)
	if carrier == null:return target
	var mother: Dictionary = carrier.owner
	var nearest := INF
	var best := {}
	for enemy in sim.visible_enemies_near(mother.pos, carrier.config.safe_radius, owner.team):
		if enemy.hp <= 0 or sim.is_structure(enemy) or sim.definitions[enemy.kind].layer != "ground":continue
		var distance: float = enemy.pos.distance_squared_to(mother.pos)
		if distance < nearest:
			best = enemy
			nearest = distance
	return best

func before_action(ctx: Dictionary) -> void:
	# 解除警戒前在原地等待，不去追离开警戒圈的敌人。
	if state.rat_phase == "guard" and ctx.target.is_empty():ctx.handled = true

func after_action(_ctx: Dictionary) -> void:
	if owner.attack_phase == "firing":state.rat_phase = "fuse"

func movement_multiplier(_sim) -> float:
	return 0.0 if state.rat_phase == "fuse" else 1.0

func on_attack(ctx: Dictionary) -> bool:
	# 点燃要求贴身，爆炸按真实半径。只改本段武器副本，复用周身伤害并只结算一次。
	ctx.weapon.range = maxf(0.0, ctx.weapon.splash - ctx.sim.body_radius(owner))
	ctx.sim.self_destruct[owner.id] = true
	return false

func on_death(ctx: Dictionary) -> void:
	# 主动引爆已通过周身攻击结算。被击杀时，沿用同一武器的伤害和碰撞半径。
	var sim = ctx.sim
	if sim.self_destruct.has(owner.id):return
	var blast: Dictionary = sim.definitions[owner.kind].primary_weapon_data.duplicate()
	blast.radius = blast.splash
	blast.intersect_body = true
	Areas.launch(sim,owner,owner.pos,blast)
