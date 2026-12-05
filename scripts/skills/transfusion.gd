extends "res://scripts/skills/skill.gd"

func on_frame(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if sim.tick < int(state.get("ready_tick", 0)) or not can_pay_energy(sim):
		return
	var patient: Dictionary = {}
	var lowest := float(config.health_ratio)
	for ally in sim.nearby_team(owner.pos, config.range, owner.team):
		var stats: Dictionary = sim.catalog[ally.kind]
		if ally.id == owner.id or ally.hp <= 0 or stats.hp < config.min_max_health:
			continue
		if not sim.has_tag(ally,"biological") or sim.has_tag(ally,"unhealable") or stats.get("status", "") == "summoned" or ally.get("summoned", false):
			continue
		if ally.kind == "overlord" or sim.is_structure(ally):
			continue
		var ratio := (float(ally.hp) + float(ctx.heals.get(ally.id, 0.0))) / float(stats.hp)
		if ratio < lowest or (not patient.is_empty() and is_equal_approx(lowest, ratio) and ally.id < patient.id):
			patient = ally
			lowest = ratio
	if patient.is_empty() or not pay_energy(sim):
		return
	ctx.heals[patient.id] = float(ctx.heals.get(patient.id, 0.0)) + float(config.heal)
	# The periodic regeneration belongs to the patient and survives the caster.
	# Reapplication refreshes the regeneration while the initial heal still lands.
	var ongoing: Dictionary = {}
	for effect in sim.support_fields:
		if effect.type == "transfusion" and effect.target_id == patient.id:
			ongoing = effect
			break
	if ongoing.is_empty():
		ongoing = {"type":"transfusion", "target_id":patient.id, "elapsed":0.0}
		sim.support_fields.append(ongoing)
	ongoing.pulses = int(config.pulses)
	ongoing.period = float(config.period)
	ongoing.heal = float(config.pulse_heal)
	state.ready_tick = sim.tick + ceili(float(config.cooldown) * sim.rules.tick_rate)
	sim.events.append({"type":"heal", "from":owner.pos, "to":patient.pos, "kind":owner.kind, "team":owner.team})
