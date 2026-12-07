extends "res://scripts/skills/skill.gd"
## 由实际扣血／扣盾触发。扫描留在受击点，已放出的扫描独立于地堡存亡。

var trigger_range: float

func on_spawn(sim) -> void:
	trigger_range = float(sim.catalog[owner.kind].range)
	for group in sim.catalog[owner.kind].skills.get("independent_weapons", {}).get("weapons", []):
		trigger_range = maxf(trigger_range, float(group.weapon.range))
	sim.radar_emitters[owner.team][owner.id] = self

func on_removed(sim) -> void:
	sim.radar_emitters[owner.team].erase(owner.id)

static func on_damage(sim, team: int, target_id: int, position: Vector2) -> void:
	for emitter in sim.radar_emitters[team].values():
		if emitter.owner.hp <= 0 or sim.is_interfered(emitter.owner):
			continue
		if position.distance_squared_to(emitter.owner.pos) > emitter.trigger_range * emitter.trigger_range:
			continue
		for area in sim.radar_scans:
			if area.team != team or sim.tick >= area.until_tick:
				continue
			if area.pos.is_equal_approx(position) or (area.target_id == target_id and _contains(area, position)):
				return
		var config: Dictionary = emitter.config
		var area := {"team":team, "target_id":target_id, "pos":position, "radius":float(config.radius),
			"start_tick":sim.tick, "until_tick":sim.tick + ceili(float(config.duration) * sim.rules.tick_rate),
			"linger_ticks":ceili(float(config.linger) * sim.rules.tick_rate)}
		sim.radar_scans.append(area)
		sim.events.append({"type":"radar_scan", "team":team, "target_id":target_id, "pos":position, "radius":area.radius})
		return

static func _contains(area: Dictionary, position: Vector2) -> bool:
	return area.pos.distance_squared_to(position) <= float(area.radius) ** 2

static func covers(sim, team: int, position: Vector2) -> bool:
	for area in sim.radar_scans:
		if area.team == team and sim.tick < area.until_tick and _contains(area, position):
			return true
	return false

static func advance(sim) -> void:
	if sim.radar_scans.is_empty():
		return
	var by_team: Array[Array] = [[], []]
	var longest_linger := [0, 0]
	for i in range(sim.radar_scans.size() - 1, -1, -1):
		var area: Dictionary = sim.radar_scans[i]
		if sim.tick >= area.until_tick:
			sim.radar_scans.remove_at(i)
			continue
		by_team[area.team].append(area)
		longest_linger[area.team] = maxi(longest_linger[area.team], area.linger_ticks)
	# 步末坐标已更新。只给隐形敌人登记余效，尚在其他侦测范围内的敌人也会登记。
	for unit in sim.units:
		var scanning_team := 1 - int(unit.team)
		if by_team[scanning_team].is_empty() or not sim.is_cloaked(unit):
			continue
		var longest_until := int(sim.tick) + 1 + int(longest_linger[scanning_team])
		for area in by_team[scanning_team]:
			if not _contains(area, unit.pos):
				continue
			var until := int(sim.tick) + 1 + int(area.linger_ticks)
			unit.scan_revealed_until_tick = maxi(int(unit.get("scan_revealed_until_tick", 0)), until)
			if unit.scan_revealed_until_tick >= longest_until:
				break
