extends "res://scripts/skills/skill.gd"
## 等级属于这座塔的实例。沿用原实体升级以保留伤势、炮位锁定与在途攻击。

func _init() -> void:
	view_fields = ["tower_level", "health_regen"]

func on_spawn(_sim) -> void:
	state.tower_level = 1

func advance(sim) -> void:
	var level := int(state.tower_level) + 1
	state.tower_level = level
	if level == int(config.max_level):
		state.health_regen = float(config.max_level_health_regen)
	for component in sim.skill_system.components(owner):
		component.on_tower_upgrade(sim, level)
	sim.skill_system.publish(owner)
