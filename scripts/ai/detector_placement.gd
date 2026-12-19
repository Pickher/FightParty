extends RefCounted
## 只选择新侦测组的出生格，出兵后由双方共用的护航和侦测技能接管。
const FormationLayout = preload("res://scripts/formation_layout.gd")
const Catalog = preload("res://scripts/catalog.gd")

static func choose(roster: Array, kind: String, catalog: Dictionary, rules: Dictionary, profiles: Dictionary) -> int:
	var columns := int(rules.columns)
	var stats: Dictionary = catalog[kind]
	var detector: Dictionary = stats.skills.detector
	var radius := float(detector.get("radius", float(stats.range) + float(detector.get("range_bonus", 0))))
	var follow := float(stats.skills.get("support_escort", {}).get("follow_distance", 3.0))
	var taken := {}
	for slot in roster:
		taken[int(slot.cell)] = true
	var occupied := FormationLayout.occupied_columns(roster, columns)
	var formations := {}
	var best_cell := -1
	var best_cost := INF
	for cell in range(columns * int(rules.rows)):
		if taken.has(cell):
			continue
		var column := cell % columns
		var span := Vector2i(mini(occupied.x, column), maxi(occupied.y, column))
		# 仅向外扩列才会改变旧阵型。所有同跨度的候选共享一次计算。
		if not formations.has(span):
			formations[span] = _formation(roster, catalog, rules, profiles, span)
		var members := FormationLayout.spawn_positions({"cell": cell}, stats, rules, span)
		var cost := _cost(members, formations[span], radius, follow)
		if cost < best_cost:
			best_cost = cost
			best_cell = cell
	return best_cell

static func _formation(roster: Array, catalog: Dictionary, rules: Dictionary, profiles: Dictionary, span: Vector2i) -> Dictionary:
	var contacts := PackedVector2Array()
	var detectors := PackedVector2Array()
	var center := Vector2.ZERO
	for slot in roster:
		var positions := FormationLayout.spawn_positions(slot, catalog[slot.kind], rules, span)
		# 以本方各成员的正面射程估计交火点，不读取敌方坐标。
		for member in range(positions.size()):
			var kind: String = Catalog.member_kind(slot, member)
			var point := positions[member]
			if profiles[kind].detector:
				detectors.append(point)
			if not profiles[kind].combat:
				continue
			center += point
			contacts.append(point + Vector2.RIGHT * float(catalog[kind].range))
	if contacts.is_empty():
		center = Vector2(float(rules.layout.spawn_x), float(rules.layout.spawn_y))
	else:
		center /= contacts.size()
	return {"center": center, "contacts": contacts, "detectors": detectors}

static func _cost(members: PackedVector2Array, formation: Dictionary, radius: float, follow: float) -> float:
	var center: Vector2 = formation.center
	var post := center + Vector2.LEFT * follow
	var cost := 0.0
	for point in members:
		cost += point.distance_squared_to(post)
		# 与已有侦测分开约两倍护航距离，减少同时被范围伤害击中的风险。
		for other in formation.detectors:
			cost += maxf(0.0, 2.0 * follow - point.distance_to(other)) ** 2
	var uncovered := 0.0
	for contact in formation.contacts:
		var nearest := INF
		for point in members:
			nearest = minf(nearest, point.distance_to(contact))
		uncovered += maxf(0.0, nearest - radius) ** 2
	return cost / members.size() + uncovered / maxi(1, formation.contacts.size())
