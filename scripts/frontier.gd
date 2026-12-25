extends RefCounted
## 独立于可购买兵营的开局选择及势力出兵。只把已解析的 ID 写入对局。
static func forces(catalog: Dictionary) -> Dictionary:
	var result: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/front_forces.json"))
	for force in result.values():
		var summary := PackedStringArray()
		for squad in force.squads:
			summary.append("%s ×%d" % [catalog[squad.kind].name, squad.offsets.size()])
		force.description = "  ".join(summary)
	return result

## 先锁定所有明确选择，再填随机位。存档冲突时保留先选者，其他位置重新抽取。
static func resolve(choices: Array, ids: Array, exclusive: bool, rng: RandomNumberGenerator) -> Array:
	var remaining := ids.duplicate()
	var selected := []
	for choice in choices:
		if choice in remaining:
			selected.append(choice)
			if exclusive:remaining.erase(choice)
		else:
			selected.append("random")
	for team in selected.size():
		if selected[team] != "random":continue
		var index := rng.randi_range(0, remaining.size() - 1)
		selected[team] = remaining[index]
		if exclusive:remaining.remove_at(index)
	return selected

## 出生坐标、单位类型、人数只由势力和阵营所在的地图一侧决定。
## 和付费军队共用战场实体及伤害规则，无兵营格位、费用、退款或进化。
static func deploy(sim, team: int) -> int:
	var force_id: String = sim.forces[team]
	var origin: Vector2 = sim.layout_pos(0, "force")
	var count := 0
	for squad in sim.force_info[force_id].squads:
		# 每次出兵创建独立小组，只共享成员编号，不保留已阵亡成员的实体。
		var grouped: bool = sim.catalog[squad.kind].skills.has("squad_march")
		var members: Array[int] = []
		for offset in squad.offsets:
			var pos := origin + Vector2(offset[0], offset[1])
			var unit: Dictionary = sim.spawn_unit(team, squad.kind, sim.mirror_point(team, pos))
			unit.force_id = force_id
			if grouped:
				if members.size() == int(sim.catalog[squad.kind].spawn_count):
					members = []
				members.append(unit.id)
				unit.squad_ids = members
			count += 1
	return count
