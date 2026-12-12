extends RefCounted
## 每局从兵种模板建立能力表。决策只读取已公开的兵营组，不依赖战场单位或当前隐形状态。

var profiles: Dictionary = {}

func _init(catalog: Dictionary, definitions: Dictionary) -> void:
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
		var summon: String = skills.get("summon", {}).get("kind", "")
		var raised: String = skills.get("corpse_raise", {}).get("summon", "")
		for layer in ["ground", "air"]:
			# can_damage_layer 已覆盖所有武器模式、延迟伤害和伤害光环。
			if (definition.can_damage_layer(layer)
					or (definitions.has(summon) and definitions[summon].can_damage_layer(layer))
					or (definitions.has(raised) and definitions[raised].can_damage_layer(layer))):
				layers[layer] = true
		# 限时开火的辅助和自爆兵计入作战威胁，不能单独承担一层的持续火力。
		var sustained := not (skills.has("support_escort") or skills.has("suicide") or skills.has("contact_self_destruct"))
		profiles[kind] = {
			"combat": not layers.is_empty(), "layers": layers,
			"sustained": sustained, "area_layers": area_layers, "ranges": ranges,
			"layer": definition.layer, "cost": int(stats.cost), "pack_size": int(stats.get("spawn_count", 1)),
			"detector": skills.has("detector"),
			"reveal": skills.has("detector") or skills.has("revelation") or float(skills.get("emp", {}).get("reveal_seconds", 0)) > 0,
			"cloak": skills.has("permanent_cloak") or skills.has("reactive_cloak"),
			"field": skills.has("cloaking_field")
		}

func analyze(last_enemy: Array) -> Dictionary:
	var threat := {
		"required_layers": {}, "layers": {}, "combat_value": 0, "cloak_value": 0,
		"field_risk": false, "anti_air": false, "reveal": false, "counts": {}, "population": {}
	}
	var providers := 0
	for slot in last_enemy:
		if not profiles.has(slot.kind):
			continue
		threat.counts[slot.kind] = int(threat.counts.get(slot.kind, 0)) + 1
		if profiles[slot.kind].field:
			providers += 1
	for kind in threat.counts:
		var profile: Dictionary = profiles[kind]
		threat.reveal = threat.reveal or profile.reveal
		if not profile.combat:
			continue
		var value := int(profile.cost) * int(threat.counts[kind])
		threat.combat_value += value
		threat.layers[profile.layer] = true
		var units := int(threat.counts[kind]) * int(profile.pack_size)
		threat.population[profile.layer] = int(threat.population.get(profile.layer, 0)) + units
		threat.anti_air = threat.anti_air or profile.layers.has("air")
		# 力场不能掩护施放者本人。按潜在受益编组计价，与自身隐形重叠时只计一次。
		var covered := providers > int(profile.field)
		threat.field_risk = threat.field_risk or covered
		if profile.cloak or covered:
			threat.required_layers[profile.layer] = true
			threat.cloak_value += value
	return threat
