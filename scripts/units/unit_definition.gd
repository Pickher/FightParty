extends RefCounted
const WeaponDefinition = preload("res://scripts/units/weapon_definition.gd")
## 所有兵种共用的模板，构造后作为只读数据使用；不保存任何战场状态。
var kind: String
var max_hp: float
var max_shield: float
var max_energy: float
var initial_energy: float
var speed: float
var armor: float
var shield_armor: float
var armor_type: String
var race: String
var layer: String
var unit_type: String
var tags: Array = []
var size: Vector2
var collision_radius: float
var separate_when_stopped: bool
var burrow_cloak: bool
var has_burn_death: bool
var burn_destroys_corpse: bool
var health_regen: float
var health_regen_delay: float
var shield_regen: float
var shield_regen_delay: float
var energy_regen: float
var energy_regen_delay: float
var skills: Dictionary = {}
var weapons: Dictionary = {}
var primary_weapon: WeaponDefinition
var primary_weapon_data: Dictionary
var _data: Dictionary = {}

## 虫族的埋地能力自带隐形。其他种族可复用埋地动作，不会自动获得隐形。
static func has_burrow_cloak(data: Dictionary) -> bool:
	var abilities: Dictionary = data.get("skills", {})
	return data.get("race", "") == "zerg" and (abilities.has("burrow_movement") or abilities.get("deployment", {}).get("mode", "") == "burrow")

func _init(unit_kind: String, parameters: Dictionary, rules: Dictionary = {}) -> void:
	kind = unit_kind
	_data = parameters.duplicate(true)
	max_hp = maxf(1.0, float(parameters.get("hp", 1)))
	max_shield = maxf(0.0, float(parameters.get("shield", 0)))
	max_energy = maxf(0.0, float(parameters.get("energy", 0)))
	initial_energy = clampf(float(parameters.get("initial_energy", max_energy)), 0.0, max_energy)
	speed = maxf(0.0, float(parameters.get("speed", 0)))
	armor = maxf(0.0, float(parameters.get("armor", 0)))
	shield_armor = maxf(0.0, float(parameters.get("shield_armor", 0)))
	armor_type = str(parameters.get("armor_type", "none"))
	race = str(parameters.get("race", ""))
	layer = str(parameters.get("layer", "ground"))
	unit_type = str(parameters.get("unit_type", "structure" if parameters.get("structure", false) else "unit"))
	tags = parameters.get("tags", []).duplicate()
	for tag in [layer, armor_type, unit_type]:
		if not tags.has(tag): tags.append(tag)
	var dimensions: Array = parameters.get("size", [1.0, 1.0])
	size = Vector2(maxf(0.01, float(dimensions[0])), maxf(0.01, float(dimensions[1])))
	# 显式半径优先。新单位未填时，空中占模型长边的 80%，地面占 100%。
	var default_radius := maxf(size.x, size.y) * (0.4 if layer == "air" else 0.5)
	collision_radius = maxf(0.01, float(parameters.get("collision_radius", default_radius)))
	separate_when_stopped = bool(parameters.get("separate_when_stopped",false))
	burrow_cloak = has_burrow_cloak(parameters)
	# 火焰致死时按兵种决定遗体是否烧毁。感染者等只播放燃烧动画。
	var burn_death: String = parameters.get("burn_death", "")
	burn_destroys_corpse = burn_death == "destroy_corpse" and armor_type == "light" and has_tag("biological")
	has_burn_death = burn_destroys_corpse or burn_death == "visual_only"
	health_regen = maxf(0.0, float(parameters.get("health_regen", 0)))
	health_regen_delay = maxf(0.0, float(parameters.get("health_regen_delay", 0)))
	shield_regen = maxf(0.0, float(parameters.get("shield_regen", rules.get("shield_regen_per_second", 7.5))))
	shield_regen_delay = maxf(0.0, float(parameters.get("shield_regen_delay", rules.get("shield_regen_delay", 7))))
	energy_regen = maxf(0.0, float(parameters.get("energy_regen", 0)))
	energy_regen_delay = maxf(0.0, float(parameters.get("energy_regen_delay", 0)))
	skills = parameters.get("skills", {}).duplicate(true)
	# 正式数据的每个模式均独立构造，伤害与加成不从单位继承。
	if parameters.has("attack_modes"):
		for mode in parameters.attack_modes:
			var definition = WeaponDefinition.new(mode,str(mode.id))
			weapons[definition.id] = definition
		var primary_id: String = str(parameters.get("primary_mode",parameters.attack_modes[0].id))
		primary_weapon = weapons[primary_id]
		primary_weapon_data = primary_weapon.to_data()
		if skills.has("weapon_switch"):
			skills.weapon_switch.weapons = []
			for mode_id in skills.weapon_switch.mode_ids:
				skills.weapon_switch.weapons.append(weapons[mode_id].to_data())
		for key in ["deployment","defender_zone"]:
			if skills.has(key) and skills[key].has("mode_id"):
				skills[key].weapon = weapons[skills[key].mode_id].to_data()
		if skills.has("independent_weapons"):
			for group in skills.independent_weapons.weapons:
				group.weapon = weapons[group.mode_id].to_data()
	else:
		# 仅兼容旧测试注入/旧配置；当前JSON已全部使用attack_modes。
		# 顶层旧武器字段继续可读；新配置可把主武器写进 weapon。
		var primary_data := parameters.duplicate(true)
		primary_data.merge(parameters.get("weapon", {}), true)
		primary_weapon = WeaponDefinition.new(primary_data)
		primary_weapon_data = primary_weapon.to_data()
		weapons["primary"] = primary_weapon
		if skills.has("weapon_switch"):
			var modes: Array = skills.weapon_switch.weapons
			for i in range(modes.size()):
				var mode: Dictionary = primary_weapon.to_data()
				mode["bonus"] = {}
				mode["bonus_tags"] = {}
				mode.merge(modes[i], true)
				mode.id = str(modes[i].get("id", "mode_%d" % i))
				# 不继承主武器的结构体开火开关覆盖模式自身的 attacks_base。
				if not modes[i].has("attacks_structures"):
					mode.attacks_structures = bool(mode.get("attacks_base", true))
				var definition = WeaponDefinition.new(mode, "mode_%d" % i)
				weapons[definition.id] = definition
				modes[i] = definition.to_data()
		for skill_id in ["deployment","defender_zone"]:
			if not skills.has(skill_id) or not skills[skill_id].has("weapon"):continue
			var configured: Dictionary = skills[skill_id].weapon
			var deployed: Dictionary = primary_weapon.to_data()
			deployed.merge(configured, true)
			deployed.id = "deployed" if skill_id=="deployment" else "defense"
			if not configured.has("attacks_structures"):
				deployed.attacks_structures=bool(deployed.get("attacks_base",true))
			var definition = WeaponDefinition.new(deployed,str(deployed.id))
			weapons[definition.id] = definition
			skills[skill_id].weapon = definition.to_data()

		if skills.has("independent_weapons"):
			for group in skills.independent_weapons.weapons:
				var data: Dictionary = primary_weapon.to_data()
				data.bonus={}
				data.bonus_tags={}
				data.merge(group.weapon,true)
				data.id=str(group.id)
				if not group.weapon.has("attacks_structures"):
					data.attacks_structures=bool(data.get("attacks_base",true))
				var definition = WeaponDefinition.new(data,str(group.id))
				weapons[definition.id]=definition
				group.weapon=definition.to_data()

