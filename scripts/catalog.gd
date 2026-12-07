# 中文导读：配置入口。先读这个文件，再读 commander_ai.gd，最后研究 battle_sim.gd。
# RefCounted 是不需要挂在画面上的逻辑对象；引用不用后由 Godot 管理释放。
# res:// 指 project.godot 所在的项目目录；static 函数不用先创建对象即可调用。
extends RefCounted
const UnitDefinition = preload("res://scripts/units/unit_definition.gd")

const RACES := ["terran","zerg","protoss","blight"]
## 仅供测试脚本注入额外兵种（例如训练假人）；游戏运行时始终为空。
static var extra_units: Dictionary = {}

## 不同种族使用各自的建造塔；虫族爬虫防御群共用一个可升级的建筑实体。
static func tower_kind(race: String) -> String:
	return str({"terran":"terran_bunker","protoss":"protoss_photon_cannon","zerg":"zerg_tower_cluster"}.get(race,"tower"))

## 读取 data/rules.json，把 JSON 文本转换成 Dictionary（键值对字典）。
static func rules() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))

## 读取兵种配置里的 units 字典；例如返回值["rifle"]["hp"] 是特战队员生命值。
static func units() -> Dictionary:
	var result: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json"))["units"]
	result.merge(extra_units.duplicate(true), true)
	var game_rules := rules()
	for kind in result:
		result[kind] = UnitDefinition.new(str(kind),result[kind],game_rules).to_data()
	return result

## 模板与 JSON/商店视图分离。每局创建模板；运行时不要改写共享模板。
static func definitions(source: Dictionary, game_rules: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for kind in source:
		result[kind] = UnitDefinition.new(str(kind), source[kind], game_rules)
	return result

## 读取 data/races.json 的种族表：中文名、主题色、开局阵容与电脑配兵参数。
static func races() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/races.json"))["races"]

## 读入历史阵容或战报时映射已改名的单位。商店、战场和新存档始终使用当前 ID。
static func saved_unit_kind(kind: Variant) -> String:
	if not kind is String:
		return ""
	return "ghost" if kind == "agent" else kind

## 已实装（status 为 ready）的兵种才能购买和被电脑选择；stub 只是预留数据。
static func is_ready(stats: Dictionary) -> bool:
	return str(stats.get("status", "")) == "ready" and bool(stats.get("available", true)) and not bool(stats.get("structure", false))

## roster_limit 按本方兵营已购买的组数计算；缺省或 0 表示不限购。
static func roster_limit_error(stats: Dictionary, owned_groups: int) -> String:
	var limit := int(stats.get("roster_limit", 0))
	if limit > 0 and owned_groups >= limit:
		return "%s每方限购 %d 组" % [stats.name, limit]
	return ""

## 某种族的兵种 ID，顺序与 units.json 一致；include_stubs 为 true 时包含未实装兵种。
static func race_units(catalog: Dictionary, race: String, include_stubs: bool = false) -> Array:
	return catalog.keys().filter(func(kind): return bool(catalog[kind].get("available", true)) and str(catalog[kind].get("race", "")) == race and not bool(catalog[kind].get("structure", false)) and str(catalog[kind].get("status","")) != "summoned" and (include_stubs or is_ready(catalog[kind])))

## 历史示例阵容供测试与平衡对照使用；正常对局不自动购买。
## kind 为兵种内部 ID，cell 为格子编号：18 列时第 0 行是 0～17，第 1 行是 18～35，以此类推。
## 同一行越靠右越接近前线。若修改兵种价格或起始预算，也要检查此阵容是否合法。
static func starter(race: String = "terran") -> Array:
	return races()[race].starter.duplicate(true)
