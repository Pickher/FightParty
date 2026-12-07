extends RefCounted
## Persistent effects are owned by the battlefield, including after a caster dies.

static func weapon(sim, unit: Dictionary, stats: Dictionary) -> Dictionary:
	var reduction := 0.0
	if sim.tick < int(unit.get("cloud_until",0)):
		reduction += float(unit.cloud_range_loss)
	if sim.tick < int(unit.get("bomb_until",0)):
		reduction += float(unit.bomb_range_loss)
	if reduction <= 0.0:
		return stats
	var adjusted := stats.duplicate()
	adjusted.range = maxf(0.0, float(stats.range) - reduction)
	if adjusted.range == 0.0:
		adjusted.range_from_edge = true
	return adjusted

static func movement_multiplier(sim, unit: Dictionary) -> float:
	if sim.tick == int(unit.get("cloud_held_tick",-1)):
		return 0.0
	if sim.tick == int(unit.get("creep_tick",-1)):
		return float(unit.creep_speed)
	return 1.0

static func mark_creep(sim, field: Dictionary) -> void:
	for team in range(2):
		for unit in sim.nearby_team(field.pos, field.radius, team):
			var definition = sim.definitions[unit.kind]
			if definition.race == "zerg" and definition.layer == "ground" and not sim.is_structure(unit):
				unit.creep_tick = sim.tick
				unit.creep_speed = field.multiplier

static func cloud_eligible(sim, unit: Dictionary) -> bool:
	var def = sim.definitions[unit.kind]
	return unit.hp > 0 and def.layer == "ground" and not def.has_tag("heroic") and unit.kind not in ["colossus", "ultralisk"] and sim.tick >= int(unit.get("invulnerable_until_tick",0))

static func mark_cloud(sim, field: Dictionary) -> void:
	for unit in sim.nearby_team(field.pos, field.radius, 1 - int(field.team)):
		if cloud_eligible(sim, unit):
			unit.cloud_until = sim.tick + 1
			unit.cloud_range_loss = field.range_loss
			var native: String = sim.catalog[unit.kind].get("source_profile",{}).get("map_unit","")
			if field.hold_units.has(native):
				unit.cloud_held_tick = sim.tick

static func advance(sim, frame: Dictionary) -> void:
	if sim.support_fields.is_empty():
		return
	var remaining: Array = []
	var stacks: Dictionary = {}
	for field in sim.support_fields:
		match str(field.type):
			"creep", "cloud":
				if sim.tick >= int(field.until):
					continue
				if field.type == "creep":
					mark_creep(sim, field)
				else:
					mark_cloud(sim, field)
			"transfusion", "bomb":
				var target = sim.by_id.get(int(field.target_id))
				if field.type == "bomb":
					if target != null:
						field.pos = target.pos
				elif target == null or target.hp <= 0:
					continue
				field.elapsed += float(frame.dt)
				while float(field.elapsed) + 0.000001 >= float(field.period) and field.pulses > 0:
					field.elapsed -= float(field.period)
					field.pulses -= 1
					if field.type == "transfusion":
						frame.heals[target.id] = float(frame.heals.get(target.id, 0.0)) + float(field.heal)
					else:
						pulse_bomb(sim, frame.hits, field, stacks)
				if field.pulses <= 0:
					continue
		remaining.append(field)
	sim.support_fields = remaining

static func pulse_bomb(sim, hits: Dictionary, field: Dictionary, stacks: Dictionary) -> void:
	for victim in sim.nearby_team(field.pos, field.radius, 1 - int(field.team)):
		if victim.hp <= 0 or sim.catalog[victim.kind].layer != "air" or sim.is_structure(victim):
			continue
		if sim.tick < int(victim.get("invulnerable_until_tick",0)):
			continue
		var count := int(stacks.get(victim.id, 0))
		if count < int(field.max_stacks):
			stacks[victim.id] = count + 1
			sim.queue_hit(hits, victim, field.damage, false, true, 0.0, 1.0, 0, field)
			sim.damage_done[field.team] += field.damage

static func resolve_pulls(sim, moves: Dictionary) -> void:
	if sim.support_fields.is_empty():
		return
	for i in range(sim.support_fields.size() - 1, -1, -1):
		var field: Dictionary = sim.support_fields[i]
		if field.type != "pull":
			continue
		var victim = sim.by_id.get(int(field.target_id))
		if victim == null or victim.hp <= 0:
			sim.support_fields.remove_at(i)
			continue
		var dt := 1.0 / float(sim.rules.tick_rate)
		var waiting := minf(dt, float(field.delay))
		field.delay -= waiting
		dt -= waiting
		if dt > 0.0:
			var fraction := minf(1.0, dt / float(field.remaining))
			moves[victim.id] = sim.clamp_to_field(victim.pos.lerp(field.pos, fraction))
			sim.teleports[victim.id] = true
			sim.unit_model(victim).cancel_attack()
			field.remaining -= dt
			if field.remaining <= 0.000001:
				sim.support_fields.remove_at(i)
	# Airborne hosts may move and die in this step. The bomb keeps the host's
	# final position for its remaining pulses, including an abducted host.
	for field in sim.support_fields:
		if field.type == "bomb" and moves.has(field.target_id):
			field.pos = moves[field.target_id]
