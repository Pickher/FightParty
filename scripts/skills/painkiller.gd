extends "res://scripts/skills/skill.gd"
const Status = preload("res://scripts/skills/services/status_service.gd")

func _init() -> void:
	# 先用药，再用剩下的能量维持光束。
	priority = -1

func on_spawn(_sim) -> void:
	state.charges = int(config.max_charges)
	state.next_cast_tick = 0
	state.recharge_tick = 0

func on_frame(ctx: Dictionary) -> void:
	var sim = ctx.sim
	var limit := int(config.max_charges)
	var recharge := maxi(1, ceili(float(config.cooldown) * sim.rules.tick_rate))
	# 两次共用一条充能队列。登机期间不施法，返回时按战场时钟补足次数。
	while int(state.charges) < limit and sim.tick >= int(state.recharge_tick):
		state.charges += 1
		state.recharge_tick = int(state.recharge_tick) + recharge if state.charges < limit else 0
	if state.charges == 0 or sim.tick < state.next_cast_tick or sim.airlift.claims.has(owner.id) or not can_pay_energy(sim):
		return

	var weapon: Dictionary = sim._weapon_stats(owner)
	var patient := {}
	var lowest := float(config.hp_ratio)
	for ally in sim.nearby_team(owner.pos, float(weapon.range), owner.team):
		if not Status.can_treat(sim, owner, ally, weapon, true) or Status.is_protected(ally, sim.tick):
			continue
		var ratio := float(ally.hp) / float(sim.catalog[ally.kind].hp)
		if ratio >= float(config.hp_ratio):
			continue
		Status.expire_painkiller(sim, ally)
		if not Status.has_debuff(ally, sim.tick):
			continue
		if patient.is_empty() or ratio < lowest or (ratio == lowest and ally.id < patient.id):
			patient = ally
			lowest = ratio
	if patient.is_empty() or not pay_energy(sim):
		return
	if state.charges == limit:
		state.recharge_tick = sim.tick + recharge
	state.charges -= 1
	state.next_cast_tick = sim.tick + ceili(float(config.cast_interval) * sim.rules.tick_rate)
	patient.painkiller_until_tick = sim.tick + ceili(float(config.duration) * sim.rules.tick_rate)
	patient.painkiller_source_id = owner.id
	patient.painkiller_heal_rate = float(config.heal_per_second)
	Status.cleanse(sim, patient)
	sim.events.append({"type":"skill_used", "skill":id, "id":owner.id, "target":patient.id, "team":owner.team})
