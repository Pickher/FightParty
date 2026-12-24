extends RefCounted
## 进化沿用原购买组的 cell/member 编号。先在副本上分配新体型的落点，不改动战场单位。
const Catalog = preload("res://scripts/catalog.gd")
const Layout = preload("res://scripts/formation_layout.gd")

static func valid_group(stats: Dictionary, slot: Dictionary) -> bool:
	if not slot.has("member_kinds"):return true
	if not slot.member_kinds is Array or slot.member_kinds.size() != int(stats.get("spawn_count", 1)):
		return false
	for kind in slot.member_kinds:
		if kind != slot.kind and (not stats.has("evolution") or kind != stats.evolution):
			return false
	return true

static func plan(sim, team: int, selected: Array, undo: bool = false) -> Dictionary:
	if selected.is_empty():return {"error":"请先选择部队"}
	var proposed: Array = sim.formations[team].duplicate()
	var indices := {}
	for i in range(proposed.size()):
		indices[int(proposed[i].cell)] = i
	var updates := {}
	var requests := {}
	var source := ""
	var target := ""
	var price := {"minerals":0,"gas":0,"cores":0}
	for item in selected:
		if not item is Dictionary or not Layout._integer(item.get("cell")) or not Layout._integer(item.get("member")):
			return {"error":"进化成员编号无效"}
		var cell := int(item.cell)
		var member := int(item.member)
		var key := Layout.key(cell, member)
		if not indices.has(cell):return {"error":"该格没有单位"}
		if requests.has(key):return {"error":"不能重复选择同一只部队"}
		var slot: Dictionary = proposed[indices[cell]]
		var count := int(sim.catalog[slot.kind].get("spawn_count", 1))
		if member < 0 or member >= count:return {"error":"进化成员编号无效"}
		var current := Catalog.member_kind(slot, member)
		if item.get("kind", current) != current:
			return {"error":"所选成员已变化，请重新选择"}
		var paid := int(slot.get("pending_evolutions", {}).get(member, -1))
		if undo and (paid < 0 or current == slot.kind):
			return {"error":"只能取消本轮尚未出场的进化"}
		if not undo and current != slot.kind:
			return {"error":"所选成员已经进化"}
		if source.is_empty():
			source = slot.kind
			if sim.evolution_cost(source).is_empty():return {"error":"该部队没有可用的进化"}
			target = sim.catalog[source].evolution
			var error: String = sim.kind_error(team, target, true)
			if not undo and not error.is_empty():return {"error":error}
		elif source != slot.kind:
			return {"error":"请一次选择同一种部队进化"}
		if not updates.has(cell):
			slot = slot.duplicate(true)
			if not slot.has("member_kinds"):
				slot.member_kinds = []
				slot.member_kinds.resize(count)
				slot.member_kinds.fill(source)
			updates[cell] = slot
			proposed[indices[cell]] = slot
		if not slot.has("pending_evolutions"):slot.pending_evolutions = {}
		if undo:
			slot.member_kinds[member] = source
			slot.pending_evolutions.erase(member)
			price.minerals += paid
		else:
			var fee: int = 0 if sim.free_minerals(team) else sim.evolution_cost(source).minerals
			slot.member_kinds[member] = target
			slot.pending_evolutions[member] = fee
			price.minerals += fee
		requests[key] = {"cell":cell, "member":member}

	if not undo:
		var error: String = sim.resource_error(price, sim.wallet(team))
		if not error.is_empty():return {"error":error}
		var limit := int(sim.catalog[target].get("roster_limit", 0))
		if limit > 0:
			var total := 0
			for slot in proposed:
				total += slot.get("member_kinds", []).count(target)
			if total > limit:return {"error":Catalog.roster_limit_error(sim.catalog[target], total)}

	# 保留未选成员。新体型原位放不下时复用预设补位算法，在附近按固定顺序找空位。
	var members: Array = sim._formation_members(proposed)
	var changed := []
	for unit in members:
		if not updates.has(unit.cell):continue
		var slot: Dictionary = updates[unit.cell]
		if not slot.has("member_positions"):slot.member_positions = []
		if slot.member_positions.size() <= unit.member:
			slot.member_positions.append([unit.position.x, unit.position.y])
		if requests.has(Layout.key(unit.cell, unit.member)):changed.append(unit)
	var placement := Layout.added_preset_members(members, [], changed, sim.deployment_bounds())
	if not placement.error.is_empty():return {"error":"恢复原形态需要空位，请先调整队形" if undo else "进化后空间不足，请先调整队形"}
	for point in placement.placements:
		updates[point.cell].member_positions[point.member] = point.position
	return {"error":"", "updates":updates, "members":requests.values(), "price":price}