func has_tag(tag: String) -> bool:
	return tags.has(tag)

## 判断这一兵种能否对该层造成伤害，不受两单位当前距离或武器冷却影响。
func can_damage_layer(target_layer: String) -> bool:
	for weapon in weapons.values():
		if weapon.damage > 0.0 and weapon.target_layers.has(target_layer):
			return true
	for key in ["delayed_area", "fungal_growth"]:
		var area: Dictionary = skills.get(key, {})
		if float(area.get("damage", 0)) > 0.0 and area.get("target_layers", primary_weapon.target_layers).has(target_layer):
			return true
	return float(skills.get("aura", {}).get("enemy_dot_per_second", 0)) > 0.0

## 与商店、AI、已有技能兼容的规范化配置视图；不是运行中的单位状态。
func to_data() -> Dictionary:
	var result := _data.duplicate(true)
	result.merge(primary_weapon.to_data(), true)
	result.merge({"hp":max_hp, "shield":max_shield, "energy":max_energy,
		"initial_energy":initial_energy, "speed":speed, "armor":armor,
		"shield_armor":shield_armor, "armor_type":armor_type, "race":race,
		"layer":layer, "unit_type":unit_type, "structure":unit_type == "structure",
		"tags":tags.duplicate(), "size":[size.x, size.y],
		"collision_radius":collision_radius, "separate_when_stopped":separate_when_stopped,
		"health_regen":health_regen, "health_regen_delay":health_regen_delay,
		"shield_regen":shield_regen, "shield_regen_delay":shield_regen_delay,
		"energy_regen":energy_regen, "energy_regen_delay":energy_regen_delay,
		"skills":skills.duplicate(true)}, true)
	return result
