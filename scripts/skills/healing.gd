extends "res://scripts/skills/skill.gd"
const AttackTypes = preload("res://scripts/attacks/attack_registry.gd")
const Status = preload("res://scripts/skills/services/status_service.gd")

func _init() -> void:
	priority = 0

func _available(sim, ally: Dictionary, weapon: Dictionary, claims: Dictionary) -> bool:
	if not Status.can_treat(sim, owner, ally, weapon, config.get("biological_only", false)):
		return false
	if float(ally.hp) >= float(sim.catalog[ally.kind].hp):
		return false
	if not config.get("exclusive", false):
		return true
	# 药效期间可以由原施药者继续照护，其他医疗兵分流给别的伤员。
	if Status.is_protected(ally, sim.tick):
		return ally.painkiller_source_id == owner.id
	return claims.get(ally.id, owner.id) == owner.id

func on_frame(ctx: Dictionary) -> void:
	if not config.get("exclusive", false):
		return
	# 先为仍可维持的光束登记伤员，避免排在前面的空闲医疗兵抢走别人的治疗目标。
	if not ctx.has("healing_claims"):
		ctx.healing_claims = {}
	var sim = ctx.sim
	var previous: Dictionary = sim.by_id.get(state.get("patient_id", 0), {})
	state.erase("patient_id")
	if previous.is_empty() or sim.airlift.claims.has(owner.id) or not can_pay_energy(sim):
		return
	var weapon: Dictionary = sim._weapon_stats(owner)
	if owner.pos.distance_to(previous.pos) <= float(weapon.range) and _available(sim, previous, weapon, ctx.healing_claims):
		ctx.healing_claims[previous.id] = owner.id

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	sim._tick_attack_clock(owner, ctx.dt)
	var weapon: Dictionary = sim._weapon_stats(owner)
	var attack_behavior := AttackTypes.for_weapon(weapon)
	var forward: float = 1.0 if owner.team == 0 else -1.0
	var front: Dictionary = {}
	for ally in sim.units:
		if ally.team != owner.team or sim.is_structure(ally) or sim.catalog[ally.kind].get("skills",{}).has("healing") or sim.catalog[ally.kind].get("layer","ground") != "ground":
			continue
		if front.is_empty() or float(ally.pos.x) * forward > float(front.pos.x) * forward:
			front = ally
	var goal := Vector2(sim.mirror_x(owner.team, float(sim.rules.layout.spawn_x)), owner.pos.y)
	var safe_x: float = goal.x * forward
	if not front.is_empty():
		safe_x = float(front.pos.x) * forward - float(config.follow_distance)
		goal = Vector2(safe_x * forward, front.pos.y)
	var search := float(weapon.range) * 1.5
	for enemy in sim.visible_enemies_near(owner.pos, search, int(owner.team)):
		safe_x = minf(safe_x, float(enemy.pos.x) * forward - float(config.danger_distance))

	var claims: Dictionary = ctx.get("healing_claims", {})
	var patient: Dictionary = {}
	var chase: Dictionary = {}
	var best_ratio := INF
	var chase_ratio := INF
	var current_id := attack_behavior.current_target(owner) if attack_behavior.is_continuous() else 0
	if can_pay_energy(sim):
		for ally in sim.nearby_team(owner.pos, search, owner.team):
			if not _available(sim, ally, weapon, claims):
				continue
			var ratio: float = float(ally.hp) / float(sim.catalog[ally.kind].hp)
			if owner.pos.distance_to(ally.pos) > float(weapon.range):
				if ratio < chase_ratio or (ratio == chase_ratio and ally.id < chase.id):
					chase = ally
					chase_ratio = ratio
				continue
			# 只要原伤员仍在射程内且可治疗，就保持光束。
			if ally.id == current_id:
				patient = ally
				break
			if ratio < best_ratio or (ratio == best_ratio and ally.id < patient.id):
				patient = ally
				best_ratio = ratio
	if not patient.is_empty():
		goal = owner.pos
		if config.get("exclusive", false):
			claims[patient.id] = owner.id
			state.patient_id = patient.id
		if attack_behavior.is_continuous():
			ctx.healing_energy_per_period = float(config.get("energy_cost", 0))
			attack_behavior.tick(ctx, owner, weapon, patient, int(patient.id), true)
		elif float(owner.cooldown) <= 0.00001 and pay_energy(sim):
			owner.cooldown = float(sim.catalog[owner.kind].interval)
			ctx.heals[patient.id] = float(ctx.heals.get(patient.id,0.0)) + float(config.get("heal",weapon.healing))
			sim.events.append({"type":"heal","from":owner.pos,"to":patient.pos,"kind":owner.kind,"team":owner.team})
	else:
		if config.get("exclusive", false) and owner.has("beam_state"):
			owner.locked_target_id = 0
			owner.beam_state.accumulator = 0.0
		if not chase.is_empty() and not front.is_empty():
			goal = chase.pos
	# 即使正在治疗，也必须退回前排后方或远离逼近的敌军。
	goal.x = minf(float(goal.x) * forward, safe_x) * forward
	goal = sim.clamp_to_field(goal)
	ctx.moves[owner.id] = owner.pos.move_toward(goal, sim._movement_speed(owner) * ctx.dt)
	return true
