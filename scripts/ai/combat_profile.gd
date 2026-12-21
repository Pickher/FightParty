extends RefCounted
## 每局从兵种模板建立能力表。决策只读取已公开的兵营组，不依赖战场单位或当前隐形状态。
const Catalog = preload("res://scripts/catalog.gd")

var profiles: Dictionary = {}

func _init(catalog: Dictionary, definitions: Dictionary) -> void:
	var sources := Catalog.evolution_sources(catalog)
	for kind in catalog:
		var stats: Dictionary = catalog[kind]
		if stats.structure or stats.get("status") == "summoned":
			continue
		var definition = definitions[kind]
		var skills: Dictionary = definition.skills
		var layers := {}
		var area_layers := {}
		var ranges := {}
		for weapon in definition.weapons.values():
			if weapon.damage <= 0:
				continue
			for layer in weapon.target_layers:
				ranges[layer] = maxf(float(ranges.get(layer, 0)), weapon.range)
				if weapon.splash > 0 or weapon.delivery.type in ["line", "cone"]:
					area_layers[layer] = true
		var summon: String = skills.get("summon", skills.get("infested_hatch", {})).get("kind", "")
		for layer in skills.get("fungal_growth", {}).get("target_layers", []):
			area_layers[layer] = true
		var raised: String = skills.get("corpse_raise", {}).get("summon", "")
		for layer in ["ground", "air"]:
			# can_damage_layer 已覆盖所有武器模式、延迟伤害和伤害光环。
			if (definition.can_damage_layer(layer)
					or (definitions.has(summon) and definitions[summon].can_damage_layer(layer))
					or (definitions.has(raised) and definitions[raised].can_damage_layer(layer))):
				layers[layer] = true
		# 限时开火的辅助和自爆兵计入作战威胁，不能单独承担一层的持续火力。
		var sustained := not ((skills.has("fungal_growth") and ranges.is_empty()) or skills.has("support_escort") or skills.has("suicide") or skills.has("contact_self_destruct"))
		# 穿刺者和就绪的寡妇雷会从隐身中攻击。蟑螂的潜地移动不具备这个能力。
		var deployment: Dictionary = skills.get("deployment", {})
		var cloaked_ambush: bool = deployment.get("mode", "") == "burrow" and (definition.burrow_cloak or deployment.get("cloak_when_ready", false))
		# 电脑按整组规划进化，组价包含原兵种和每只的进化费。识别敌情时再按实际人数分摊。
		var source: String = sources.get(kind, kind)
		var pack_size := int(catalog[source].get("spawn_count", 1))
		var order := {"kind": source}
		if source != kind:
			order.member_kinds = []
			order.member_kinds.resize(pack_size)
			order.member_kinds.fill(kind)
		profiles[kind] = {
			"combat": not layers.is_empty(), "layers": layers,
			"sustained": sustained, "area_layers": area_layers, "ranges": ranges,
			"layer": definition.layer, "cost": Catalog.group_minerals(catalog, order), "pack_size": pack_size, "order": order,
			"spawn_count": int(stats.get("spawn_count", 1)),
			"detector": skills.has("detector"),
			"reveal": skills.has("fungal_growth") or skills.has("detector") or skills.has("revelation") or float(skills.get("emp", {}).get("reveal_seconds", 0)) > 0,
			"cloak": skills.has("permanent_cloak") or skills.has("reactive_cloak") or cloaked_ambush,
			"field": skills.has("cloaking_field")
		}

## 同一营位可包含原兵和进化兵，整组招募价只应计算一次。
static func member_counts(slot: Dictionary, available: Dictionary) -> Dictionary:
	if not slot.has("member_kinds"):
		return {str(slot.kind): available[slot.kind].spawn_count}
	var counts := {}
	for kind in slot.member_kinds:
		counts[kind] = int(counts.get(kind, 0)) + 1
	return counts

static func mineral_value(profile: Dictionary, members: int) -> int:
	return roundi(float(profile.cost) * members / float(profile.pack_size))

func analyze(last_enemy: Array) -> Dictionary:
	var threat := {
		"required_layers": {}, "layers": {}, "combat_value": 0, "cloak_value": 0,
		"field_risk": false, "anti_air": false, "reveal": false, "counts": {}, "population": {}
	}
	var providers := 0
	for slot in last_enemy:
		if not profiles.has(slot.kind):
			continue
		var counts := member_counts(slot, profiles)
		for kind in counts:
			threat.counts[kind] = int(threat.counts.get(kind, 0)) + int(counts[kind])
			if profiles[kind].field:
				providers += int(counts[kind])
	for kind in threat.counts:
		var profile: Dictionary = profiles[kind]
		threat.reveal = threat.reveal or profile.reveal
		if not profile.combat:
			continue
		var units := int(threat.counts[kind])
		var value := mineral_value(profile, units)
		threat.combat_value += value
		threat.layers[profile.layer] = true
		threat.population[profile.layer] = int(threat.population.get(profile.layer, 0)) + units
		threat.anti_air = threat.anti_air or profile.layers.has("air")
		# 力场不能掩护施放者本人。按潜在受益编组计价，与自身隐形重叠时只计一次。
		var covered := providers > int(profile.field)
		threat.field_risk = threat.field_risk or covered
		if profile.cloak or covered:
			threat.required_layers[profile.layer] = true
			threat.cloak_value += value
	return threat
