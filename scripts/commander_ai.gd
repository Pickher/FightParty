# 只读取公开敌情和己方兵营、钱包与塔状态。选择和付款分开，实际交易由 BattleSim 校验。
extends RefCounted
const CombatProfile = preload("res://scripts/ai/combat_profile.gd")
const PurchasePlan = preload("res://scripts/ai/purchase_plan.gd")
const DetectorPlacement = preload("res://scripts/ai/detector_placement.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Sim = preload("res://scripts/battle_sim.gd")
const AttackTypes = preload("res://scripts/attacks/attack_registry.gd")
var catalog: Dictionary
var rules: Dictionary
var rng := RandomNumberGenerator.new()
var race: String = "terran"
# 本种族可选兵种（已实装、非结构体），顺序与 units.json 一致。
var pool: Array = []
var config: Dictionary = {}
# 只用来调用护甲公式，不推进战斗。
var calculator: Sim
# 射程低于此值的单位视为前排，优先放在最靠前的空格；其余放在后方空格。
const FRONT_RANGE := 2.2
var intel: CombatProfile
var _pending_kind := ""
var _pending_enemies := {}
var _matchups := {}

## 给随机生成器设置种子。相同种子与调用顺序会产生相同选择，方便复现问题。
func _init(seed_value: int = 42, race_id: String = "terran") -> void:
	rng.seed = seed_value
	race = race_id
	var frontier := not Catalog.RACES.has(race)
	calculator = Sim.new(0, {"structures":false, "frontier":frontier})
	catalog = calculator.catalog
	rules = calculator.rules
	intel = CombatProfile.new(catalog, calculator.definitions)
	pool = Catalog.race_units(catalog, race)
	config = Catalog.races(frontier)[race].get("ai", {})

## 只比较真实伤害效率。侦测等让部队获得目标的能力单独规划。
func counter_for(enemy_kind: String) -> String:
	var best := ""
	var best_score := 0.0
	for kind in pool:
		var score := _efficiency(kind, enemy_kind)
		if score > best_score + 0.000001:
			best = kind
			best_score = score
	return best

func _efficiency(kind: String, enemy_kind: String) -> float:
	if not _matchups.has(enemy_kind):
		_matchups[enemy_kind] = {}
	var scores: Dictionary = _matchups[enemy_kind]
	if scores.has(kind):
		return scores[kind]
	var enemy: Dictionary = catalog[enemy_kind]
	var victim := {"kind": enemy_kind, "shield": float(enemy.shield)}
	var stats: Dictionary = catalog[kind]
	var reserve_mode: String = stats.get("skills", {}).get("ammo_reserve", {}).get("mode_id", "")
	var best := 0.0
	for weapon in stats.get("attack_modes", stats.get("skills", {}).get("weapon_switch", {}).get("weapons", [stats])):
		if float(weapon.damage) > 0 and weapon.get("target_layers", stats.target_layers).has(enemy.layer):
			if not reserve_mode.is_empty() and weapon.id == reserve_mode:
				# 开局连发只消耗预存量，持续火力取决于单发补充速度。
				best = maxf(best, calculator.expected_damage(weapon, victim) / float(weapon.interval))
			else:
				best = maxf(best, AttackTypes.for_weapon(weapon).expected_dps(calculator, weapon, victim))
	var profile: Dictionary = intel.profiles[kind]
	scores[kind] = best * float(profile.pack_size) / maxf(1.0, float(profile.cost))
	return scores[kind]

## 先找能补齐缺失层的常规火力。自爆兵、限时开火的辅助和纯侦测不充当唯一主力。
func _minimum_firepower(layers: Dictionary, plan: PurchasePlan) -> String:
	var missing := layers.keys().filter(func(layer): return not plan.layers.has(layer))
	if missing.is_empty():
		return ""
	var best := ""
	var coverage := 0
	var price := INF
	for kind in pool:
		var profile: Dictionary = intel.profiles[kind]
		if not profile.sustained:
			continue
		var hits := 0
		for layer in missing:
			if profile.layers.has(layer):
				hits += 1
		var cost := float(profile.cost) + float(catalog[profile.order.kind].get("gas_cost", 0))
		if hits == 0 or hits < coverage or (hits == coverage and cost >= price) or not plan.reachable(kind):
			continue
		best = kind
		coverage = hits
		price = cost
	return best

## 只按永久编组计算，已有两组或每波已有两名侦测者时停止追加。
func _detector_goal(threat: Dictionary, plan: PurchasePlan) -> String:
	if threat.required_layers.is_empty() or plan.detector_groups >= 2 or plan.detector_units >= 2:
		return ""
	if not threat.required_layers.keys().any(func(layer): return plan.layers.has(layer)):
		return ""
	if plan.detector_groups > 0:
		if not threat.anti_air or (not threat.field_risk and threat.cloak_value * 4 < threat.combat_value):
			return ""
	for kind in pool:
		var profile: Dictionary = intel.profiles[kind]
		if not profile.detector or not plan.reachable(kind):
			continue
		if plan.detector_groups > 0:
			if profile.cloak and not threat.reveal:
				continue
			if plan.combat_value < 4 * (plan.detector_value + int(catalog[kind].cost)):
				continue
		return kind
	return ""

func _required_goal(threat: Dictionary, plan: PurchasePlan) -> String:
	var kind := _minimum_firepower(threat.required_layers, plan)
	if kind != "":
		return kind
	if plan.detector_groups == 0:
		kind = _detector_goal(threat, plan)
		if kind != "":
			return kind
	kind = _minimum_firepower(threat.layers, plan)
	if kind != "":
		return kind
	# 默认首波前只有 320 矿，空兵营先准备一组可及时出场的主力。
	if plan.combat_value == 0:
		var opener := str(config.get("opener", ""))
		if pool.has(opener) and plan.reachable(opener):
			return opener
	var front := str(config.get("front", ""))
	if (threat.layers.is_empty() or threat.layers.has("ground")) and pool.has(front):
		if int(plan.counts.get(front, 0)) < int(config.get("front_min", 0)) and plan.reachable(front):
			return front
	return _detector_goal(threat, plan)

## 以敌方各作战编组的矿值加权。阵容密集时提高范围武器收益，重复采购同种兵的权重递减。
func _reinforcement_score(kind: String, threat: Dictionary, plan: PurchasePlan) -> float:
	var stats: Dictionary = catalog[kind]
	var attacker: Dictionary = intel.profiles[kind]
	var score := 0.0
	var has_target := false
	for enemy in threat.counts:
		var profile: Dictionary = intel.profiles[enemy]
		if not profile.combat or not attacker.layers.has(profile.layer):
			continue
		has_target = true
		var value := CombatProfile.mineral_value(profile, threat.counts[enemy])
		var reach := float(attacker.ranges.get(profile.layer, 0))
		var advantage := 1.0 + minf(reach, 12.0) / 24.0
		if attacker.area_layers.has(profile.layer) and threat.population[profile.layer] >= 6:
			advantage *= 2.0
		score += _efficiency(kind, enemy) * value * advantage
	if threat.combat_value > 0 and not has_target:
		return 0.0
	# 召唤、法术型输出仍可参与混编；一次性自爆伤害不能按持续火力反复计算。
	var skills: Dictionary = stats.skills
	if skills.has("suicide") or skills.has("contact_self_destruct"):
		score *= 0.15
	var weight := 1.0 + sqrt(score / maxi(1, threat.combat_value)) * 12.0
	return weight / (1.0 + int(plan.counts.get(kind, 0)))

func _ordinary_goal(threat: Dictionary, plan: PurchasePlan, wait_budget: int) -> String:
	# 在敌方兵种构成未变时先兑现已有计划，防止刚攒够钱就被同价辅助截走。
	if _pending_kind != "" and pool.has(_pending_kind) and plan.reachable(_pending_kind):
		if _pending_enemies.size() == threat.counts.size() and _pending_enemies.has_all(threat.counts.keys()):
			return _pending_kind
	var support := str(config.get("support", ""))
	if pool.has(support) and not plan.counts.has(support) and plan.reachable(support):
		var price := int(catalog[support].cost)
		if plan.combat_value + plan.minerals >= int(config.get("support_value", 0)):
			if plan.minerals >= price or plan.combat_value >= 2 * price:
				return support
	var candidates := []
	var weights := PackedFloat32Array()
	for kind in pool:
		var profile: Dictionary = intel.profiles[kind]
		if kind == support or profile.detector or not profile.combat or not plan.reachable(kind):
			continue
		if int(profile.cost) > plan.minerals + wait_budget:
			continue
		var weight := _reinforcement_score(kind, threat, plan)
		if weight > 0.0:
			candidates.append(kind)
			weights.append(weight)
	if candidates.is_empty():
		return ""
	return candidates[rng.rand_weighted(weights)]

## 预留只表示停止本轮支出。下次收入仍从真实钱包和实际购买成功的组数开始。
func _order(kind: String, plan: PurchasePlan) -> bool:
	if not _affordable(kind, plan.minerals, plan.gas, plan.cores, plan.counts):
		plan.saving_for = kind
		plan.reason = "saving"
		return false
	var stats: Dictionary = catalog[kind]
	var cell: int
	if intel.profiles[kind].detector:
		cell = DetectorPlacement.choose(plan.roster, kind, catalog, rules, intel.profiles)
	else:
		var front: bool = float(stats.range) < FRONT_RANGE and kind != config.get("support") and not stats.skills.has("support_escort")
		cell = _free_cell(plan.taken, front)
	if cell < 0:
		plan.reason = "no_capacity"
		return false
	plan.append_purchase(kind, cell)
	return true

func _plan_tower(ctx: Dictionary, seen: Array, plan: PurchasePlan) -> void:
	if not ctx.has("own_tower"):
		return
	var tower: Dictionary = ctx.own_tower
	plan.tower = tower_plan(seen, plan.roster, plan.minerals, tower.level, tower.cooldown, tower.upgrade_cost)
	if plan.tower == "":
		return
	var price := int(tower.upgrade_cost) if tower.level > 0 else int(catalog[Catalog.tower_kind(race)].cost)
	if plan.tower == "save":
		if price > plan.minerals + plan.future_minerals or ctx.waves_remaining <= 0:
			plan.tower = ""
		return
	plan.tower_at = plan.purchases.size()
	plan.minerals -= price

## 输入仅包含上一波公开阵容、己方信息与公开时钟。每次成功规划都占用一个新格，满格停止。
func plan_turn(ctx: Dictionary) -> Dictionary:
	var seen: Array = ctx.last_enemy if ctx.enemy_public else []
	var plan := PurchasePlan.new(ctx, catalog, intel.profiles)
	var threat := intel.analyze(seen)
	var capacity := int(rules.columns * rules.rows)
	if ctx.waves_remaining > 0:
		while plan.taken.size() < capacity:
			var kind := _required_goal(threat, plan)
			if kind == "":
				break
			_pending_kind = ""
			if not _order(kind, plan):
				return plan.result()
	_plan_tower(ctx, seen, plan)
	if ctx.waves_remaining <= 0 or plan.taken.size() >= capacity:
		_pending_kind = ""
		if plan.taken.size() >= capacity:
			plan.reason = "no_capacity"
		return plan.result()
	if plan.tower == "save":
		return plan.result()
	while plan.taken.size() < capacity:
		var kind := _ordinary_goal(threat, plan, int(ctx.get("wait_budget", 3000)))
		_pending_kind = ""
		if kind == "":
			break
		if not _order(kind, plan):
			_pending_kind = plan.saving_for
			_pending_enemies = threat.counts
			break
	return plan.result()

## 旧接口没有塔状态或剩余时钟，仍只返回当前钱包可以支付的订单。
func buy_list(last_enemy: Array, roster: Array, minerals: int, gas: int = 0, cores: int = 0) -> Array:
	return plan_turn({"enemy_public": true, "last_enemy": last_enemy, "own_roster": roster,
			"wallet": {"minerals": minerals, "gas": gas, "cores": cores}, "waves_remaining": 1}).purchases

## 落后时每次决策至多建造或升级一次；资源不足时继续攒矿。
func tower_plan(last_enemy: Array, roster: Array, minerals: int, tower_level: int, cooldown_left: float = 0.0, next_upgrade_cost: int = 0) -> String:
	if cooldown_left > 0.0 or (tower_level > 0 and next_upgrade_cost <= 0):
		return ""
	if _roster_value(last_enemy) <= _roster_value(roster):
		return ""
	if tower_level > 0:
		return "upgrade" if minerals >= next_upgrade_cost else "save"
	var tower: String = Catalog.tower_kind(race)
	return "build" if minerals >= int(catalog[tower].cost) else "save"

func wants_tower(last_enemy: Array, roster: Array, minerals: int, active_towers: int, cooldown_left: float = 0.0) -> bool:
	return tower_plan(last_enemy, roster, minerals, active_towers, cooldown_left) == "build"

## 从空兵营开始的一整份阵容，供测试与旧接口使用。
func choose(last_enemy: Array, budget: int) -> Array:
	return buy_list(last_enemy, [], budget)

func _affordable(kind: String, minerals: int, gas: int, cores: int, counts: Dictionary = {}) -> bool:
	var profile: Dictionary = intel.profiles[kind]
	var stats: Dictionary = catalog[profile.order.kind]
	return Catalog.roster_limit_error(catalog[kind], int(counts.get(kind,0))).is_empty() and int(profile.cost)<=minerals and int(stats.get("gas_cost",0))<=gas and int(stats.get("core_cost",0))<=cores

func _roster_value(roster: Array) -> int:
	var total := 0
	for slot in roster:
		if catalog.has(slot.kind):
			total += Catalog.group_minerals(catalog,slot)
	return total

## 前排单位从最右（最靠前）一列找空格，后排单位从最左一列找；同列内从中间行向两侧。
func _free_cell(taken: Dictionary, front: bool) -> int:
	var columns := int(rules.columns)
	var rows := int(rules.rows)
	var row_order: Array = []
	for offset in range(rows):
		var row: int = (rows - 1) / 2 + (offset + 1) / 2 * (1 if offset % 2 == 1 else -1)
		row_order.append(row)
	for step in range(columns):
		var col: int = columns - 1 - step if front else step
		for row in row_order:
			var cell: int = row * columns + col
			if not taken.has(cell):
				return cell
	return -1
