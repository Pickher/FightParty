extends RefCounted
## 历史 UI 用例需要分页、按成员进化、预设迁移与可升级塔。
## 仅在相应测试进程中注入旧阵营包，新游戏不开放这些兵种。
const Catalog = preload("res://scripts/catalog.gd")

static func install() -> void:
	Catalog.front_factions = Catalog.races()
	for entry in Catalog.front_factions.values():
		entry.strength = "回归测试"
		entry.weakness = "回归测试"
	Catalog.front_rules.races = ["terran","zerg"]
	Catalog.front_rules.race_setup.recommended = ["terran","random"]
	Catalog.front_rules.force_setup.recommended = ["breakwater","breakwater"]
