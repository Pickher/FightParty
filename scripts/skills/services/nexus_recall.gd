extends RefCounted

## 枢纽每波获得有限次数的召回，不创建可被当作舰船攻击的场上单位。
static func arm(sim, team: int) -> void:
	var config: Dictionary = sim.catalog.mothership.tactics.recall
	sim.nexus_recalls[team] = int(config.charges)

static func step(sim) -> void:
	if int(sim.nexus_recalls[0]) + int(sim.nexus_recalls[1]) == 0:
		return
	var config: Dictionary = sim.catalog.mothership.tactics.recall
	for team in range(2):
		if int(sim.nexus_recalls[team]) <= 0 or sim.unit_tactic(team, "mothership") != "recall":
			continue
		var patient := {}
		var lowest := INF
		for ally in sim.units:
			if ally.team != team or ally.hp <= 0 or not sim.has_tag(ally, "massive"):
				continue
			if int(ally.get("recall_immune_until_tick", 0)) > sim.tick:
				continue
			var fraction: float = ally.hp / sim.definitions[ally.kind].max_hp
			if fraction <= float(config.hp_ratio) and (fraction < lowest or (is_equal_approx(fraction, lowest) and ally.id < patient.id)):
				patient = ally
				lowest = fraction
		if patient.is_empty():
			continue
		var from: Vector2 = patient.pos
		var layout: Dictionary = sim.rules.layout
		patient.pos = sim.mirror_point(team, Vector2(float(layout.spawn_x), float(layout.spawn_y)))
		patient.prev = patient.pos
		sim.teleports[patient.id] = true
		sim.unit_model(patient).cancel_attack()
		patient.locked_target_id = 0
		patient.recall_hold_until_tick = sim.tick + ceili(float(config.hold_seconds) * float(sim.rules.tick_rate))
		patient.recall_immune_until_tick = patient.recall_hold_until_tick + ceili(float(config.immunity_seconds) * float(sim.rules.tick_rate))
		sim.nexus_recalls[team] -= 1
		sim.events.append({"type":"mobility","from":from,"to":patient.pos,"team":team,"kind":patient.kind})
