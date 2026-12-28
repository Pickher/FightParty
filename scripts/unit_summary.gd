extends RefCounted
const AttackTypes = preload("res://scripts/attacks/attack_registry.gd")
const UnitDefinition = preload("res://scripts/units/unit_definition.gd")
## 选中卡片下的紧凑资料；只展示现有配置，不在简介中解释技能效果。
const ARMOR_NAMES := {"light":"轻甲","heavy":"重甲","none":"无分类","special":"特殊甲"}
const SKILL_NAMES := {
	"combat_mobility":"交战机动", "mobility_burst":"狂暴机动", "shield_armor_buff":"刚毅护盾",
	"deployment":"架设", "defender_zone":"防卫模式", "healing":"治疗", "medivac_healing":"双束医疗",
	"stimulant":"兴奋剂", "on_hit_slow":"命中减速", "multi_attack":"多重攻击",
	"line_attack":"直线攻击", "weapon_switch":"武器切换", "yamato":"大和炮",
	"regen":"再生", "suicide":"自爆", "delayed_area":"范围攻击",
	"charge":"冲锋", "blink":"闪烁", "dive":"钻地突进", "aura":"光环", "shield_restore":"回盾",
	"barrier":"屏障", "dot":"毒素", "ramp_damage":"蓄能",
	"chain_attack":"弹射", "summon":"召唤", "on_death":"死亡触发",
	"corpse_raise":"尸体复生", "mobile_attack":"移动攻击", "weapon_buff":"棱镜校准",
	"independent_weapons":"驻军火力", "strafe_attack":"掠袭射击", "psionic_transfer":"灵能传送"
}
const EFFECT_NAMES := {"flame":"火焰喷射","spike":"地刺","beam":"双束扫射","bile":"腐蚀胆汁","fungal":"真菌增生","storm":"灵能风暴","nova":"净化新星"}
const MODE_NAMES := {"high_impact":"高射","javelin":"导弹","hammer":"重炮","armor_piercing":"穿甲","precision":"狙击","ats_laser":"对地","ata_laser":"对空","siege_cannon":"架设","mobile_cannon":"机动","defender_cannon":"防卫","garrison_marauder":"驻军劫掠者"}
const TAG_NAMES := {"impact":"冲击性","biological":"生物","mechanical":"机械","massive":"巨型","psionic":"灵能","structure":"建筑","light":"轻甲","heavy":"重甲"}

static func number(value) -> String:
	return ("%.2f" % float(value)).trim_suffix("0").trim_suffix("0").trim_suffix(".")

static func signed_bonus(label: String, value: float) -> String:
	return label + ("+" if value > 0 else "") + number(value)

static func weapons(stats: Dictionary) -> Array:
	var skills: Dictionary = stats.get("skills",{})
	var result: Array = []
	if stats.has("attack_modes"):
		for mode in stats.attack_modes:
			result.append({"label":"" if stats.attack_modes.size()==1 else MODE_NAMES.get(str(mode.id),mode.label),"data":mode})
		return result
	if skills.has("weapon_switch"):
		for mode in skills.weapon_switch.weapons:
			result.append({"label":MODE_NAMES.get(str(mode.id),mode.get("label","")),"data":mode})
	else:result.append({"label":"移动" if skills.has("deployment") and skills.deployment.has("weapon") else "","data":stats})
	for skill_id in ["deployment","defender_zone"]:
		if skills.has(skill_id) and skills[skill_id].has("weapon"):
			result.append({"label":"架设" if skill_id=="deployment" else "防卫","data":skills[skill_id].weapon})
	return result

