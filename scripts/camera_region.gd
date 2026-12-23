## 战场画面共用的空间索引。模拟器的桶是步初状态，包含刚死亡的单位，
## 也不含步末召唤物。这里只索引结算后的引用，不写回模拟器。
extends RefCounted

const BattleView = preload("res://scripts/battle_view.gd")
const MARGIN := 2.5
const CELL := 8.0
var units: Array = []
var models: Array = []
var rifles: Array = []
var area_sources: Array = []
var bounds := Rect2()
var _sim
var _tick := -1
var _count := -1
var _cells := {}
var _large_or_moving: Array[int] = []
var _margin_by_kind := {}

func _rebuild(sim) -> void:
	if _sim != sim:
		_margin_by_kind.clear()
	_sim = sim
	_tick = sim.tick
	_count = sim.units.size()
	_cells.clear()
	_large_or_moving.clear()
	area_sources.clear()
	for i in _count:
		var unit: Dictionary = sim.units[i]
		var kind: String = unit.kind
		if kind != "rifle" and (kind == "ghost" or unit.has("defender_direction") or unit.has("aura_until_tick")
				or unit.has("yamato_target") or unit.has("neural_target_id")):
			area_sources.append(unit)
		if not _margin_by_kind.has(kind):
			var size: Array = sim.catalog[kind].get("size", [1.0, 1.0])
			_margin_by_kind[kind] = maxf(MARGIN, maxf(size[0], size[1]))
			# 抓钩结算会重置 prev，事件也没有起跳者 ID。保留够得着镜头的起点和落点，
			# 供步前匹配、抓钩插值和血条共用，实体仍按实际显示位置裁剪。
			if kind == "herc":
				_margin_by_kind[kind] += float(sim.catalog.herc.skills.grapple.range)
		var key := Vector2i((Vector2(unit.pos) / CELL).floor())
		# 跨格插值、远处的投影及大型单位另测，避免重复入桶或放大所有桶的搜索范围。
		if _margin_by_kind[kind] > MARGIN or unit.has("shade_position") or key != Vector2i((Vector2(unit.prev) / CELL).floor()):
			_large_or_moving.append(i)
			continue
		if not _cells.has(key):
			_cells[key] = []
		_cells[key].append(i)

## 同一模拟步内，缩放、拖动或小地图跳转只需重新查询镜头覆盖的桶。
func refresh(sim, view: Rect2) -> bool:
	var next := view.grow(MARGIN)
	if _sim != sim or _tick != sim.tick or _count != sim.units.size():
		_rebuild(sim)
	elif bounds == next:
		return false
	bounds = next
	var candidates: Array[int] = _large_or_moving.duplicate()
	var low := Vector2i((bounds.position / CELL).floor())
	var high := Vector2i((bounds.end / CELL).floor())
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			var cell = _cells.get(Vector2i(x,y))
			if cell != null:
				candidates.append_array(cell)
	# 保留原有绘制、模型名额分配和同坐标攻击事件的先后顺序。
	candidates.sort()
	units.clear()
	models.clear()
	rifles.clear()
	# 预热带只准备单位引用，步枪精灵可能覆盖画面时才恢复姿态和受击索引。
	var rifle_bounds := view.grow(BattleView.rifle_reach(sim.catalog.rifle.size))
	for index in candidates:
		var unit: Dictionary = sim.units[index]
		var margin: float = _margin_by_kind[unit.kind]
		var area := bounds if margin == MARGIN else view.grow(margin)
		if not area.has_point(unit.pos) and not BattleView.line_in_view(area, unit.prev, unit.pos):
			if not unit.has("shade_position") or not BattleView.line_in_view(area, unit.get("shade_previous", unit.shade_position), unit.shade_position):
				continue
		units.append(unit)
		if unit.kind == "rifle":
			if rifle_bounds.has_point(unit.pos) or BattleView.line_in_view(rifle_bounds, unit.prev, unit.pos):
				rifles.append(unit)
		else:
			models.append(unit)
	return true

## 只过滤表现事件，结算、战报和跟随镜头仍消费完整事件。
static func includes_effect(area: Rect2, event: Dictionary) -> bool:
	if event.type == "cone_attack":
		return area.grow(float(event.length)).has_point(event.from)
	var radius := maxf(float(event.get("radius", 0.0)), float(event.get("splash", 0.0)))
	radius = maxf(radius, float(event.get("half_width", 0.0)))
	if radius > 0.0:
		area = area.grow(radius)
	if event.has("from") and event.has("to"):
		return BattleView.line_in_view(area, event.from, event.to)
	return not event.has("pos") or area.has_point(event.pos)
