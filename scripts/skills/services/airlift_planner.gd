extends RefCounted
## 同队运输机在一次决策中共享这份情报，装载与派遣由各机单独执行。

static func fighting(sim, unit: Dictionary) -> bool:
	# 沿用行军编队的交战判定，受击后尚未还手也算接敌。
	var contact := maxi(int(unit.get("last_engaged_tick", -1000000)), int(unit.get("last_hit_tick", -1000000)))
	return sim.tick - contact <= float(sim.rules.tick_rate)

static func advanced(sim, team: int, point: Vector2, config: Dictionary) -> bool:
	return point.is_finite() and sim.mirror_x(team, point.x) >= float(sim.rules.world_width) * float(config.front_ratio)

static func _combatant(sim, unit: Dictionary, stats: Dictionary) -> bool:
	# 可独立开火的护航炮组仍是可接运的作战单位。
	if stats.skills.has("airlift") or (stats.skills.has("support_escort") and not stats.skills.support_escort.get("follow_when_idle", false)):
		return false
	var definition = sim.definitions[unit.kind]
	return definition.can_damage_layer("ground") or definition.can_damage_layer("air") or sim.skill_system.contributes_damage(unit)

static func scan(sim, team: int, config: Dictionary) -> Dictionary:
	var fighters: Array[Dictionary] = []
	var medics: Array[Dictionary] = []
	var enemies: Array[Dictionary] = []
	var defenses: Array[Vector2] = [sim.base_pos(1 - team)]
	var outpost := Vector2.INF
	var front := Vector2.INF
	var progress := -INF
	for unit in sim.units:
		if unit.hp <= 0:
			continue
		var stats: Dictionary = sim.catalog[unit.kind]
		if unit.team != team:
			if not sim.is_visible_to(team, unit):
				continue
			if unit.kind == "treasury":
				outpost = unit.pos
			if not sim.is_structure(unit):
				enemies.append(unit)
			elif float(stats.damage) > 0 or stats.skills.has("independent_weapons"):
				defenses.append(unit.pos)
			continue
		if sim.is_structure(unit) or unit.get("summoned", false) or stats.get("status") == "summoned" or stats.unit_type == "summon":
			continue
		if config.medic_kinds.has(unit.kind):
			medics.append(unit)
			continue
		if not _combatant(sim, unit, stats):
			continue
		fighters.append(unit)
		# 多处交战时支援推进最深的真实接触点，避免取平均后降在两路之间。
		var x: float = sim.mirror_x(team, unit.pos.x)
		if x > progress and fighting(sim, unit):
			progress = x
			front = unit.pos
	return {"front":front, "outpost":outpost, "fighters":fighters, "medics":medics, "enemies":enemies, "defenses":defenses}

static func far_from_enemy(sim, unit: Dictionary, intel: Dictionary, config: Dictionary) -> bool:
	if fighting(sim, unit):
		return false
	var distance := float(sim.rules.world_width) * float(config.distance_ratio)
	var limit := distance * distance
	for position in intel.defenses:
		if unit.pos.distance_squared_to(position) <= limit:
			return false
	for enemy in intel.enemies:
		if enemy.hp > 0 and unit.pos.distance_squared_to(enemy.pos) <= limit:
			return false
	return true

## 每名候选只用一次。优先填满舱位，同等占用时优先选靠前的候选。
static func pack(candidates: Array, capacity: int, config: Dictionary) -> Array:
	var limit := mini(capacity, int(config.capacity))
	if limit <= 0:
		return []
	var plans := []
	plans.resize(limit + 1)
	plans[0] = []
	# 从后向前枚举，覆盖同等占用的旧方案，使较近的乘员优先登机。
	for i in range(candidates.size() - 1, -1, -1):
		var unit: Dictionary = candidates[i]
		var size := int(config.cargo_sizes.get(unit.kind, 0))
		if size <= 0 or size > limit:
			continue
		for used in range(limit, size - 1, -1):
			if plans[used - size] != null:
				plans[used] = [unit] + plans[used - size]
	for used in range(limit, 0, -1):
		if plans[used] != null:
			return plans[used]
	return []
