extends RefCounted
## 每局独立的步初前排缓存；只保留单位引用，不持有 sim，避免引用环。
## 建桶仅打开决策窗口，首次支援查询才扫描。窗口内位置/生命/形态不变。
var _step_tick := -1
var _sim_id := 0
var _prepared := false
var _healing: Array = [{}, {}]
var _shield_first: Array = [{}, {}]
var _shield_second: Array = [{}, {}]

func invalidate() -> void:
	_step_tick = -1
	_sim_id = 0
	_prepared = false
	_healing = [{}, {}]
	_shield_first = [{}, {}]
	_shield_second = [{}, {}]

## 无支援单位的帧不会读取单位列表，也不会建立无人使用的排名。
func begin_step(sim) -> void:
	invalidate()
	_step_tick = int(sim.tick)
	_sim_id = int(sim.get_instance_id())

## 保留显式立即准备入口，供独立查询工具和测试按当前状态重建。
func prepare(sim) -> void:
	begin_step(sim)
	ensure_prepared(sim)

func ensure_prepared(sim) -> void:
	if _prepared or not is_current_step(sim):return
	for ally in sim.units:
		var team := int(ally.team)
		if sim.is_structure(ally):continue
		var stats: Dictionary = sim.catalog[ally.kind]
		if stats.get("layer", "ground") != "ground":continue
		var forward := 1.0 if team == 0 else -1.0
		var score: float = float(ally.pos.x) * forward
		# 医疗兵原本不筛 hp，也不要求前排具备攻击能力；保持原筛选条件。
		if not stats.get("skills", {}).has("healing"):
			if _healing[team].is_empty() or score > float(_healing[team].pos.x) * forward:
				_healing[team] = ally
		if ally.hp <= 0 or float(stats.get("damage", 0)) <= 0.0:continue
		# 取前两名即可在 O(1) 内排除查询哨兵自身；严格 > 保留 units 中的同位顺序。
		if _shield_first[team].is_empty() or score > float(_shield_first[team].pos.x) * forward:
			_shield_second[team] = _shield_first[team]
			_shield_first[team] = ally
		elif _shield_second[team].is_empty() or score > float(_shield_second[team].pos.x) * forward:
			_shield_second[team] = ally
	_prepared = true

func is_current_step(sim) -> bool:
	return _step_tick == int(sim.tick) and _sim_id == int(sim.get_instance_id())

func is_prepared_for(sim) -> bool:
	return _prepared and is_current_step(sim)

func front_for_healer(team: int) -> Dictionary:
	return _healing[team]

func front_for_shield(unit: Dictionary) -> Dictionary:
	var team := int(unit.team)
	var first: Dictionary = _shield_first[team]
	return _shield_second[team] if not first.is_empty() and int(first.id) == int(unit.id) else first

## 未建桶/窗口已失效的独立调用仍扫描当前状态；窗口内最多共同建一次缓存。
static func healer_front(sim, team: int) -> Dictionary:
	var cache = sim.get("support_fronts")
	if cache != null and cache.is_current_step(sim):
		cache.ensure_prepared(sim)
		return cache.front_for_healer(team)
	var forward := 1.0 if team == 0 else -1.0
	var front: Dictionary = {}
	for ally in sim.units:
		if ally.team != team or sim.is_structure(ally) or sim.catalog[ally.kind].get("skills", {}).has("healing") or sim.catalog[ally.kind].get("layer", "ground") != "ground":continue
		if front.is_empty() or float(ally.pos.x) * forward > float(front.pos.x) * forward:front = ally
	return front

static func shield_front(sim, unit: Dictionary) -> Dictionary:
	var cache = sim.get("support_fronts")
	if cache != null and cache.is_current_step(sim):
		cache.ensure_prepared(sim)
		return cache.front_for_shield(unit)
	var forward := 1.0 if int(unit.team) == 0 else -1.0
	var front: Dictionary = {}
	for ally in sim.units:
		if int(ally.team) != int(unit.team) or int(ally.id) == int(unit.id) or ally.hp <= 0 or sim.is_structure(ally):continue
		var stats: Dictionary = sim.catalog[ally.kind]
		if str(stats.get("layer", "ground")) != "ground" or float(stats.get("damage", 0)) <= 0.0:continue
		if front.is_empty() or float(ally.pos.x) * forward > float(front.pos.x) * forward:front = ally
	return front
