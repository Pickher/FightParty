extends "res://scripts/skills/skill.gd"
## 只在换波时按上次公开的兵营计算空对地火力占比；已出场的单位保留原战术。
const Catalog = preload("res://scripts/catalog.gd")

func _init() -> void:
	priority = 40

static func _air_weapon(sim, kind: String) -> bool:
	var definition = sim.definitions[kind]
	if definition.layer != "air":
		return false
	for weapon in definition.weapons.values():
		if weapon.damage > 0 and weapon.damage_type == "physical" and weapon.target_layers.has("ground"):
			return true
	return false

static func air_share(sim, roster: Array) -> float:
	var air := 0.0
	var total := 0.0
	for slot in roster:
		var stats: Dictionary = sim.catalog[slot.kind]
		var count := maxi(1, int(stats.get("spawn_count", 1)))
		for member in range(count):
			var kind := Catalog.member_kind(slot, member)
			var definition = sim.definitions[kind]
			var child: String = definition.skills.get("summon", {}).get("kind", "")
			# 航母由拦截机攻击，运输机、侦测器等非攻击飞行单位不计入。
			var damaging_air: bool = _air_weapon(sim, kind) or (sim.definitions.has(child) and _air_weapon(sim, child))
			if not damaging_air and not definition.can_damage_layer("ground") and not definition.can_damage_layer("air") and child.is_empty():
				continue
			var price := float(stats.cost) / count
			if kind != slot.kind:
				price += float(stats.get("evolution_cost", 0))
			total += price
			if damaging_air:
				air += price
	return air / total if total > 0.0 else 0.0

func on_spawn(sim) -> void:
	var share: float = sim.air_threat_share[owner.team]
	var has_alternative: bool = sim.definitions[owner.kind].skills.has("infested_hatch")
	owner.infestor_tactic = "shroud" if not has_alternative or (share > 0.0 and share >= float(config.air_share_threshold)) else "hatch"

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if owner.infestor_tactic != "shroud" or int(owner.get("neural_target_id", 0)) > 0:
		return false
	if sim.tick < int(state.get("next_scan", 0)) or not can_pay_energy(sim):
		return false
	state.next_scan = sim.tick + maxi(1, ceili(float(config.cooldown) * sim.rules.tick_rate))
	var best := {}
	var best_score := -INF
	for ally in sim.nearby_team(owner.pos, float(config.range), owner.team):
		var stats: Dictionary = sim.catalog[ally.kind]
		if ally.hp <= 0 or stats.layer != "ground" or sim.is_structure(ally) or sim.has_tag(ally, "detector"):
			continue
		if sim.tick < int(ally.get("microbial_until_tick", 0)) or sim.tick < int(ally.get("invulnerable_until_tick", 0)):
			continue
		# 优先照顾靠前的队友，其次才是自己。同一步已获得保护的友军不再占用其他施法者的名额。
		var score: float = sim.mirror_x(owner.team, ally.pos.x) if ally.id != owner.id else -1.0
		if score > best_score or (score == best_score and ally.id < best.id):
			best = ally
			best_score = score
	if not best.is_empty() and pay_energy(sim):
		best.microbial_until_tick = sim.tick + ceili(float(config.duration) * sim.rules.tick_rate)
		best.microbial_multiplier = 1.0 - float(config.damage_reduction)
	return false

## 武器命中时用发射时的兵种判断来源。大和炮、寄生弹等技能走独立伤害路径。
static func weapon_multiplier(sim, victim: Dictionary, weapon: Dictionary, source: Dictionary) -> float:
	if sim.tick >= int(victim.get("microbial_until_tick", 0)) or str(weapon.get("damage_type", "physical")) != "physical":
		return 1.0
	var kind: String = source.get("kind", "")
	if source.has("config") or not sim.definitions.has(kind) or sim.definitions[kind].layer != "air":
		return 1.0
	return float(victim.microbial_multiplier)
