# 中文导读：配置入口。先读这个文件，再读 commander_ai.gd，最后研究 battle_sim.gd。
# RefCounted 是不需要挂在画面上的逻辑对象；引用不用后由 Godot 管理释放。
# res:// 指 project.godot 所在的项目目录；static 函数不用先创建对象即可调用。
extends RefCounted
const UnitDefinition = preload("res://scripts/units/unit_definition.gd")

const RACES := ["terran","zerg","protoss","blight"]
## 仅供测试脚本注入额外兵种（例如训练假人）；游戏运行时始终为空。
static var extra_units: Dictionary = {}

## 阵营与规则包只读一次。使用时复制，建局设置和格阵编辑不回写模板。
static var front_rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/front_rules.json"))
static var _faction_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/front_factions.json"))
# 预览只供战前菜单展示，不进入双方的选人、随机抽取或电脑配兵。
static var front_factions: Dictionary = _faction_data.races
static var faction_previews: Dictionary = _faction_data.previews

## 不同种族使用各自的建造塔；虫族爬虫防御群共用一个可升级的建筑实体。
static func tower_kind(race: String) -> String:
	return str({"terran":"terran_bunker","protoss":"protoss_photon_cannon","zerg":"zerg_tower_cluster"}.get(race,"tower"))

## 读取 data/rules.json，把 JSON 文本转换成 Dictionary（键值对字典）。
static func rules(frontier: bool = false) -> Dictionary:
	var result: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	if frontier:
		result.erase("map_reference")
		result.merge(front_rules.duplicate(true), true)
	return result

## 读取兵种配置里的 units 字典；例如返回值["rifle"]["hp"] 是陆战队员生命值。
static func units(frontier: bool = false) -> Dictionary:
	var result: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json"))["units"]
	if frontier:
		var front: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/front_units.json"))
		result.merge(front.units)
		for kind in front.get("unit_files", {}):
			result[kind] = JSON.parse_string(FileAccess.get_file_as_string(front.unit_files[kind]))
	result.merge(extra_units.duplicate(true), true)
	var game_rules := rules(frontier)
	for kind in result:
		# 潮汐枢纽仍会读取历史兵种和建筑，旧价格不进入本局模板或电脑预算。
		if frontier:
			result[kind].erase("gas_cost")
		result[kind] = UnitDefinition.new(str(kind),result[kind],game_rules).to_data()
	return result

## 模板与 JSON/商店视图分离。每局创建模板；运行时不要改写共享模板。
static func definitions(source: Dictionary, game_rules: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for kind in source:
		result[kind] = UnitDefinition.new(str(kind), source[kind], game_rules)
	return result

## 读取 data/races.json 的种族表：中文名、主题色、开局阵容与电脑配兵参数。
static func races(frontier: bool = false) -> Dictionary:
	if frontier:return front_factions.duplicate(true)
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/races.json"))["races"]

## 读入历史阵容或战报时映射已改名的单位。商店、战场和新存档始终使用当前 ID。
static func saved_unit_kind(kind: Variant) -> String:
	if not kind is String:
		return ""
	return "ghost" if kind == "agent" else kind

## 已实装的单位包含只能通过进化获得的兵种。
static func is_ready(stats: Dictionary) -> bool:
	return str(stats.get("status", "")) == "ready" and bool(stats.get("available", true)) and not bool(stats.get("structure", false))

## roster_limit 按本方兵营已购买的组数计算；缺省或 0 表示不限购。
static func roster_limit_error(stats: Dictionary, owned_groups: int) -> String:
	var limit := int(stats.get("roster_limit", 0))
	if limit > 0 and owned_groups >= limit:
		return "%s每方限购 %d 组" % [stats.name, limit]
	return ""

## 营位保留原购买组，进化过的组另存每只实际出战的兵种。
static func member_kind(slot: Dictionary, member: int) -> String:
	return slot.member_kinds[member] if slot.has("member_kinds") else slot.kind

static func evolved_count(slot: Dictionary) -> int:
	if not slot.has("member_kinds"):return 0
	return slot.member_kinds.size() - slot.member_kinds.count(slot.kind)

static func group_minerals(catalog: Dictionary, slot: Dictionary) -> int:
	var stats: Dictionary = catalog[saved_unit_kind(slot.kind)]
	return int(stats.cost) + evolved_count(slot) * int(stats.get("evolution_cost", 0))

static func evolution_sources(catalog: Dictionary) -> Dictionary:
	var sources := {}
	for kind in catalog:
		var target := str(catalog[kind].get("evolution", ""))
		if not target.is_empty():
			sources[target] = kind
	return sources

static func recruitable_units(catalog: Dictionary, race: String, include_stubs: bool = false) -> Array:
	var sources := evolution_sources(catalog)
	return race_units(catalog, race, include_stubs).filter(func(kind): return not sources.has(kind))

## 全部兵种 ID，含进化形态。招募入口使用 recruitable_units。
static func race_units(catalog: Dictionary, race: String, include_stubs: bool = false) -> Array:
	return catalog.keys().filter(func(kind): return bool(catalog[kind].get("available", true)) and str(catalog[kind].get("race", "")) == race and not bool(catalog[kind].get("structure", false)) and str(catalog[kind].get("status","")) not in ["summoned", "force"] and (include_stubs or is_ready(catalog[kind])))

## 历史示例阵容供测试与平衡对照使用；正常对局不自动购买。
## kind 为兵种内部 ID，cell 为格子编号：18 列时第 0 行是 0～17，第 1 行是 18～35，以此类推。
## 同一行越靠右越接近前线。若修改兵种价格或起始预算，也要检查此阵容是否合法。
static func starter(race: String = "terran") -> Array:
	return races()[race].starter.duplicate(true)