static func skill_names(stats: Dictionary, modes: Array) -> Array:
	var names: Array = []
	var hidden_weapons: Dictionary = {}
	for key in stats.get("skills",{}):
		var config: Dictionary = stats.skills[key]
		if key == "ammo_reserve":
			hidden_weapons[config.mode_id] = true
		if bool(config.get("hidden_in_summary",false)):
			if config.has("mode_id"):
				hidden_weapons[config.mode_id] = true
			continue
		var name: String = str(config.get("display_name",SKILL_NAMES.get(key,"特殊技能")))
		if key=="deployment" and config.get("mode","")=="burrow":
			name="埋地隐形" if UnitDefinition.has_burrow_cloak(stats) else "埋地"
			if config.get("cloak_when_ready",false):name="伏击隐形"
		elif key in ["line_attack","delayed_area"]:name=str(EFFECT_NAMES.get(str(config.get("effect","")),name))
		elif key=="aura" and float(config.get("ranged_damage_reduction",0))>0:name="守护者之盾"
		elif key=="summon":name=str({"locust":"孵化蝗虫","broodling":"孵化巢虫","interceptor":"拦截机"}.get(str(config.get("kind","")),name))
		elif key=="on_death":name="死亡分裂" if config.has("summon") else "死亡爆发"
		if not names.has(name):names.append(name)
	var count: int = 1 if stats.has("attack_modes") else AttackTypes.for_weapon(stats).hit_count(stats)
	for mode in modes:
		if hidden_weapons.has(mode.data.get("id","")):continue
		var behavior := AttackTypes.for_weapon(mode.data)
		var attack_skill: String = behavior.skill_name(mode.data)
		if not attack_skill.is_empty():
			if float(mode.data.get("healing",0))>0:
				if stats.get("skills",{}).has("medivac_healing"):continue
				names.erase("治疗")
			if not names.has(attack_skill):names.append(attack_skill)
		count=maxi(count,behavior.hit_count(mode.data))
	if count>1:
		var name := "双重攻击" if count==2 else "多重攻击"
		if not names.has(name):names.append(name)
	return names

static func text(stats: Dictionary) -> String:
	var modes := weapons(stats)
	var ranges: Array = []
	var bonuses: Array = []
	var layer_ranges: Dictionary = {}
	for mode in modes:
		var weapon: Dictionary = mode.data
		if modes.size() > 1 and weapon.get("id") == "reconnaissance":continue
		var reach := number(weapon.get("range",stats.range))
		if bool(weapon.get("range_from_edge",false)) and float(weapon.get("range",stats.range)) == 0.0:reach="贴身"
		if float(weapon.get("min_range", 0)) > 0:
			reach = number(weapon.min_range) + "-" + reach
		if not ranges.has(reach):ranges.append(reach)
		var layers: Array = weapon.get("target_layers",[])
		if layers.size()==1:layer_ranges[layers[0]]=reach
		var extra: Array = []
		for armor in weapon.get("bonus",{}):
			if float(weapon.bonus[armor])!=0:extra.append(signed_bonus(ARMOR_NAMES.get(armor,armor),weapon.bonus[armor]))
		for tag in weapon.get("bonus_tags",{}):
			if float(weapon.bonus_tags[tag])!=0:extra.append(signed_bonus(TAG_NAMES.get(tag,tag),weapon.bonus_tags[tag]))
		if float(weapon.get("shield_bonus",0))>0:extra.append("护盾+"+number(weapon.shield_bonus))
		if not extra.is_empty():
			bonuses.append((str(mode.label)+" " if str(mode.label)!="" else "")+"、".join(extra))
	var range_text := "/".join(ranges)
	if modes.size()==2 and ranges.size()==2 and layer_ranges.has("ground") and layer_ranges.has("air"):
		range_text="地%s/空%s" % [layer_ranges.ground,layer_ranges.air]
	var reach_label := "射程 " + range_text
	var skills: Dictionary = stats.get("skills", {})
	var summon: Dictionary = skills.get("summon", {})
	if summon.get("kind", "") == "locust" and summon.get("on", "") == "timer" and modes.all(func(mode): return float(mode.data.get("damage", 0.0)) == 0.0):
		reach_label = "召唤触发 " + range_text + " 格（无普攻）"
	elif range_text == "0" and skills.has("detector"):
		reach_label = "侦测 " + number(skills.detector.radius)
		if skills.detector.has("deployed_radius"):
			reach_label += " / 驻留 " + number(skills.detector.deployed_radius)
	elif skills.has("revelation"):
		var reveal_range := "%s射程 %s" % [skills.revelation.get("display_name", "天启"), number(skills.revelation.range)]
		reach_label = reveal_range if range_text == "0" else reach_label + " / " + reveal_range
	var names := skill_names(stats,modes)
	return "%s  移速 %s  护甲 %s\n加成：%s\n技能：%s" % [reach_label,number(stats.speed),ARMOR_NAMES.get(str(stats.get("armor_type","none")),"无分类"),"；".join(bonuses) if not bonuses.is_empty() else "无","、".join(names) if not names.is_empty() else "无"]
