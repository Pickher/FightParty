# 中文导读：战斗规则核心。只计算数据，不画单位、不播放动画。
# team=0 表示玩家，team=1 表示电脑；数组下标也沿用这个约定。
# var 定义变量，func 定义函数，Array 是数组，Dictionary 是字典，Vector2 是二维坐标。
# 当前每秒计算 20 次，每次 step() 是一个 tick；画面帧率不决定攻击速度。
extends RefCounted
## 独立的固定步战斗模拟：不依赖场景节点或渲染器。
const Frontier = preload("res://scripts/frontier.gd")
const ForceStrategy = preload("res://scripts/force_strategy.gd")
const DebugBattle = preload("res://scripts/debug_battle.gd")
const Economy = preload("res://scripts/economy/desert_storm_economy.gd")
const WaveMarch = preload("res://scripts/skills/services/wave_march.gd")
const GroundContact = preload("res://scripts/units/ground_contact.gd")
const AirContact = preload("res://scripts/units/air_contact.gd")
const FormationLayout = preload("res://scripts/formation_layout.gd")
const RecruitEvolution = preload("res://scripts/recruit_evolution.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Unit = preload("res://scripts/units/unit.gd")
const WeaponDefinition = preload("res://scripts/units/weapon_definition.gd")
const BaseDefense = preload("res://scripts/units/base_defense.gd")
const AttackSequences = preload("res://scripts/skills/services/attack_sequence_service.gd")
const AttackTypes = preload("res://scripts/attacks/attack_registry.gd")
const RadialAttack = preload("res://scripts/attacks/radial_attack.gd")
const SkillSystem = preload("res://scripts/skills/skill_system.gd")
const DeploymentSkill = preload("res://scripts/skills/deployment.gd")
const Shield = preload("res://scripts/skills/services/shield_service.gd")
const StatusService = preload("res://scripts/skills/services/status_service.gd")
const SlowService = preload("res://scripts/skills/services/slow_service.gd")
const AreaService = preload("res://scripts/skills/services/area_service.gd")
const DefensiveFog = preload("res://scripts/skills/defensive_fog.gd")
const GammaWaves = preload("res://scripts/skills/services/gamma_wave_service.gd")
const SummonService = preload("res://scripts/skills/services/summon_service.gd")
const ZergSupportEffects = preload("res://scripts/skills/services/zerg_support_effects.gd")
const NeuralParasite = preload("res://scripts/skills/neural_parasite.gd")
const CaptureTongue = preload("res://scripts/skills/capture_tongue.gd")
var neural_links: Dictionary = {}
var support_fields: Array = []
var skill_system = SkillSystem.new()
var wave_march := WaveMarch.new()
var airlift := preload("res://scripts/skills/services/airlift_service.gd").new()
var skill_areas: Array = []
var spawn_queue: Array = []
var pending_effects: Array = []
var aura_modifiers: Dictionary = {}
var teleports: Dictionary = {}
var self_destruct: Dictionary = {}

var rules: Dictionary
var catalog: Dictionary
var forces: Array = []
var force_info: Dictionary = {}
var force_modes: Array[String] = [ForceStrategy.DEFAULT, ForceStrategy.DEFAULT]
var evolution_sources: Dictionary
var definitions: Dictionary = {}
# id → Unit 实例。units/by_id/技能持有 Unit.state 的同一引用，只有一份可变状态。
var unit_instances: Dictionary = {}
# 双方种族，整局固定（开局设置的 races 覆盖 rules 默认值）；只能购买本方种族的已实装兵种。
var races: Array = ["terran", "terran"]
# 第一次交战（任何单位、结构体或基地首次受到敌方伤害）之后才公开双方种族与上一波阵容。
var revealed: bool = false
var revealed_tick: int = -1
# 双方的永久兵营。kind 始终为购买组，member_kinds 按成员记录进化后的出战形态。
# deployed 表示已出场；member_positions 为组内各成员相对出兵中心的坐标，不改变购买归属。
var formations: Array = [[], []]
# 每方分别选择下一波使徒战术，原图开局用后撤传送。
const DEFAULT_ADEPT_TACTIC := "retreat"
var adept_tactics: Array[String] = [DEFAULT_ADEPT_TACTIC, DEFAULT_ADEPT_TACTIC]
# 上一波已出兵阵容（kind/cell及可选member_positions），按原公开时机供双方查看。
var last_formations: Array = [[], []]
# 双方当前矿物，收入由独立经济组件结算。
var minerals: Array = [0, 0]
var debug_unlimited_minerals := false
var economy: Economy
var next_wave_tick: int = 0
# 每队累计建造次数；建造资格按最近建造的塔和摧毁时刻判断。
var tower_builds: Array = [0, 0]
var _built_tower_ids: Array[int] = [0, 0]
var _tower_rebuild_at: Array[int] = [0, 0]
var units: Array = []
# 只保存正在接敌绕行的单位；不改变攻击或技能状态。
var ground_detours: Dictionary = {}
# 已发出的传播攻击独立于发射者存活，按固定步推进。
var attack_waves: Array = []
var incendiaries: Array[Dictionary] = []
var gamma_waves: Array[Dictionary] = []
var gamma_blasts: Array[Dictionary] = []
var sludge := preload("res://scripts/skills/services/sludge_service.gd").new()
var assimilation := preload("res://scripts/skills/services/assimilation_service.gd").new()
var brood_carriers: Dictionary = {}
# 保留已有整格铺设接口。圆形泥迹和计时由同一地表服务管理。
var sludge_cells: Dictionary = sludge.cells
var attack_sequences: Array = []
var point_defenses: Array[Dictionary] = [{}, {}]
var projectiles: Array = []
var next_projectile_id: int = 1
var active_beams: Array = []
var bases: Array = [0.0, 0.0]
var base_defenses: Array = []
var tick: int = 0
var wave: int = 0
# 额外出兵独立分批，避免同一时刻的多波援军被护航、随队行军或先知当成同一波。
var _extra_waves: int = 0
# 最后一波出兵的 tick；-1 表示还没到最后一波。
var final_wave_tick: int = -1
var next_id: int = 1
var finished: bool = false
# 胜负编码：-2 尚未结束，-1 平局，0 玩家赢，1 电脑赢。
var winner: int = -2
# 本步发生的事情交给界面处理；例如 wave 出兵、attack 攻击、ended 结束。
var events: Array = []
var journal: Dictionary = {}
var kills: Array = [0, 0]
var losses: Array = [0, 0]
# 累计理论单位伤害（含超过剩余生命的部分），不等于实际扣除血量；不含基地伤害。
var damage_done: Array = [0.0, 0.0]
var buckets: Dictionary = {}
# 按阵营分开的同尺寸空间桶，以及本步的 id → 单位索引；只用于索敌加速，不改变选择结果。
var team_buckets: Array = [{}, {}]
var high_threat_buckets: Array = [{}, {}]
var by_id: Dictionary = {}
const RadarScan = preload("res://scripts/skills/radar_scan.gd")
var radar_emitters: Array[Dictionary] = [{}, {}]
var radar_scans: Array[Dictionary] = []
var detectors: Array = [{}, {}]
# 分离按模型体积检查邻居；粗桶 4 格，细桶 2 格。
var fine_buckets: Dictionary = {}
const BUCKET := 4.0
const FINE := 2.0
var max_body_radius := 0.5

## 创建一局新的战斗数据。overrides 覆盖 rules 中的同名字段（开局设置），并写入战报以便重放。
func _init(seed_value: int = 42, overrides: Dictionary = {}) -> void:
	var frontier := bool(overrides.get("frontier", false))
	# 旧战报或预设可能带着完整的旧经济配置，不能让它重新启用已移除的气厂。
	if frontier and overrides.has("economy"):
		overrides = overrides.duplicate(true)
		for key in overrides.economy.keys():
			if str(key).begins_with("gasworks_"):
				overrides.economy.erase(key)
	rules = Catalog.rules(frontier)
	catalog = Catalog.units(frontier)
	evolution_sources = Catalog.evolution_sources(catalog)
	rules.merge(overrides, true)
	if frontier:
		force_info = Frontier.forces(catalog)
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		rules.races = Frontier.resolve(rules.races, Catalog.races(true).keys(), true, rng)
		forces = Frontier.resolve(rules.forces, force_info.keys(), false, rng)
		rules.forces = forces.duplicate()
	engage_radius = float(rules.get("engage_radius",0.0))
	economy = Economy.new(rules.economy)
	next_wave_tick = int(float(rules.first_wave_seconds)*float(rules.tick_rate))
	definitions = Catalog.definitions(catalog, rules)
	for kind in definitions:
		catalog[kind] = definitions[kind].to_data()
	races = rules.races.duplicate()
	for team in range(2):
		if not frontier and not Catalog.RACES.has(races[team]):
			races[team] = "terran"
	base_defenses = [BaseDefense.create(bool(rules.get("structures", true))), BaseDefense.create(bool(rules.get("structures", true)))]
	bases = [base_max_hp(0), base_max_hp(1)]
	minerals = [int(rules.start_minerals), int(rules.start_minerals)]
	journal = {"rules_version":rules.version,"seed":seed_value,"settings":overrides.duplicate(true),"actions":[],"waves":[],"economy_events":[],"economy_config":rules.economy.duplicate(true),"initial_minerals":minerals.duplicate(),"separate_evolution_refund":true}
	if frontier:
		journal.settings.races = races.duplicate()
		journal.settings.forces = forces.duplicate()
	if bool(rules.get("structures", true)):
		for team in range(2):
			_place_structure(team, "treasury", "treasury")

## 宝库、玩家防御塔是 units 中的静止单位；基地防御层不是独立实体。
func _place_structure(team: int, kind: String, slot: String) -> Dictionary:
	return spawn_unit(team, kind, layout_pos(team,slot))

func is_structure(unit: Dictionary) -> bool:
	return bool(catalog[unit.kind].get("structure", false))

## 当前种族的可建造防御塔和基地防御层独立结算。
func tower_kind(team: int) -> String:
	return Catalog.tower_kind(str(races[team]))

func tower_alive(team: int) -> bool:
	return unit_instances.has(_built_tower_ids[team])

func tower_level(team: int) -> int:
	var tower = unit_instances.get(_built_tower_ids[team])
	return int(tower.state.get("tower_level", 1)) if tower != null else 0

func tower_max_level(team: int) -> int:
	var upgrades: Dictionary = catalog[tower_kind(team)].skills.get("tower_upgrades", {})
	return int(upgrades.get("max_level", 1))

## 只有现在存在下一级时才返回价格，矿物余额另行校验。
func tower_upgrade_cost(team: int) -> int:
	var level := tower_level(team)
	if level == 0 or level >= tower_max_level(team):
		return 0
	return int(catalog[tower_kind(team)].skills.tower_upgrades.upgrade_cost)

func tower_upgrade_error(team: int) -> String:
	var error := _editable(team)
	if not error.is_empty():return error
	if not tower_alive(team):return "请先建造防御塔"
	if tower_max_level(team) == 1:return "该防御塔无法升级"
	if tower_level(team) >= tower_max_level(team):return "防御塔已满级"
	if wallet(team).minerals < tower_upgrade_cost(team):return "矿物不足"
	return ""

func upgrade_tower(team: int) -> String:
	var error := tower_upgrade_error(team)
	if not error.is_empty():return error
	var tower: Dictionary = unit_instances[_built_tower_ids[team]].state
	change_wallet(team, {"minerals":tower_upgrade_cost(team)}, -1)
	skill_system.get_component(tower, "tower_upgrades").advance(self)
	events.append({"type":"tower_upgraded","team":team,"id":tower.id,"level":tower.tower_level})
	_log(team, {"type":"upgrade_tower"})
	return ""

func tower_cooldown_left(team: int) -> float:
	return float(maxi(0, _tower_rebuild_at[team] - tick)) / float(rules.tick_rate)

## 建造使用完整占地半径，模型和碰撞都必须留在己方半场。
func tower_placement_radius(team: int) -> float:
	var stats: Dictionary = catalog[tower_kind(team)]
	var size: Array = stats.get("size",[1.0,1.0])
	return maxf(float(stats.collision_radius),maxf(float(size[0]),float(size[1]))*0.5)

func tower_position_error(team: int, position: Vector2) -> String:
	if team<0 or team>1:return "无效阵营"
	if not is_finite(position.x) or not is_finite(position.y):return "建造位置无效"
	var bounds: Dictionary = rules.layout.bounds
	var radius := tower_placement_radius(team)
	if position.x-radius<float(bounds.left) or position.x+radius>float(bounds.right) or position.y-radius<float(bounds.top) or position.y+radius>float(bounds.bottom):
		return "防御塔不能超出地图边界"
	var middle := float(rules.world_width)*0.5
	if (team==0 and position.x+radius>middle) or (team==1 and position.x-radius<middle):
		return "只能在己方半场建造，塔身不能越过中线"
	for side in range(2):
		if position.distance_to(base_pos(side))<radius+float(rules.layout.base_radius):return "不能与基地重叠"
	for unit in units:
		if float(unit.hp)<=0 or not is_structure(unit):continue
		if position.distance_to(unit.pos)<radius+body_radius(unit):return "不能与宝库或其他建筑重叠"
	return ""

## 未选位置时只校验资格；给出位置时，购买和预览使用完全相同的选址规则。
func tower_error(team: int, position: Variant = null) -> String:
	var error := _editable(team)
	if not error.is_empty():return error
	if tower_alive(team):return "已建造防御塔"
	var remaining := tower_cooldown_left(team)
	if remaining > 0.0:return "%d秒后才能再次建造" % ceili(remaining)
	if wallet(team).minerals < int(catalog[tower_kind(team)].cost):return "矿物不足"
	if position!=null:return tower_position_error(team,position) if position is Vector2 else "建造位置无效"
	return ""

## 在所选位置建造，全部校验通过后才扣矿。无坐标仅兼容旧调用与旧战报。
func build_tower(team: int, position: Variant = null) -> String:
	var error := _editable(team)
	if not error.is_empty():return error
	var point: Variant = layout_pos(team,"tower") if position==null else position
	error=tower_error(team,point)
	if error.is_empty():
		change_wallet(team, {"minerals":catalog[tower_kind(team)].cost}, -1)
		tower_builds[team] += 1
		var built := spawn_unit(team,tower_kind(team),point)
		_built_tower_ids[team] = int(built.id)
		events.append({"type":"tower_built","team":team,"id":built.id,"pos":point})
		_log(team, {"type":"build_tower","position":[point.x,point.y]})
	return error

## 电脑使用相同选址校验，在己方宝库前方选择防守点；失败时回退旧候选位。
func suggested_tower_position(team: int) -> Vector2:
	var point := layout_pos(team,"treasury")+Vector2(6.0 if team==0 else -6.0,0)
	return point if tower_position_error(team,point).is_empty() else layout_pos(team,"tower")

## 累计一份阵容的总价；未知兵种或错误元素返回 -1，由校验函数拒绝。
func formation_cost(formation: Array) -> int:
	var total := 0
	for slot in formation:
		if not slot is Dictionary:
			return -1
		var kind := Catalog.saved_unit_kind(slot.get("kind"))
		if not _buyable(kind) or evolution_sources.has(kind) or not RecruitEvolution.valid_group(catalog[kind], slot):
			return -1
		total += Catalog.group_minerals(catalog, slot)
	return total

func _buyable(kind) -> bool:
	return kind is String and catalog.has(kind) and not bool(catalog[kind].get("structure", false)) and catalog[kind].get("status") != "force"

## 某方能否购买该兵种：未知兵种、结构体、未实装（stub）或不属于本方阵营都会被拒绝。
func kind_error(team: int, kind, evolving: bool = false) -> String:
	if not _buyable(kind):
		return "未知兵种"
	if not bool(catalog[kind].get("available",true)):
		return "该兵种已暂时停用"
	if not Catalog.is_ready(catalog[kind]):
		return "该兵种尚未实装"
	if str(catalog[kind].get("race", "")) != str(races[team]):
		return "不属于本方种族"
	if not evolving and evolution_sources.has(kind):
		return "%s只能由%s进化获得" % [catalog[kind].name, catalog[evolution_sources[kind]].name]
	return ""

func _cell_error(cell) -> String:
	# JSON 读出的数字可能是浮点数，所以允许 5.0，但拒绝 5.5 这样的非整数格子。
	if not (cell is int or cell is float) or float(cell) != floor(float(cell)):
		return "格子编号无效"
	if cell < 0 or cell >= int(rules.columns * rules.rows):
		return "超出布阵范围"
	return ""

## 检查兵种（含种族与实装状态）、格子类型、范围、重复占格和总价。
## 返回空字符串表示合法；其他字符串是展示给玩家的错误原因。空阵容是合法的。
func validate_formation(formation: Array, allowed_budget: int, team: int = 0) -> String:
	var occupied: Dictionary = {}
	var counts: Dictionary = {}
	for slot in formation:
		if not slot is Dictionary:
			return "未知兵种"
		var kind := Catalog.saved_unit_kind(slot.get("kind"))
		var kind_problem := kind_error(team, kind)
		if not kind_problem.is_empty():
			return kind_problem
		if not RecruitEvolution.valid_group(catalog[kind], slot):
			return "进化成员与原购买组不匹配"
		if Catalog.evolved_count(slot) > 0:
			var target_problem := kind_error(team, catalog[kind].evolution, true)
			if not target_problem.is_empty():return target_problem
		var owned := int(counts.get(kind, 0))
		var limit_error := Catalog.roster_limit_error(catalog[kind], owned)
		if not limit_error.is_empty():
			return limit_error
		counts[kind] = owned + 1
		var error := _cell_error(slot.get("cell", -1))
		if not error.is_empty():
			return error
		if occupied.has(int(slot.cell)):
			return "同一格不能重复放置"
		occupied[int(slot.cell)] = true
	if formation_cost(formation) > allowed_budget:
		return "矿物不足，请先移除其他单位"
	return ""

func _slot_index(team: int, cell: int) -> int:
	for i in range(formations[team].size()):
		if int(formations[team][i].cell) == cell:
			return i
	return -1

## 取消某格单位可退还的矿物：本轮新买未出场退全款，已出场过的不退。
func refund_value(team: int, cell: int) -> int:
	return int(refund_resources(team,cell).get("minerals",0))

func is_deployed(team: int, cell: int) -> bool:
	var index := _slot_index(team, cell)
	return index >= 0 and bool(formations[team][index].deployed)

func _editable(team: int) -> String:
	return "对局不可编辑" if team < 0 or team > 1 or finished else ""

func _log(team: int, action: Dictionary) -> void:
	action.tick = tick
	action.team = team
	journal.actions.append(action)

## 选择只对本局有效。后续势力配兵在出兵时读取，不改玩家兵营或场上单位。
func set_force_strategy(team: int, mode: String) -> String:
	var error := _editable(team)
	if not error.is_empty():return error
	if forces.is_empty():return "本局没有势力增援"
	if wave >= int(rules.wave_limit):return "最后一波已出兵"
	if not ForceStrategy.LABELS.has(mode):return "未知的势力策略"
	if force_modes[team] != mode:
		force_modes[team] = mode
		_log(team, {"type":"force_strategy", "mode":mode})
	return ""

func set_adept_tactic(team: int, tactic: String) -> String:
	var error := _editable(team)
	if not error.is_empty():return error
	if races[team] != "protoss":return "使徒战术只能由神族选择"
	if tactic not in ["retreat", "support"]:return "未知的使徒战术"
	if adept_tactics[team] != tactic:
		adept_tactics[team] = tactic
		_log(team, {"type":"adept_tactic", "tactic":tactic})
	return ""

## 所有购买入口按本局启用的资源报价，校验完成后一次性扣费。
func unit_price(kind: String) -> Dictionary:
	return economy.price(catalog[kind])

## 无限矿只影响我方的消费能力。真实余额照常结算收入和已付费用的退款。
func free_minerals(team: int) -> bool:
	return team == 0 and debug_unlimited_minerals

func wallet(team: int, actual: bool = false) -> Dictionary:
	var available := 2147483647 if not actual and free_minerals(team) else int(minerals[team])
	return economy.wallet(team, available)

func resource_error(price: Dictionary, available: Dictionary) -> String:
	for key in price:
		if int(price[key]) > int(available.get(key, 0)):
			return str({"minerals":"矿物","gas":"瓦斯","cores":"灵核"}.get(key,"资源")) + "不足"
	return ""

func change_wallet(team: int, price: Dictionary, direction: int) -> void:
	if direction > 0 or not free_minerals(team):
		minerals[team]+=int(price.get("minerals",0))*direction
	if economy.uses_gas():economy.gas[team]+=int(price.get("gas",0))*direction
	economy.cores[team]+=int(price.get("cores",0))*direction

func refund_resources(team: int, cell: int) -> Dictionary:
	var index := _slot_index(team,cell)
	if index<0:return economy.price()
	var slot: Dictionary = formations[team][index]
	if slot.deployed:return economy.price()
	var price := unit_price(slot.kind)
	if slot.get("free_minerals",false):price.minerals = 0
	for amount in slot.get("pending_evolutions", {}).values():
		price.minerals += int(amount)
	return price

func pending_evolution_fee(team: int, cell: int, member: int, missing: int = 0) -> int:
	var index := _slot_index(team, cell)
	if index < 0:return missing
	return int(formations[team][index].get("pending_evolutions", {}).get(member, missing))

func _group_price(slot: Dictionary) -> Dictionary:
	var price := unit_price(slot.kind)
	price.minerals = Catalog.group_minerals(catalog, slot)
	return price

func evolution_cost(kind: String) -> Dictionary:
	var stats: Dictionary = catalog.get(kind,{})
	if not catalog.has(stats.get("evolution","")) or int(stats.get("evolution_cost",0)) <= 0:return {}
	return economy.price({"cost":stats.evolution_cost})

func evolve_recruit(team: int, cell: int, member: int = 0) -> String:
	return evolve_members(team, [{"cell":cell, "member":member}])

## 只改变下一波的出战形态。整批成员、费用和新体型的落点都通过校验后一次提交。
func evolve_members(team: int, selected: Array) -> String:
	return _change_evolution(team, selected, false)

func cancel_evolution(team: int, selected: Array) -> String:
	return _change_evolution(team, selected, true)

func _change_evolution(team: int, selected: Array, undo: bool) -> String:
	var error := _editable(team)
	if not error.is_empty():return error
	var plan := RecruitEvolution.plan(self, team, selected, undo)
	if not plan.error.is_empty():return plan.error
	change_wallet(team, plan.price, 1 if undo else -1)
	for slot in formations[team]:
		if plan.updates.has(slot.cell):
			slot.merge(plan.updates[slot.cell], true)
	_log(team, {"type":"cancel_evolution" if undo else "evolve_members","members":plan.members})
	return ""

func recruit_limit_error(team: int, kind: String) -> String:
	var stats: Dictionary = catalog[kind]
	if int(stats.get("roster_limit", 0)) <= 0:
		return ""
	var owned := 0
	for slot in formations[team]:
		if slot.kind == kind:
			owned += 1
	return Catalog.roster_limit_error(stats, owned)

func _purchase_error(team: int, kind: String, cell: int) -> String:
	var error := _editable(team)
	if error.is_empty():
		error = kind_error(team, kind)
	if error.is_empty():
		error = _cell_error(cell)
	if error.is_empty() and _slot_index(team, cell) >= 0:
		error = "该格已有单位"
	if error.is_empty():
		error = recruit_limit_error(team, kind)
	if error.is_empty():
		error = resource_error(unit_price(kind),wallet(team))
	return error

func _commit_buy(team: int, kind: String, cell: int) -> void:
	change_wallet(team,unit_price(kind),-1)
	var slot := {"kind":kind,"cell":cell,"deployed":false}
	if free_minerals(team):slot.free_minerals = true
	formations[team].append(slot)
	_log(team, {"type":"buy","kind":kind,"cell":cell})

## 格阵管理与电脑指定格位购买。
func buy(team: int, kind: String, cell: int) -> String:
	var error := _purchase_error(team,kind,cell)
	if error.is_empty():
		_commit_buy(team,kind,cell)
	return error

## 招募面板的 cell 只标识购买组。先给整组找齐空位，再扣款并记录实际坐标。
func recruit(team: int, kind: String, cell: int) -> String:
	var error := _purchase_error(team,kind,cell)
	if not error.is_empty():return error
	var existing := deployment_members(team)
	var recruits := _formation_members([{"kind":kind,"cell":cell}])
	var members := existing + recruits
	var bounds := deployment_bounds()
	var plan := FormationLayout.scatter_placements(members,recruits,bounds.get_center(),bounds,true)
	if not str(plan.error).is_empty():return "部署区没有足够空位容纳这一组，请先调整队形。"

	# 旧格阵的坐标取决于已用列。先固定这些成员，避免新增一列时移动旧阵容。
	var implicit_cells := {}
	for slot in formations[team]:
		if not slot.has("member_positions"):implicit_cells[int(slot.cell)]=true
	if not implicit_cells.is_empty():
		var anchors := []
		for unit in existing:
			if implicit_cells.has(int(unit.cell)):
				anchors.append({"cell":unit.cell,"member":unit.member,"position":[unit.position.x,unit.position.y]})
		error = arrange_members(team,anchors)
		if not error.is_empty():return error
	_commit_buy(team,kind,cell)
	_write_member_positions(team,members,plan.placements,"arrange_members")
	return ""

## 取消某格单位：只影响之后的波次，战场上已有的单位不受影响。
func sell(team: int, cell: int) -> String:
	var error := _editable(team)
	var index := _slot_index(team, cell)
	if error.is_empty() and index < 0:
		error = "该格没有单位"
	if error.is_empty():
		change_wallet(team,refund_resources(team,cell),1)
		formations[team].remove_at(index)
		_log(team, {"type":"sell","cell":cell})
	return error

## 移动或交换两格单位；免费，并保留各自的出场状态。
func move(team: int, from_cell: int, to_cell: int) -> String:
	var error := _editable(team)
	if error.is_empty():
		error = _cell_error(to_cell)
	if error.is_empty() and _slot_index(team, from_cell) < 0:
		error = "来源格没有单位"
	if error.is_empty():
		for slot in formations[team]:
			if int(slot.cell) == from_cell:
				slot.cell = to_cell
			elif int(slot.cell) == to_cell:
				slot.cell = from_cell
		_log(team, {"type":"move","from":from_cell,"to":to_cell})
	return error

## 部署范围包含旧组中心区与组内展开留白，坐标相对我方出兵中心。
func deployment_bounds() -> Rect2:
	var layout: Dictionary = rules.layout
	var margin := 1.0
	for kind in catalog:
		var stats: Dictionary = catalog[kind]
		if not Catalog.is_ready(stats):continue
		var count := maxi(1,int(stats.get("spawn_count",1)))
		var columns := ceili(sqrt(float(count)))
		var rows := ceili(float(count)/columns)
		var body: Array = stats.get("size",[1.0,1.0])
		var diameter := maxf(float(stats.collision_radius)*2.0,maxf(float(body[0]),float(body[1])))
		margin=maxf(margin,float(maxi(columns,rows)-1)*0.5*(diameter+0.1)+diameter*0.5)
	margin=ceil(margin)
	var size := Vector2(float(layout.spawn_width),float(layout.spawn_height))+Vector2.ONE*margin*2.0
	var requested := Rect2(-size*0.5,size)
	var origin := Vector2(float(layout.spawn_x),float(layout.spawn_y))
	var field: Dictionary = layout.bounds
	var minimum := Vector2(float(field.left),float(field.top))-origin
	var maximum := Vector2(minf(float(field.right),float(rules.world_width)*0.5),float(field.bottom))-origin
	return requested.intersection(Rect2(minimum,maximum-minimum))

## 只读展开购买组，旧格位的默认位置与 _spawn_wave 一致，不改变价格、数量或出场标记。
func deployment_members(team: int) -> Array:
	if team<0 or team>1:return []
	return _formation_members(formations[team])

func _formation_members(formation: Array) -> Array:
	var result: Array = []
	var layout: Dictionary = rules.layout
	var origin := Vector2(float(layout.spawn_x),float(layout.spawn_y))
	var span := FormationLayout.occupied_columns(formation, int(rules.columns))
	for slot in formation:
		var positions := FormationLayout.spawn_positions(slot, catalog[slot.kind], rules, span)
		for member in range(positions.size()):
			var kind := Catalog.member_kind(slot, member)
			var stats: Dictionary = catalog[kind]
			var body: Array = stats.get("size",[1.0,1.0])
			var radius := maxf(float(stats.collision_radius), maxf(float(body[0]), float(body[1])) * 0.5)
			result.append({"cell":int(slot.cell),"member":member,"kind":kind,"position":positions[member]-origin,
				"radius":radius,"layer":str(stats.get("layer","ground")),
				"massive":definitions[kind].has_tag("massive")})
	return result

## 免费重排已有成员；全部合法才写入，不通过购买/出售，不改其他组或当前战场部队。
func arrange_members(team: int, placements: Array) -> String:
	var error := _editable(team)
	if not error.is_empty():return error
	if placements.is_empty():return ""
	var members := deployment_members(team)
	error=FormationLayout.placement_error(members,placements,deployment_bounds())
	if not error.is_empty():return error
	_write_member_positions(team,members,placements,"arrange_members")
	return ""

## 只在开局恢复已保存的完整购买组；旧格阵的重叠不应导致合法存档被整份丢弃。
## 与拖动排布分开记录，重放也走相同入口；战斗开始后不能借此绕过碰撞校验。
func restore_deployment(team: int, placements: Array) -> String:
	var error := _editable(team)
	if not error.is_empty():return error
	if tick!=0 or wave!=0:return "只能在开局恢复排布"
	if placements.is_empty():return ""
	var members := deployment_members(team)
	error=FormationLayout.placement_error(members,placements,deployment_bounds(),false)
	if not error.is_empty():return error
	var supplied: Dictionary = {}
	for placement in placements:
		var cell := int(placement.cell)
		supplied[cell]=int(supplied.get(cell,0))+1
	for slot in formations[team]:
		var cell := int(slot.cell)
		if supplied.has(cell) and int(supplied[cell])!=maxi(1,int(catalog[slot.kind].get("spawn_count",1))):
			return "保存的排布缺少组内成员"
	_write_member_positions(team,members,placements,"restore_deployment")
	return ""

## 调用方已完成整份校验；一次写入，不改变组的归属、费用或出场状态。
func _write_member_positions(team: int, members: Array, placements: Array, action_type: String) -> void:
	var updates: Dictionary = {}
	for slot in formations[team]:updates[int(slot.cell)]=[]
	# 冻结所有现有成员当前位置：后续购买改变格阵中心列时，不会挪动已排好的部队。
	# 未选成员只写入当前位置，不发生移动；全组保存便于退款与存档仍按原购买组管理。
	for unit in members:
		updates[int(unit.cell)].append([float(unit.position.x),float(unit.position.y)])
	var normalized: Array = []
	for placement in placements:
		var point := [float(placement.position[0]),float(placement.position[1])]
		updates[int(placement.cell)][int(placement.member)]=point
		normalized.append({"cell":int(placement.cell),"member":int(placement.member),"position":point.duplicate()})
	for slot in formations[team]:
		if updates.has(int(slot.cell)):slot.member_positions=updates[int(slot.cell)]
	_log(team,{"type":action_type,"placements":normalized})

## 电脑可将购买原组和进化合成一笔订单。与玩家载入预设共用计价和校验。
func buy_group(team: int, order: Dictionary) -> String:
	if not order.has("member_kinds"):
		return buy(team, order.kind, order.cell)
	var error := _editable(team)
	if not error.is_empty():return error
	return submit_formation(team, formations[team] + [order])

## 便捷入口：把兵营改成指定阵容。按格比较，同格同兵种保留，其余先卖后买；
## 只有整份合法且矿物足够才执行，否则原兵营不变。UI 移动单位请用 move() 以保留出场状态。
func submit_formation(team: int, formation: Array) -> String:
	var error := _editable(team)
	if error.is_empty():
		error = validate_formation(formation, 2147483647, team)
	if not error.is_empty():
		return error
	var wanted: Dictionary = {}
	for slot in formation:
		var group := {"kind":Catalog.saved_unit_kind(slot.kind), "cell":int(slot.cell)}
		if slot.has("member_kinds"):group.member_kinds = slot.member_kinds
		wanted[group.cell] = group
	var sells: Array = []
	var available: Dictionary = wallet(team)
	for slot in formations[team]:
		if wanted.get(int(slot.cell), {}).get("kind") != slot.kind:
			sells.append(int(slot.cell))
			var refund := refund_resources(team,int(slot.cell))
			for key in available:available[key]+=int(refund[key])
	var buys: Array = []
	var evolutions: Array = []
	var cost := economy.price()
	for cell in wanted:
		var group: Dictionary = wanted[cell]
		var index := _slot_index(team, cell)
		if index >= 0 and formations[team][index].kind == group.kind:
			if group.has("member_kinds") and group.member_kinds != formations[team][index].get("member_kinds", []):
				return "请在现有部队中选择成员进化"
			continue
		buys.append(group)
		var price := _group_price(group)
		for key in cost:cost[key]+=int(price[key])
		var selected := []
		for member in range(group.get("member_kinds", []).size()):
			if group.member_kinds[member] != group.kind:
				selected.append({"cell":cell, "member":member})
		if not selected.is_empty():evolutions.append(selected)
	var budget_error := resource_error(cost,available)
	if not budget_error.is_empty():return budget_error
	# 仅新买的组会进化。若新体型无法放入，恢复整笔交易前的营位、余额与战报。
	var before: Array = formations[team].duplicate()
	var balance := wallet(team, true)
	var action_count: int = journal.actions.size()
	for cell in sells:
		sell(team, cell)
	for group in buys:
		_commit_buy(team, group.kind, group.cell)
	for selected in evolutions:
		error = evolve_members(team, selected)
		if not error.is_empty():
			formations[team].assign(before)
			minerals[team] = balance.minerals
			if economy.uses_gas():economy.gas[team] = balance.gas
			economy.cores[team] = balance.cores
			journal.actions.resize(action_count)
			return error
	return ""

func debug_set_minerals(enabled: bool) -> void:
	if finished or debug_unlimited_minerals == enabled:return
	debug_unlimited_minerals = enabled
	_log(0, {"type":"debug_minerals","enabled":enabled})

## 单独试用未编入常规增援的势力兵，不触发波次、经济或兵营出场结算。
func debug_firebike() -> String:
	return _debug_expedition("expedition_firebike","debug_firebike",3.2)

func debug_breaker() -> String:
	return _debug_expedition("expedition_breaker","debug_breaker",-3.5)

func debug_medic() -> String:
	return _debug_expedition("expedition_medic","debug_medic",-2.25)

func debug_flak() -> String:
	return _debug_expedition("expedition_flak","debug_flak",-5.2)

func debug_star() -> String:
	return _debug_expedition("expedition_star","debug_star",-6.5)

func debug_transport() -> String:
	return _debug_expedition("expedition_transport","debug_transport",-1.5)

func _debug_expedition(kind: String, action: String, offset_x: float) -> String:
	if finished or forces.is_empty() or forces[0] != "expedition":
		return "本局无法派出远征军增援"
	return _debug_force_unit(kind, action, offset_x, "expedition")

func debug_mudbeast() -> String:
	if finished or not rules.get("frontier", false):
		return "本局无法派出蚀泥兽"
	return _debug_force_unit("assimilator_mudbeast", "debug_mudbeast", 4.0, "assimilator")

func debug_infector() -> String:
	if finished or not rules.get("frontier", false):
		return "本局无法派出感染者"
	return _debug_force_unit("assimilator_infector", "debug_infector", 2.0, "assimilator")

func debug_mudtongue() -> String:
	if finished or not rules.get("frontier", false):
		return "本局无法派出泥中舌"
	return _debug_force_unit("assimilator_mudtongue", "debug_mudtongue", 2.1, "assimilator")

func debug_mother() -> String:
	if finished or not rules.get("frontier", false):
		return "本局无法派出同化之母"
	return _debug_force_unit("assimilator_mother", "debug_mother", -2.25, "assimilator")

func debug_bomb_rat() -> String:
	if finished or not rules.get("frontier", false):
		return "本局无法派出爆鼠"
	return _debug_force_unit("assimilator_bomb_rat", "debug_bomb_rat", -4.4, "assimilator")

func debug_coroner() -> String:
	if finished or not rules.get("frontier", false):
		return "本局无法派出验尸官"
	return _debug_force_unit("assimilator_coroner", "debug_coroner", -4.25, "assimilator")

func debug_sprayer() -> String:
	if finished or not rules.get("frontier", false):
		return "本局无法派出喷泥管虫"
	return _debug_force_unit("assimilator_sprayer", "debug_sprayer", 0.0, "assimilator")

func _debug_force_unit(kind: String, action: String, offset_x: float, force_id: String) -> String:
	var radius: float = definitions[kind].collision_radius
	var origin := layout_pos(0, "force") + Vector2(offset_x, 0)
	# 在同一高度层由中央向两侧找空位，暂停连点也不会重叠。
	for i in range(21):
		var slot := ceili(i * 0.5) * (1 if i % 2 == 0 else -1)
		var point := origin + Vector2(0, slot * (2.0 * radius + 0.1))
		if point != clamp_to_field(point):
			continue
		var free := true
		for other in units:
			if definitions[other.kind].layer == definitions[kind].layer and point.distance_to(other.pos) < radius + body_radius(other):
				free = false
				break
		if free:
			var unit := spawn_unit(0, kind, point)
			unit.force_id = force_id
			if action == "debug_transport":
				airlift.preload_wave(self, 0, 0)
			elif action in ["debug_breaker","debug_medic","debug_flak"]:
				# 先派飞机再派乘员时，只尝试预装本次新派的单位。
				airlift.preload_wave(self, 0, unit.id)
			_build_buckets()
			_log(0, {"type":action})
			events = []
			return ""
	return "集结点已满，请等部队离开后再试"

func debug_clear_units() -> Array:
	if finished:return []
	_log(0, {"type":"debug_clear"})
	return DebugBattle.clear_units(self)

func debug_restore_structures() -> void:
	if finished:return
	_log(0, {"type":"debug_restore"})
	DebugBattle.restore_structures(self)
	events = []

## 重放战报中的一个操作；返回值与原操作相同。
func apply_action(action: Dictionary, legacy_evolution_refund: bool = false) -> String:
	match str(action.get("type", "")):
		"debug_transport":
			return debug_transport()
		"debug_firebike":
			return debug_firebike()
		"debug_breaker":
			return debug_breaker()
		"debug_medic":
			return debug_medic()
		"debug_flak":
			return debug_flak()
		"debug_star":
			return debug_star()
		"debug_mudbeast":
			return debug_mudbeast()
		"debug_infector":
			return debug_infector()
		"debug_mudtongue":
			return debug_mudtongue()
		"debug_mother":
			return debug_mother()
		"debug_bomb_rat":
			return debug_bomb_rat()
		"debug_coroner":
			return debug_coroner()
		"debug_sprayer":
			return debug_sprayer()
		"debug_spawn":
			return "调试出兵无效" if debug_spawn(int(action.get("team", -2))).is_empty() else ""
		"force_strategy":
			return set_force_strategy(int(action.get("team",-1)), str(action.get("mode","")))
		"adept_tactic":
			return set_adept_tactic(int(action.get("team",-1)), str(action.get("tactic","")))
		"buy":
			return buy(int(action.team), Catalog.saved_unit_kind(action.kind), int(action.cell))
		"evolve_recruit":
			return evolve_recruit(int(action.get("team",-1)),int(action.get("cell",-1)),int(action.get("member",0)))
		"evolve_members":
			if not action.get("members") is Array:return "进化成员无效"
			return evolve_members(int(action.get("team",-1)),action.members)
		"cancel_evolution":
			if not action.get("members") is Array:return "进化成员无效"
			return cancel_evolution(int(action.get("team",-1)),action.members)
		"sell":
			var team := int(action.team)
			var cell := int(action.cell)
			if not legacy_evolution_refund or not _editable(team).is_empty() or not is_deployed(team,cell):
				return sell(team,cell)
			# 旧战报曾在出售已出场组时返还待出场的进化费，仅重放旧动作时兼容。
			var pending: Dictionary = formations[team][_slot_index(team,cell)].get("pending_evolutions", {})
			var error := sell(team,cell)
			if error.is_empty():
				for amount in pending.values():minerals[team]+=int(amount)
			return error
		"move":
			return move(int(action.team), int(action.from), int(action.to))
		"arrange_members":
			if not action.get("placements") is Array:return "排布数据无效"
			return arrange_members(int(action.get("team",-1)),action.placements)
		"restore_deployment":
			if not action.get("placements") is Array:return "排布数据无效"
			return restore_deployment(int(action.get("team",-1)),action.placements)
		"upgrade_tower":
			return upgrade_tower(int(action.get("team", -1)))
		"build_tower":
			if not action.has("position"):return build_tower(int(action.team))
			var position = action.position
			if not position is Array or position.size()!=2:return "建造位置无效"
			for coordinate in position:
				if not (coordinate is int or coordinate is float):return "建造位置无效"
			return build_tower(int(action.team),Vector2(float(position[0]),float(position[1])))
		"gasworks" when economy.uses_gas():
			return economy.set_gasworks(self,int(action.team),int(action.count))
		"exchange_gas" when economy.uses_gas():
			return economy.exchange_gas(self,int(action.team))
		"debug_minerals":
			if finished or not action.get("enabled") is bool:return "调试开关无效"
			debug_set_minerals(action.enabled)
			return ""
		"debug_clear":
			if finished:return "对局已结束"
			debug_clear_units()
			return ""
		"debug_restore":
			if finished:return "对局已结束"
			debug_restore_structures()
			return ""
	return "未知操作"

## 某方当前在场、能造成伤害的部队数量（不含结构体与治疗等无攻击单位）。
func combat_units(team: int) -> int:
	var count := airlift.combat_count(self,team)
	for unit in units:
		if unit.team != team or bool(catalog[unit.kind].get("structure", false)):
			continue
		if float(catalog[unit.kind].damage)>0.0 or skill_system.contributes_damage(unit):
			count += 1
	if count==0:
		# 暂时被控制的战士有机会归队，已经产下的卵也会继续孵化。
		for link in neural_links.values():
			if link.active and link.team == team:
				var captive = unit_instances.get(link.target_id)
				if captive != null and (captive.definition.primary_weapon.damage > 0 or skill_system.contributes_damage(captive.state)):
					return 1
		for request in spawn_queue:
			if request.team == team and request.has("hatch_tick"):return 1
		for field in support_fields:
			if field.type=="bomb" and field.team==team:return 1
		for pulse in gamma_waves:
			if pulse.team == team:return 1
		for area in skill_areas:
			if int(area.team)==team and AreaService.contributes_damage(self,area):return 1
		for enemy in units:
			for dot in enemy.get("dots",[]):
				if int(dot.team)==team and tick<int(dot.until_tick):return 1
	return count

## 创建一个在战场上活动的单位：id 是唯一编号，pos 是位置，prev 用于画面插值。
## hp 是当前生命，cooldown 是距离下次攻击还要等几秒，born 是出生时的 tick。
func spawn_unit(team: int, kind: String, pos: Vector2) -> Dictionary:
	# 也支持调试工具在开局后注入新兵种。
	if not definitions.has(kind):
		definitions[kind] = Catalog.UnitDefinition.new(kind, catalog[kind], rules)
		catalog[kind] = definitions[kind].to_data()
	var instance = Unit.new(definitions[kind], next_id, team, pos, tick)
	var unit: Dictionary = instance.state
	unit.wave_id = wave + _extra_waves
	if kind == "adept":
		unit.adept_tactic = adept_tactics[team]
	unit_instances[next_id] = instance
	skill_system.attach(self,unit)
	next_id += 1
	units.append(unit)
	if definitions[kind].skills.has("assimilation_factory"):assimilation.escort(self,unit)
	return unit

func unit_model(unit: Dictionary) -> Unit:
	return unit_instances.get(int(unit.id))

func has_tag(unit: Dictionary, tag: String) -> bool:
	return definitions[unit.kind].has_tag(tag)

func is_stunned(unit: Dictionary) -> bool:
	return tick < int(unit.get("stun_until_tick", 0))

func is_interfered(unit: Dictionary) -> bool:
	if tick < int(unit.get("interference_until_tick", 0)) or is_stunned(unit):
		return true
	# 拦截机是航母的武器，母舰被干扰期间不能继续发射；独立召唤物照常行动。
	if unit.get("owner_dependent", false):
		var carrier: Dictionary = by_id.get(unit.get("owner_id", 0), {})
		return tick < int(carrier.get("interference_until_tick", 0))
	return false

## 虫族完成埋地后持续隐形，寡妇雷在实弹发射到下次就绪之间显形。其他来源独立生效。
func is_cloaked(unit: Dictionary) -> bool:
	# 直接查当前泥面，覆盖刚进入、过期、融化和被干扰时跳过行动的情况。
	if unit.has("sludge_exposed_until_tick"):
		return tick >= int(unit.sludge_exposed_until_tick) and sludge.contains(unit.team, unit.pos)
	if bool(unit.get("cloaked",false)) or tick < int(unit.get("cloak_field_until_tick",0)):
		return true
	# 已发射的弹体和技能快照只携带发射时的 cloaked，不依赖发射者是否仍在场。
	if unit.get("burrowed", false):
		return definitions[unit.kind].burrow_cloak
	return unit.get("siege_state", "") == "deployed" and (definitions[unit.kind].burrow_cloak or DeploymentSkill.cloaked_when_ready(unit))

## 本队总能看见友军。隐形阻止敌人直接选中，已经发出的攻击和范围命中独立结算。
func is_visible_to(team: int, target: Dictionary) -> bool:
	if int(target.team) == team or not is_cloaked(target):
		return true
	if tick < int(target.get("revealed_until_tick", 0)) or tick < int(target.get("scan_revealed_until_tick", 0)):
		return true
	if RadarScan.covers(self, team, target.pos):
		return true
	# 原图要塞本体与防御建筑各自提供侦测，此处随合并防御层永久损毁而缩小。
	var base_radius: float = rules.base_defense_detection_range if base_has_defense(team) else rules.base_detection_range
	if base_pos(team).distance_squared_to(target.pos) <= base_radius * base_radius:
		return true
	for id in detectors[team]:
		var detector: Dictionary = detectors[team][id]
		var observer: Dictionary = detector.unit
		if observer.hp > 0 and observer.pos.distance_squared_to(target.pos) <= float(detector.radius) ** 2:
			return true
	return false

func reveal_unit(unit: Dictionary, seconds: float) -> void:
	if seconds > 0.0:
		var until := tick + ceili(seconds * float(rules.tick_rate))
		unit.revealed_until_tick = maxi(int(unit.get("revealed_until_tick", 0)), until)

func can_spend_energy(unit: Dictionary, amount: float) -> bool:
	var instance = unit_model(unit)
	return instance != null and instance.can_spend_energy(amount)

func spend_energy(unit: Dictionary, amount: float) -> bool:
	var instance = unit_model(unit)
	return instance != null and instance.spend_energy(amount, tick)

func _prune_unit_instances() -> void:
	var living: Dictionary = {}
	for unit in units: living[unit.id] = true
	for id in unit_instances.keys():
		if not living.has(id) and not airlift.off_map.has(id): unit_instances.erase(id)

## 只提交本次出场的阵营。普通波和调试增援共用进化、布阵和首次出场退款规则。
func _deploy_roster(team: int) -> int:
	var roster: Array = []
	for slot in formations[team]:
		slot.deployed = true
		slot.erase("pending_evolutions")
		var deployed_slot := {"kind":slot.kind,"cell":slot.cell}
		if slot.has("member_kinds"):deployed_slot.member_kinds=slot.member_kinds.duplicate()
		if slot.kind == "adept":deployed_slot.adept_tactic = adept_tactics[team]
		if slot.has("member_positions"):deployed_slot.member_positions=slot.member_positions.duplicate(true)
		roster.append(deployed_slot)
	var first_id := next_id
	var count := _spawn_roster(team, roster)
	if not forces.is_empty():
		count += Frontier.deploy(self, team)
		airlift.preload_wave(self, team, first_id)
	return count

func _spawn_roster(team: int, roster: Array) -> int:
	last_formations[team] = roster
	var span := FormationLayout.occupied_columns(roster, int(rules.columns))
	var count := 0
	for slot in roster:
		var positions := FormationLayout.spawn_positions(slot, catalog[slot.kind], rules, span)
		for member in range(positions.size()):
			spawn_unit(team,Catalog.member_kind(slot,member),mirror_point(team,positions[member]))
		count += positions.size()
	return count

## 新模式调试出兵也附带势力兵，空兵营只出势力兵。旧战报仍临时派遣起手兵。
## -1 为双方，0 为我方，1 为敌方。
## 不推进时间、正常波次、首战揭示或经济结算，暂停时也立即刷新单位索引。
func debug_spawn(team: int) -> Array:
	if finished or team < -1 or team > 1:
		return []
	var temporary := {}
	for side in range(2):
		if forces.is_empty() and (team == -1 or team == side) and formations[side].is_empty():
			var config: Dictionary = Catalog.races()[races[side]].ai
			var kind: String = config.get("opener",config.front)
			if not kind_error(side, kind).is_empty():return []
			temporary[side] = {"kind":kind, "cell":int(rules.rows / 2) * int(rules.columns)}
	_extra_waves += 1
	var counts := [0, 0]
	for side in range(2):
		if team != -1 and team != side:continue
		counts[side] = _spawn_roster(side,[temporary[side]]) if temporary.has(side) else _deploy_roster(side)
	_build_buckets()
	_log(team, {"type":"debug_spawn"})
	events = [{"type":"debug_spawn","team":team,"counts":counts,"temporary":temporary.keys()}]
	return events

## 双方定时出场，不清空已有的残兵。
func _spawn_wave() -> void:
	wave += 1
	next_wave_tick = tick + wave_ticks()
	if wave >= int(rules.wave_limit):
		final_wave_tick = tick
	economy.begin_wave(self)
	for team in range(2):
		_deploy_roster(team)
	journal.waves.append({"tick":tick,"wave":wave,"minerals":minerals.duplicate(),"formations":last_formations.duplicate(true),"economy":economy.ledger()})
	if not forces.is_empty():
		journal.waves.back()["forces"] = forces.duplicate()
		journal.waves.back()["force_modes"] = force_modes.duplicate()
	events.append({"type":"wave","wave":wave})

## rules.layout 使用我方坐标，参考图采用绕场地中心旋转180度的点对称。
func mirror_x(team: int, x: float) -> float:
	return x if team == 0 else float(rules.world_width) - x

func mirror_point(team: int, point: Vector2) -> Vector2:
	if team==0: return point
	return Vector2(float(rules.world_width)-point.x,float(rules.world_height)-point.y if bool(rules.layout.get("point_symmetry",true)) else point.y)

func layout_pos(team: int, slot: String) -> Vector2:
	return mirror_point(team,Vector2(float(rules.layout[slot+"_x"]),float(rules.layout[slot+"_y"])))

func base_pos(team: int) -> Vector2:
	return layout_pos(team,"base")

## 点位不再共线：部队先穿越中央交战区，再经过敌方宝库，最后推进基地。
## 仅改变无锁定目标时的行军方向；发现/锁定/攻击范围仍由原战斗框架处理。
func march_goal(unit: Dictionary) -> Vector2:
	var enemy := 1-int(unit.team)
	if is_structure(unit): return base_pos(enemy)
	var route: Array = [economy.center_pos(),layout_pos(enemy,"treasury"),base_pos(enemy)]
	var stage: int = int(unit.get("march_stage",0))
	var sign_x := 1.0 if int(unit.team)==0 else -1.0
	while stage<route.size()-1:
		var waypoint: Vector2 = route[stage]
		if unit.pos.distance_to(waypoint)>2.0 and (unit.pos.x-waypoint.x)*sign_x<0: break
		stage += 1
	unit.march_stage = stage
	return route[stage]

func base_max_hp(team: int) -> float:
	return float(rules.base_hp) + (float(catalog.gate_tower.hp) if bool(base_defenses[team].active) else 0.0)

func base_has_defense(team: int) -> bool:
	return bool(base_defenses[team].active) and float(bases[team]) > float(rules.base_hp)

func base_extra_hp(team: int) -> float:
	return maxf(0.0, float(bases[team]) - float(rules.base_hp)) if base_has_defense(team) else 0.0

func clamp_to_field(point: Vector2) -> Vector2:
	var bounds: Dictionary = rules.layout.bounds
	return Vector2(clampf(point.x, float(bounds.left), float(bounds.right)), clampf(point.y, float(bounds.top), float(bounds.bottom)))

func place_sludge(team: int, point: Vector2) -> void:
	if point == clamp_to_field(point):
		sludge_cells[Vector2i(point.floor())] = team

## 按落点所在格清除正方形地表，不受圆形伤害区的边角裁剪。
func melt_sludge(point: Vector2, size: int) -> void:
	sludge.melt(point, size, tick)

## 将战场按 4×4 格分区，给每个区域记录附近单位，减少寻敌时的遍历。
func _build_buckets() -> void:
	max_body_radius = 0.5
	buckets.clear()
	team_buckets = [{}, {}]
	high_threat_buckets = [{}, {}]
	fine_buckets.clear()
	by_id.clear()
	for unit in units:
		max_body_radius = maxf(max_body_radius,body_radius(unit))
		by_id[unit.id] = unit
		var key := Vector2i(floori(unit.pos.x / BUCKET), floori(unit.pos.y / BUCKET))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(unit)
		var side: Dictionary = team_buckets[int(unit.team)]
		if not side.has(key):
			side[key] = []
		side[key].append(unit)
		if unit.get("draw_fire",false):
			var threats: Dictionary = high_threat_buckets[int(unit.team)]
			if not threats.has(key):threats[key]=[]
			threats[key].append(unit)
		var fine := Vector2i(floori(unit.pos.x / FINE), floori(unit.pos.y / FINE))
		if not fine_buckets.has(fine):
			fine_buckets[fine] = []
		fine_buckets[fine].append(unit)

## 只检查圆形范围覆盖到的空间桶，再用距离过滤，返回真正位于半径内的单位。
## 这里不区分敌我，调用处负责筛选阵营。距离平方比较可以省去开平方。
func _nearby(pos: Vector2, radius: float) -> Array:
	var found: Array = []
	for x in range(floori((pos.x - radius) / BUCKET), floori((pos.x + radius) / BUCKET) + 1):
		for y in range(floori((pos.y - radius) / BUCKET), floori((pos.y + radius) / BUCKET) + 1):
			var bucket = buckets.get(Vector2i(x,y))
			if bucket == null:
				continue
			for unit in bucket:
				if pos.distance_squared_to(unit.pos) <= radius * radius:
					found.append(unit)
	return found

## 按两者体积之和检查局部分离，仅在接触距离内产生避让。
func body_radius(unit: Dictionary) -> float:
	return definitions[unit.kind].collision_radius

## 行军与停步整理队形共用局部分离；只观察步初位置，避免处理顺序影响结果。
func _separation(unit: Dictionary) -> Vector2:
	var separation := Vector2.ZERO
	for other in _neighbors(unit.pos,body_radius(unit)+max_body_radius):
		if other.id == unit.id or catalog[other.kind].get("layer","ground") != catalog[unit.kind].get("layer","ground"):
			continue
		if str(catalog[unit.kind].get("layer","ground")) == "ground":
			if GroundContact.can_pass(self, unit, other):
				continue
			var massive := has_tag(unit,"massive")
			var other_massive := has_tag(other,"massive")
			var other_fixed := is_structure(other)
			if GroundContact.passes_under(unit.kind, massive, is_structure(unit), other.kind, other_massive, other_fixed):
				continue
			# 巨型依靠占位结算挤开移动路线上的普通单位，不受其软分离力反推。
			if massive and not other_massive and not other_fixed and unit.kind != "colossus":
				continue
		var offset: Vector2 = unit.pos-other.pos
		var contact: float = body_radius(unit)+body_radius(other)
		var distance: float = offset.length()
		if distance >= contact:continue
		if definitions[unit.kind].layer == "air" and not AirContact.can_collide(self, unit, other):
			continue
		# 完全重叠也能分开；用稳定 ID 决定上下方向，左右镜像局仍保持对称。
		var direction := Vector2(0,1 if int(unit.id)>int(other.id) else -1) if distance<0.00001 else offset/distance
		separation += direction*(contact-distance)/contact
	return separation

func _neighbors(pos: Vector2, radius: float = FINE) -> Array:
	var found: Array = []
	var fx := floori(pos.x / FINE)
	var fy := floori(pos.y / FINE)
	var cells := ceili(radius/FINE)
	for x in range(fx - cells, fx + cells + 1):
		for y in range(fy - cells, fy + cells + 1):
			var bucket = fine_buckets.get(Vector2i(x, y))
			if bucket == null:
				continue
			for unit in bucket:
				if pos.distance_squared_to(unit.pos) <= radius * radius:
					found.append(unit)
	return found

## 当前开火用的武器数据：防卫模式与多武器单位会合并出专用数据，其他单位就是兵种本身。
func _weapon_stats(unit: Dictionary) -> Dictionary:
	return ZergSupportEffects.weapon(self,unit,skill_system.weapon(self,unit))

## 显式启用的武器按两个碰撞圆边缘量射程；零间距武器只留浮点误差容差。
func attack_reach(unit: Dictionary, target: Dictionary, weapon: Dictionary) -> float:
	var reach: float = float(weapon.range)
	if bool(weapon.get("range_from_edge",false)):
		if not target.is_empty() and weapon.has("footprint_half_size"):
			return RadialAttack.footprint_reach(self, unit, target, weapon.footprint_half_size, target.pos - unit.pos)
		reach+=body_radius(unit)
		if not target.is_empty():reach+=body_radius(target)
		if float(weapon.range) == 0.0:reach+=0.0001
	return reach

func _search_stats(unit: Dictionary) -> Dictionary:
	return skill_system.search(self,unit)

## 护甲规则：攻击力 + 对应护甲类型的穿甲加成（bonus.light / bonus.heavy）。
## 无甲（none）与特殊甲（special）不吃任何加成。返回扣护盾/护甲之前的原始伤害。
func raw_damage(weapon: Dictionary, victim_kind: String) -> float:
	var raw := float(weapon.damage)
	var armor_type: String = str(catalog[victim_kind].get("armor_type", "none"))
	if armor_type == "light" or armor_type == "heavy":
		var bonus = weapon.get("bonus")
		if bonus != null:
			raw += float(bonus.get(armor_type, 0))
	for tag in weapon.get("bonus_tags", {}):
		if definitions[victim_kind].has_tag(str(tag)):
			raw += float(weapon.bonus_tags[tag])
	return raw

## 不考虑护盾剩余量的单发预估伤害：有护盾时按原始伤害，否则减去护甲点数，至少 min_damage。
## 用于统计、事件与电脑/多武器的选择；真正扣血在 step() 末尾经 Shield.absorb 结算。
func expected_damage(weapon: Dictionary, victim: Dictionary) -> float:
	var raw := raw_damage(weapon, victim.kind)
	if raw <= 0.0:
		return 0.0
	if WeaponDefinition.ignores_armor(weapon): return raw
	if float(victim.get("shield", 0.0)) > 0.0:
		return maxf(raw - (float(catalog[victim.kind].get("shield_armor", 0))+skill_system.shield_armor_bonus(self,victim))*float(weapon.get("armor_multiplier",1)), float(rules.min_damage))+minf(float(weapon.get("shield_bonus",0)),float(victim.shield))
	return maxf(raw - (float(catalog[victim.kind].get("armor", 0))+skill_system.armor_bonus(self,victim))*float(weapon.get("armor_multiplier",1)), float(rules.min_damage))

## 索敌热点：避免 get(key, 默认数组) 每次创建临时容器。
func _can_hit_unit(unit: Dictionary, other: Dictionary, weapon: Dictionary) -> bool:
	if weapon.has("min_range") and unit.pos.distance_squared_to(other.pos) < weapon.min_range * weapon.min_range:
		return false
	return is_visible_to(int(unit.team), other) and _weapon_affects_unit(unit, other, weapon)

## 弹道命中和范围波及只检查武器能否影响该单位，不需要重新锁定。
func _weapon_affects_unit(unit: Dictionary, other: Dictionary, weapon: Dictionary) -> bool:
	if bool(other.get("owner_dependent",false)) and not by_id.has(int(other.get("owner_id",0))):return false
	if bool(unit.get("owner_dependent",false)):
		var parent = by_id.get(int(unit.get("owner_id",0)))
		if parent==null or parent.pos.distance_to(other.pos)>float(unit.get("leash",0)):return false
	var layers = weapon.get("target_layers")
	var layer = catalog[other.kind].get("layer")
	if layer == null:
		layer = "ground"
	var targetable: Array = catalog[other.kind].get("targetable_layers",[layer])
	var compatible := false
	for target_layer in targetable:
		if (target_layer=="ground") if layers==null else layers.has(target_layer):compatible=true
	if not compatible:return false
	# 结构体按 attacks_structures 判断（缺省同 attacks_base），解放者不能攻击建筑。
	if catalog[other.kind].get("structure", false) and not weapon.get("attacks_structures", weapon.get("attacks_base", true)):
		return false
	return true if bool(unit.get("projectile",false)) else skill_system.can_target(self,unit,other)

func discovery_range(unit: Dictionary, weapon: Dictionary) -> float:
	var reach := float(weapon.range)
	if bool(weapon.get("range_from_edge",false)):
		reach += body_radius(unit) + max_body_radius
	return skill_system.discovery_radius(self,unit,reach * 1.5)

## 随队侦测者和埋地行军/恢复的单位最后才选。侦测建筑与仍能埋地攻击的单位保持正常威胁。
func low_threat(target: Dictionary) -> bool:
	return (target.get("burrowed", false) and definitions[target.kind].skills.has("burrow_movement")) or (
			detectors[target.team].has(target.id) and not is_structure(target))

## 低威胁目标排到整个搜索半径之后，仍按距离和 ID 排序，且不会提前剪掉更远的普通目标。
func _target_distance(target: Dictionary, distance: float, radius: float) -> float:
	return distance + radius + 1.0 if low_threat(target) else distance

## 发现范围是自身射程的 150%；尚未开火时，每步重新选择追击目标。
## 开火后保持射程内的锁定；显式允许重新评估优先级的单位可被更高优先级抢占。
func _target(unit: Dictionary) -> Dictionary:
	var weapon := _search_stats(unit)
	var radius := discovery_range(unit,weapon)
	var locked = by_id.get(unit.locked_target_id)
	var keep_lock: bool = (locked != null and locked.team != unit.team and locked.hp > 0
			and _can_hit_unit(unit, locked, weapon)
			and unit.pos.distance_to(locked.pos) <= attack_reach(unit, locked, _weapon_stats(unit)))
	var low_lock := keep_lock and low_threat(locked)
	if keep_lock and not low_lock and not skill_system.has_priority(unit, true):
		return locked
	if not keep_lock:
		unit.locked_target_id=0
	if keep_lock or skill_system.has_priority(unit):
		# 已开火且仍在射程内的目标赢得同级比较；只有更高优先级才能抢占锁定。
		var priority: Dictionary = locked if keep_lock else {}
		var priority_distance := -INF if keep_lock else INF
		var priority_weight := skill_system.target_priority(self,unit,locked) if keep_lock and not low_lock else -1
		var current_weapon := _weapon_stats(unit) if low_lock else weapon
		for other in nearby_team(unit.pos,radius,1-int(unit.team)):
			if other.hp <= 0 or not _can_hit_unit(unit,other,weapon) or low_threat(other):
				continue
			var candidate_distance: float = unit.pos.distance_to(other.pos)
			var weight: int = skill_system.target_priority(self,unit,other)
			if low_lock:
				# 已经能打到的低威胁目标，只让位给射程内的普通目标。
				if candidate_distance > attack_reach(unit,other,current_weapon):continue
				if weight == 0 and other.get("draw_fire",false):weight = 1
			elif weight <= 0:continue
			if weight>priority_weight or (weight==priority_weight and (candidate_distance<priority_distance or (is_equal_approx(candidate_distance,priority_distance) and int(other.id)<int(priority.get("id",2147483647))))):
				priority=other
				priority_distance=candidate_distance
				priority_weight=weight
		if not priority.is_empty():
			if int(priority.id) != int(unit.locked_target_id):unit.locked_target_id=0
			return priority
	var enemy := 1 - int(unit.team)
	var area := _search_area(unit.pos, radius)
	if not high_threat_buckets[enemy].is_empty():
		var threat := _nearest_attackable(unit, weapon, radius, area, high_threat_buckets[enemy])
		if not threat.is_empty():return threat
	return _nearest_attackable(unit, weapon, radius, area, team_buckets[enemy])

func nearest_attackable(unit: Dictionary, weapon: Dictionary, radius: float) -> Dictionary:
	return _nearest_attackable(unit, weapon, radius, _search_area(unit.pos, radius), team_buckets[1-int(unit.team)])

func _nearest_attackable(unit: Dictionary, weapon: Dictionary, radius: float, area: Dictionary, enemies: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_score := INF
	# 按空间桶的环由近到远搜索。第 ring 环内任何单位距离至少 (ring-1)×BUCKET，
	# 已找到更近目标时可以提前结束。
	for ring in range(int(area.rings)):
		if best_score < float(ring - 1) * BUCKET:
			break
		for key in _ring_cells(area, ring):
			var bucket = enemies.get(key)
			if bucket == null or _cell_distance(unit.pos, key) > minf(best_score, radius):
				continue
			for other in bucket:
				if other.hp <= 0:
					continue
				var distance: float = unit.pos.distance_to(other.pos)
				if distance > radius or not _can_hit_unit(unit,other,weapon):
					continue
				var score := _target_distance(other, distance, radius)
				if score < best_score or (is_equal_approx(score, best_score) and int(other.id) < int(best.get("id", 2147483647))):
					best = other
					best_score = score
	return best

## 沙漠风暴 wanttoattackG/GA：空闲单位对 AutoCastRange 30 内的敌人下攻击移动。
## 没有发现目标时，向交战半径内最近的可攻击敌人推进，而不是沿行军路线离开交战；
## 远程溅射射程都在半径内，被打后也会压向攻击者。结果每 ENGAGE_RESCAN 步重扫一次，按出生 tick 对齐，镜像双方同步重扫。
const ENGAGE_RESCAN := 10
## 敌人偏离行军方向超过 45° 才改走向敌人；正前方的敌人沿原路线接近，保持队形不向一点收拢。
const ENGAGE_ROUTE_COS := 0.7071
var engage_radius := 0.0

func _route_misses(unit: Dictionary, goal: Vector2, enemy_pos: Vector2) -> bool:
	var to_goal: Vector2 = goal-unit.pos
	if to_goal.length_squared()<0.0001:return true
	return to_goal.normalized().dot((enemy_pos-unit.pos).normalized())<ENGAGE_ROUTE_COS

func engage_target(unit: Dictionary) -> Dictionary:
	if engage_radius<=0.0 or unit.has("defender_goal") or bool(unit.get("owner_dependent",false)):return {}
	var radius := engage_radius
	# 两次重扫之间沿用上次结果：0 表示半径内没有可攻击敌人；缓存目标死亡或离开半径时立即重扫。
	if unit.has("engage_id") and (tick-int(unit.born))%ENGAGE_RESCAN!=0:
		if int(unit.engage_id)==0:return {}
		var cached = by_id.get(int(unit.engage_id))
		if cached != null and cached.hp > 0 and unit.pos.distance_to(cached.pos) <= radius and _can_hit_unit(unit, cached, _search_stats(unit)):
			return cached
	unit.engage_id = 0
	if is_structure(unit) or (float(catalog[unit.kind].damage)<=0.0 and not skill_system.contributes_damage(unit)):return {}
	var best := nearest_attackable(unit, _search_stats(unit), radius)
	unit.engage_id = int(best.get("id",0))
	return best

## 同一威胁等级优先最近（同距按 ID）的敌方地面单位（不含结构体），供防卫圈选择圈地方向。
func nearest_ground_enemy(unit: Dictionary, radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	var enemies: Dictionary = team_buckets[1 - int(unit.team)]
	var area := _search_area(unit.pos, radius)
	for ring in range(int(area.rings)):
		if best_distance < float(ring - 1) * BUCKET:
			break
		for key in _ring_cells(area, ring):
			var bucket = enemies.get(key)
			if bucket == null or _cell_distance(unit.pos, key) > minf(best_distance, radius):
				continue
			for other in bucket:
				if other.hp <= 0 or not is_visible_to(unit.team, other) or catalog[other.kind].get("layer","ground") != "ground" or catalog[other.kind].get("structure", false):
					continue
				var distance: float = unit.pos.distance_to(other.pos)
				if distance > radius:
					continue
				distance = _target_distance(other, distance, radius)
				if distance < best_distance or (is_equal_approx(distance,best_distance) and int(other.id) < int(best.get("id",2147483647))):
					best = other
					best_distance = distance
	return best

## 点到某个空间桶矩形的最短距离；大于当前最佳距离的桶不可能有更近目标。
func _cell_distance(pos: Vector2, key: Vector2i) -> float:
	var dx: float = maxf(maxf(float(key.x) * BUCKET - pos.x, pos.x - float(key.x + 1) * BUCKET), 0.0)
	var dy: float = maxf(maxf(float(key.y) * BUCKET - pos.y, pos.y - float(key.y + 1) * BUCKET), 0.0)
	return sqrt(dx * dx + dy * dy)

## 搜索圆的包围盒（按空间桶编号）与需要搜索的环数。
func _search_area(pos: Vector2, radius: float) -> Dictionary:
	var cx := floori(pos.x / BUCKET)
	var cy := floori(pos.y / BUCKET)
	var low := Vector2i(floori((pos.x - radius) / BUCKET), floori((pos.y - radius) / BUCKET))
	var high := Vector2i(floori((pos.x + radius) / BUCKET), floori((pos.y + radius) / BUCKET))
	var rings: int = maxi(maxi(cx - low.x, high.x - cx), maxi(cy - low.y, high.y - cy)) + 1
	return {"cx":cx,"cy":cy,"low":low,"high":high,"rings":rings}

## 以 (cx, cy) 为中心第 ring 环、且位于包围盒内的空间桶编号。
func _ring_cells(area: Dictionary, ring: int) -> Array:
	var cells: Array = []
	var cx: int = area.cx
	var cy: int = area.cy
	var low: Vector2i = area.low
	var high: Vector2i = area.high
	for x in range(maxi(cx - ring, low.x), mini(cx + ring, high.x) + 1):
		if x == cx - ring or x == cx + ring:
			for y in range(maxi(cy - ring, low.y), mini(cy + ring, high.y) + 1):
				cells.append(Vector2i(x, y))
		else:
			if cy - ring >= low.y:
				cells.append(Vector2i(x, cy - ring))
			if cy + ring <= high.y:
				cells.append(Vector2i(x, cy + ring))
	return cells

## 只返回指定阵营、位于半径内的单位；顺序与 _nearby 无关，调用处不得依赖顺序。
func nearby_team(pos: Vector2, radius: float, team: int, viewer: int = -1) -> Array:
	var found: Array = []
	var side: Dictionary = team_buckets[team]
	for x in range(floori((pos.x - radius) / BUCKET), floori((pos.x + radius) / BUCKET) + 1):
		for y in range(floori((pos.y - radius) / BUCKET), floori((pos.y + radius) / BUCKET) + 1):
			var bucket = side.get(Vector2i(x,y))
			if bucket == null:
				continue
			for unit in bucket:
				if pos.distance_squared_to(unit.pos) <= radius * radius and (viewer < 0 or is_visible_to(viewer, unit)):
					found.append(unit)
	return found

## 行为决策只使用本方可见的敌人。区域效果用 nearby_team 查询实际在场单位。
func visible_enemies_near(pos: Vector2, radius: float, team: int) -> Array:
	return nearby_team(pos, radius, 1 - team, team)

## 把一次命中的原始伤害（含穿甲加成）排入本步待结算列表；hits 是 id → 原始伤害数组。
## 已发出的弹体／范围技能携带发射时的隐形状态，施法者离场不会丢失归属。
func _triggers_radar(team: int, source: Dictionary) -> bool:
	return not radar_emitters[team].is_empty() and source.get("team", team) != team and is_cloaked(source)

func queue_base_hit(base_hits: Array, team: int, amount: float, source: Dictionary) -> void:
	base_hits[team] += amount
	if amount > 0 and _triggers_radar(team, source):
		RadarScan.on_damage(self, team, -team - 1, base_pos(team))

## ranged 仍控制原有光环减伤。毒雾另按发射点和命中点计算，返回倍率供命中事件使用。
func queue_hit(hits: Dictionary, victim: Dictionary, raw: float, ranged: bool = false, ignore_armor: bool = false,
		shield_bonus: float = 0.0, armor_multiplier: float = 1.0, direct_source_id: int = 0, source: Dictionary = {}, on_damage = null,
		origin := Vector2.INF, impact := Vector2.INF) -> float:
	if raw<=0:return 0.0
	if ranged:
		raw=maxf(float(rules.min_damage),raw-float(aura_modifiers.get(victim.id,{}).get("reduction",0)))
		if not origin.is_finite():origin=source.get("pos",Vector2.INF)
	var fog_scale := 1.0
	var trigger := false
	if origin.is_finite() and (not skill_areas.is_empty() or victim.has("fog_ready_tick")) and definitions[victim.kind].layer=="air":
		if not impact.is_finite():impact=victim.pos
		fog_scale=DefensiveFog.multiplier(self,victim.team,origin,impact)
		raw*=fog_scale
		shield_bonus*=fog_scale
		trigger=fog_scale==1.0 and DefensiveFog.can_trigger(self,victim,origin,impact)
	if not hits.has(victim.id):
		hits[victim.id] = []
	var track_source: bool = direct_source_id!=0 and victim.has("direct_hit_sources")
	var scan := _triggers_radar(victim.team, source)
	if trigger or scan or track_source or ignore_armor or shield_bonus>0 or armor_multiplier!=1.0 or source.has("death_style") or on_damage != null:
		var hit := {"raw":raw,"ignore_armor":ignore_armor,"shield_bonus":shield_bonus,"armor_multiplier":armor_multiplier}
		if trigger:hit.ranged_impact=impact
		if track_source:hit.direct_source_id=direct_source_id
		if scan:hit.cloaked_attack=true
		# 同一片火区可能同时命中多种兵，只在本次命中上筛选，不能改写共享火区。
		if source.has("death_style") and (source.death_style != "burn" or definitions[victim.kind].has_burn_death):
			hit.death_style = source.death_style
		# 爆破手和医疗兵的酸蚀表现只看致死一击。
		# 已有酸层或脚下淤泥均不决定死因。
		elif not source.has("death_style") and victim.get("kind") in ["expedition_demolisher","expedition_medic"] and (
				source.get("kind") == StatusService.Acid.KIND or
				(on_damage is Dictionary and int(on_damage.get(StatusService.Acid.KIND,0)) > 0)):
			hit.death_style = "corrode"
		if on_damage != null:
			# 死亡范围技能结算时来源可能已经离场，只保留施加状态所需的信息。
			hit.source = {"kind":source.kind, "team":source.team, "cloaked":is_cloaked(source)}
			hit.on_damage = on_damage
		hits[victim.id].append(hit)
	else:hits[victim.id].append(raw)
	return fog_scale

## EMP 只烧毁护盾。与普通命中共用队列，按本步命中顺序扣除当时剩余的护盾。
func queue_shield_damage(hits: Dictionary, victim: Dictionary, amount: float, source_team: int, source: Dictionary = {}) -> void:
	if amount <= 0.0:
		return
	if not hits.has(victim.id):
		hits[victim.id] = []
	hits[victim.id].append({"shield_damage": amount, "source_team": source_team, "cloaked_attack":_triggers_radar(victim.team, source)})

## 普通、传播、弹射武器共用伤害属性。true 额外跳过远程光环减伤。
func queue_weapon_hit(hits: Dictionary, victim: Dictionary, weapon: Dictionary, raw: float, ranged: bool = false, bonus_multiplier: float = 1.0,
		direct_source_id: int = 0, source: Dictionary = {}, origin := Vector2.INF, impact := Vector2.INF) -> float:
	if ranged and not origin.is_finite():origin=source.get("pos",Vector2.INF)
	return queue_hit(hits, victim, raw, ranged and str(weapon.get("damage_type", "physical")) != "true", WeaponDefinition.ignores_armor(weapon),
			float(weapon.get("shield_bonus",0))*bonus_multiplier,float(weapon.get("armor_multiplier",1)),direct_source_id,source,weapon.get("on_damage"),origin,impact)

static func splash_radius_for_target(weapon: Dictionary, target_radius: float) -> float:
	var limit := float(weapon.get("splash_target_radius_limit", 0.0))
	return 0.0 if limit > 0.0 and target_radius >= limit else float(weapon.splash)

## 普通武器的一段命中；独立炮位也经过相同的溅射、护甲、护盾和命中技能结算。
func queue_direct_strike(ctx: Dictionary, weapon: Dictionary, target: Dictionary, strike: int) -> float:
	var unit: Dictionary = ctx.unit
	var center: Vector2 = ctx.get("impact_position",target.pos)
	var direct = by_id.get(int(target.id))
	# 主目标已死亡时沿用弹体保留的半径，次目标始终按自己的甲型计算伤害。
	var target_radius := float(ctx.get("target_radius", 0.0))
	if direct != null and weapon.has("splash_target_radius_limit"):
		target_radius = body_radius(direct)
	var splash := splash_radius_for_target(weapon, target_radius)
	var victims: Array = []
	var intersect_body: bool = splash > 0.0 and weapon.get("delivery",{}).get("intersect_body",false)
	if splash > 0.0:
		var margin: float = float(ctx.get("motion_margin", 0)) + (max_body_radius if intersect_body else 0.0)
		victims = nearby_team(center, splash + margin, 1 - int(unit.team))
	elif direct != null:
		victims.append(direct)
	for victim in victims:
		if victim.team==unit.team or not _weapon_affects_unit(unit,victim,weapon):continue
		var position: Vector2 = victim.pos
		if ctx.has("impact_fraction"):position=victim.pos.lerp(ctx.moves.get(victim.id,victim.pos),float(ctx.impact_fraction))
		var distance: float = center.distance_to(position)
		if intersect_body:distance = maxf(0.0, distance - body_radius(victim))
		if splash > 0.0 and distance > splash:continue
		if splash <= 0.0 and ctx.has("impact_position") and not bool(weapon.get("delivery",{}).get("tracking",true)) and distance>body_radius(victim):continue
		var multiplier: float = float(ctx.get("damage_multiplier",1.0))
		if victim.id!=target.id:
			multiplier*=WeaponDefinition.splash_damage_multiplier(weapon,distance)
		queue_strike_hit(ctx, weapon, victim, strike, multiplier, victim.id == target.id, position)
	return splash

## 对单个实际命中的单位结算一次伤害和命中技能，由投送方式决定哪些单位命中。
func queue_strike_hit(ctx: Dictionary, weapon: Dictionary, victim: Dictionary, strike: int, multiplier: float, direct: bool, impact := Vector2.INF) -> void:
	var unit: Dictionary = ctx.unit
	var raw := raw_damage(weapon, victim.kind) * multiplier
	if raw <= 0.0 and not weapon.get("apply_impact_effects", false):
		return
	# 无伤害的法术弹只投送命中效果，不生成普通伤害记录。
	if raw > 0.0:
		var delivery: Dictionary = weapon.get("delivery",{})
		var origin := Vector2.INF
		if float(weapon.range)>1.5 or delivery.get("type")=="beam" or delivery.get("flight","contact")!="contact":
			origin=ctx.get("source_position",unit.pos)
		var scale := queue_weapon_hit(ctx.hits,victim,weapon,raw,float(weapon.range)>1.5,multiplier,int(unit.id) if direct else 0,unit,origin,impact)
		var amount := expected_damage({"damage":raw*scale,"damage_type":weapon.damage_type,"armor_multiplier":weapon.get("armor_multiplier",1),
				"shield_bonus":float(weapon.get("shield_bonus",0))*multiplier*scale},victim)
		damage_done[int(unit.team)]+=amount
		events.append({"type":"attack_hit","id":victim.id,"source_id":unit.id,"kind":unit.kind,"team":unit.team,"strike":strike,"amount":amount,"mode":weapon.get("id","primary"),"time":float(ctx.get("impact_time",float(tick)/float(rules.tick_rate)))})
	if ctx.has("impact_skills"):
		skill_system.wave_hit(self,{"source_id":unit.id,"kind":unit.kind,"team":unit.team,"source":unit.pos,"cloaked":is_cloaked(unit),"impact_skills":ctx.impact_skills,"weapon":weapon,"damage_multiplier":multiplier},victim,ctx.hits,ctx.pending_slows)
	else:skill_system.hit(self,unit,victim,ctx.hits,ctx.pending_slows,weapon)

## 所有移动行为共用增益/减速倍率；不修改兵种基础数值。
func _movement_speed(unit: Dictionary) -> float:
	if tick<int(unit.get("root_until_tick",0)) or is_stunned(unit):return 0.0
	if unit_model(unit).blocks_movement() and not skill_system.moves_while_attacking(unit): return 0.0
	var speed: float = definitions[unit.kind].speed * skill_system.movement_multiplier(self,unit) * SlowService.speed_multiplier(unit,tick)
	if not sludge.pixels.is_empty() or not sludge_cells.is_empty():
		speed *= sludge.ally_speed(self,unit)
	return speed * ZergSupportEffects.movement_multiplier(self,unit)

## 武器或进攻技能处于交战时保留一次短暂记录，依附子机的作战也归属母舰。
func mark_engaged(unit: Dictionary) -> void:
	unit.last_engaged_tick = tick
	if bool(unit.get("owner_dependent", false)):
		var parent = by_id.get(unit.get("owner_id", 0))
		if parent != null:
			parent.last_engaged_tick = tick

## 普通行军/追击另受编队限速；基础增益、减速、定身和攻击锁仍由原接口处理。
func _march_speed(unit: Dictionary) -> float:
	return _movement_speed(unit) * skill_system.march_multiplier(self,unit)

func _tick_attack_clock(unit: Dictionary, dt: float) -> void:
	unit_model(unit).tick_attack(dt, skill_system.attack_rate(self,unit))

## 固定步：撤离/出兵 → 同时决定行动 → 统一应用代价、伤害和状态 → 胜负。
func step() -> Array:
	events = []
	active_beams=[]
	if finished:
		return events
	tick += 1
	sludge.expire(tick)
	pending_effects=[]
	teleports.clear()
	self_destruct.clear()
	var dt: float = 1.0 / float(rules.tick_rate)
	# unit_lifetime 大于 0 时撤离到期单位；默认 0 表示单位一直战斗到死亡。
	var alive: Array = []
	var motion: Dictionary = {}
	var lifetime_ticks: int = int(float(rules.get("unit_lifetime", 0)) * float(rules.tick_rate))
	for unit in units:
		if (lifetime_ticks > 0 and tick - int(unit.born) >= lifetime_ticks) or (unit.has("expires_tick") and tick>=int(unit.expires_tick)):
			events.append({"type":"expired","id":unit.id})
		else:
			motion[unit.id] = unit.pos - unit.prev
			unit.prev = unit.pos
			alive.append(unit)
	units = alive
	skill_system.prune(self,units)
	_prune_unit_instances()
	if wave < int(rules.wave_limit) and tick >= next_wave_tick:
		_spawn_wave()
	# 在构建空间索引之前统一处理装卸，舱内人员和跨场中的飞机不参与地面战斗。
	airlift.advance(self)
	_build_buckets()
	# 先同步到达的舌头，同一步内双方均按命中后的控制状态决定行动。
	if not assimilation.carriers.is_empty():CaptureTongue.advance(self)
	# 先把命中伤害和移动结果存下来，不立即改目标生命或位置，避免先处理的一方占便宜。
	var hits: Dictionary = {}
	var heals: Dictionary = {}
	var shield_gains: Dictionary = {}
	var moves: Dictionary = {}
	var flyers: Array[Dictionary] = []
	var approach_contacts: Dictionary = {}
	var combat_detour_goals: Dictionary = {}
	var spacing_only: Dictionary = {}
	var self_costs: Dictionary = {}
	var sacrifices: Dictionary = {}
	var pending_slows: Dictionary = {}
	var base_hits: Array = [0.0, 0.0]
	skill_system.incoming_slows=pending_slows
	var frame := {"sim":self,"dt":dt,"hits":hits,"heals":heals,"shield_gains":shield_gains,"moves":moves,"self_costs":self_costs,"sacrifices":sacrifices,"base_hits":base_hits,"pending_slows":pending_slows,"motion":motion}
	var form_changes: Dictionary = {}
	frame.form_changes = form_changes
	frame.combat_detour_goals = combat_detour_goals
	frame.spacing_only = spacing_only
	ZergSupportEffects.advance(self,frame)
	skill_system.frame(frame)
	StatusService.tick(self,dt,hits,heals)
	BaseDefense.fire(self, frame)
	wave_march.prepare(self)
	for unit in units:
		if definitions[unit.kind].layer == "air":
			flyers.append(unit)
		if is_stunned(unit):
			# 禁止自主行动，步末的强制牵引和已发射的弹体继续结算。
			airlift.claims.erase(unit.id)
			unit_model(unit).cancel_attack()
			_tick_attack_clock(unit,dt)
			continue
		var ctx: Dictionary = frame.duplicate()
		ctx.unit=unit
		ctx.can_act=true
		ctx.armed=true
		ctx.handled=false
		ctx.target={}
		if airlift.claims.has(unit.id) and airlift.approach(ctx):
			unit_model(unit).cancel_attack()
			_tick_attack_clock(unit,dt)
			continue
		if is_interfered(unit):
			# 干扰只禁止开火和使用技能。架设、定身仍约束移动，已发射的弹体继续飞行。
			unit_model(unit).cancel_attack()
			_tick_attack_clock(unit, dt)
			var destination := march_goal(unit)
			var target := _target(unit)
			var stop := 0.0
			if not target.is_empty():
				destination = target.pos
				stop = attack_reach(unit, target, _weapon_stats(unit))
			if unit.get("owner_dependent", false) and by_id.has(unit.owner_id):
				destination = by_id[unit.owner_id].pos
				stop = 0.0
			var distance: float = maxf(0.0, unit.pos.distance_to(destination) - stop)
			moves[unit.id] = clamp_to_field(unit.pos.move_toward(destination, minf(_march_speed(unit) * dt, distance)))
			skill_system.drive_interfered(ctx, destination, stop)
			continue
		if skill_system.before_target(ctx):
			unit_model(unit).cancel_attack()
			continue
		ctx.target=skill_system.select_target(self,unit,_target(unit))
		skill_system.on_target(ctx)
		var target: Dictionary = ctx.target
		var stats: Dictionary = _weapon_stats(unit)
		ctx.weapon=stats
		# 因为只有 0 和 1 两队，所以 1-team 正好得到敌方阵营。
		var enemy: int = 1 - int(unit.team)
		var goal := march_goal(unit)
		if bool(unit.get("owner_dependent",false)):
			var parent = by_id.get(int(unit.get("owner_id",0)))
			if parent!=null and (not bool(catalog[parent.kind].get("attacks_base",true)) or parent.pos.distance_to(base_pos(enemy))>float(catalog[parent.kind].range)+float(rules.layout.base_radius)):goal=parent.pos
		if unit.has("defender_goal"):
			goal = unit.defender_goal
		if not target.is_empty():
			goal = target.pos
		else:
			var engaged := engage_target(unit)
			if not engaged.is_empty() and _route_misses(unit,goal,engaged.pos):goal = engaged.pos
		var distance: float = unit.pos.distance_to(goal)
		# 攻击基地时加上基地半径，相当于允许攻击到基地边缘。
		var attacking_base: bool = target.is_empty() and not unit.has("defender_goal") and goal.is_equal_approx(base_pos(enemy))
		var reach: float = attack_reach(unit,target,stats) + (float(rules.layout.base_radius) if attacking_base else 0.0)
		ctx.goal=goal
		ctx.distance=distance
		ctx.reach=reach
		var target_in_reach: bool = distance <= reach and ((not target.is_empty() and target.team == enemy) or (attacking_base and bool(stats.attacks_base)))
		if stats.has("min_range") and distance < stats.min_range:
			target_in_reach = false
		ctx.weapon_engaged = target_in_reach and float(stats.damage) > 0.0
		# 包含靠拦截机或伤害技能作战的单位。纯治疗和超出武器射程的寻敌不算交火。
		if ctx.weapon_engaged or (target_in_reach and skill_system.contributes_damage(unit)):
			mark_engaged(unit)
		skill_system.before_action(ctx)
		# 技能可按当前库存调整本轮段数与时长，攻击时钟与发射序列共用同一份配置。
		stats = ctx.weapon
		_tick_attack_clock(unit,dt)
		if not ctx.can_act or ctx.handled:
			unit_model(unit).cancel_attack()
			continue
		var eligible: bool = ctx.armed and ctx.weapon_engaged
		# 基地用负编号，敌军用稳定正编号，未开火时不设置 locked_target_id。
		var target_id: int = int(target.id) if not target.is_empty() else -enemy - 1
		var attack_behavior := AttackTypes.for_weapon(stats)
		if attack_behavior.is_continuous():
			if eligible:
				ctx.damage_multiplier=skill_system.damage_multiplier(ctx) if not target.is_empty() else 1.0
				var beam_target: Dictionary = target if not target.is_empty() else {"id":target_id,"pos":goal}
				attack_behavior.tick(ctx,unit,stats,beam_target,target_id)
				skill_system.after_action(ctx)
				continue
		var fire: bool = unit_model(unit).ready_to_fire(stats, target_id, eligible)
		if distance <= reach and (not target.is_empty() or attacking_base):
			if target.is_empty() and (not attacking_base or not bool(stats.get("attacks_base",true))):
				continue
			if fire:
				ctx.damage_multiplier=skill_system.damage_multiplier(ctx) if not target.is_empty() else 1.0
				AttackSequences.launch(ctx,unit)
			# 配置允许的机动单位在攻击冷却期间也可松开队形；前摇、后摇和开火当步不移动。
			if not fire and definitions[unit.kind].separate_when_stopped and unit.attack_phase=="idle" and str(unit.get("siege_state","mobile"))=="mobile":
				var drift: Vector2 = (_separation(unit)*0.65).limit_length(1.0)*_movement_speed(unit)
				moves[unit.id]=clamp_to_field(unit.pos+drift*dt)
				spacing_only[unit.id]=true
		else:
			var direction: Vector2 = (goal - unit.pos).normalized()
			# 地面行军先做局部避让，空军在所有移动意图确定后统一调整落点。
			var separation := _separation(unit) if catalog[unit.kind].layer == "ground" else Vector2.ZERO
			# limit_length 限制方向长度，避免加上避让向量后跑得更快；clampf 把位置留在场内。
			var velocity: Vector2 = (direction + separation * 0.65).limit_length(1.0) * _march_speed(unit)
			moves[unit.id] = clamp_to_field(unit.pos + velocity * dt)
			# 行军只做常规避碰。已有敌方目标但射程不够、且遇阻时，才持续绕向侧翼。
			if (not target.is_empty() and target.team == enemy and distance > reach and ctx.armed
					and float(stats.damage) > 0.0 and catalog[unit.kind].layer == "ground"):
				combat_detour_goals[unit.id] = goal
			if not target.is_empty() and target.team == enemy and reach > 0.0:
				var edge_contact: bool = bool(stats.range_from_edge) and stats.delivery.get("flight") == "contact"
				if edge_contact or reach < body_radius(unit) + body_radius(target):
					approach_contacts[unit.id] = [int(target.id), reach]
		skill_system.after_action(ctx)
	ZergSupportEffects.resolve_pulls(self,moves)
	AirContact.resolve(self, flyers, moves, dt)
	GroundContact.new().resolve(self, moves, approach_contacts, spacing_only, combat_detour_goals, ground_detours)
	sludge.after_movement(self, moves)
	ZergSupportEffects.sync_bomb_positions(self, moves)
	# 空间桶保存步初位置；瞬发范围武器和弹体还需搜索可能在步内移进范围的单位。
	var motion_margin := 0.0
	for id in moves:
		var moving = by_id.get(id)
		if moving != null:
			motion_margin = maxf(motion_margin, moving.pos.distance_to(moves[id]))
	frame.motion_margin = motion_margin
	AttackSequences.advance(self,frame)
	AttackTypes.advance(self,frame)
	GammaWaves.advance(self,frame)
	AreaService.advance(self,dt,moves,hits,base_hits)
	StatusService.apply(self)
	var deaths: Array = []
	# 所有决定基于同一份步初状态，最后统一应用；同一步互相造成致命伤害时双方仍能开火。
	alive = []
	for unit in units:
		unit.pos = moves.get(unit.id, unit.pos)
		if pending_slows.has(unit.id):
			SlowService.apply(unit,pending_slows[unit.id],tick)
		# 治疗按步初缺血量封顶后再承受本步伤害，过量治疗不能充当护盾。
		if heals.has(unit.id) and not has_tag(unit,"unhealable"):
			unit.hp = minf(float(catalog[unit.kind].hp), float(unit.hp) + float(heals[unit.id]))
		# 回盾按步初缺口封顶，再承受本步伤害；超额不提高护盾上限。
		if shield_gains.has(unit.id):
			unit.shield = minf(float(catalog[unit.kind].get("shield", 0.0)), float(unit.shield) + float(shield_gains[unit.id]))
		# 同一步的多次命中按发生顺序逐发结算：先扣护盾，再按生命护甲减免（见 shield.gd）。
		var lost: float = float(self_costs.get(unit.id,0.0))
		var death_style := ""
		var ranged_impact := Vector2.INF
		if hits.has(unit.id):
			var shield_before: float = float(unit.shield)
			var hp_loss := 0.0
			var took_hit := false
			var hit_by_cloaked_enemy := false
			var guard = skill_system.get_component(unit,"fatal_guard")
			for hit in hits[unit.id]:
				if hit is Dictionary and hit.has("shield_damage"):
					var shield_at_impact := minf(float(unit.shield), float(hit.shield_damage))
					if shield_at_impact > 0.0:
						var drained := skill_system.absorb(self, unit, shield_at_impact, hit)
						unit.shield -= drained
						damage_done[int(hit.source_team)] += drained
						took_hit = took_hit or drained > 0.0
						if hit.get("cloaked_attack", false) and (drained > 0 or hit.get("barrier_absorbed", false)):
							hit_by_cloaked_enemy = true
					continue
				took_hit = true
				var raw: float = float(hit.raw) if hit is Dictionary else float(hit)
				var ignore_armor: bool = bool(hit.ignore_armor) if hit is Dictionary else false
				var damage_taken := float(unit.corruption_damage_multiplier) if tick<int(unit.get("corruption_until_tick",0)) else 1.0
				raw*=damage_taken
				raw=skill_system.absorb(self,unit,raw,hit)
				var shield_bonus: float = float(hit.get("shield_bonus",0))*damage_taken if hit is Dictionary and raw>0 else 0.0
				var armor_multiplier: float = float(hit.get("armor_multiplier",1)) if hit is Dictionary else 1.0
				var prior_shield := float(unit.shield)
				var lost_hp := Shield.absorb(self, unit, raw, ignore_armor,shield_bonus,armor_multiplier)
				if guard != null:
					lost_hp = guard.prevent_fatal(self,float(unit.hp)-lost-hp_loss,lost_hp)
				# 仅传递致死一击的表现标记，护盾吸收和免死结算完才取值。
				if hit is Dictionary and hit.has("death_style") and lost+hp_loss < float(unit.hp) and lost+(hp_loss+lost_hp) >= float(unit.hp):
					death_style = hit.death_style
				hp_loss += lost_hp
				if hit is Dictionary and hit.get("cloaked_attack", false) and (lost_hp > 0 or unit.shield < prior_shield or hit.get("barrier_absorbed", false)):
					hit_by_cloaked_enemy = true
				if hit is Dictionary and (lost_hp>0 or unit.shield<prior_shield):
					if hit.has("ranged_impact") and not ranged_impact.is_finite():
						ranged_impact=hit.ranged_impact
					if hit.has("on_damage"):
						StatusService.on_damage(self,unit,hit)
					if hit.has("direct_source_id"):
						if int(unit.get("direct_hit_tick",-1))!=tick:unit.direct_hit_sources.clear()
						unit.direct_hit_tick=tick
						unit.direct_hit_sources[hit.direct_source_id]=true
			StatusService.after_hits(self,unit)
			if hit_by_cloaked_enemy:
				RadarScan.on_damage(self, unit.team, unit.id, unit.pos)
			lost += hp_loss
			if took_hit:
				unit.last_hit_tick = tick
				events.append({"type":"damage","id":unit.id,"amount":hp_loss + shield_before - float(unit.shield)})
		unit.hp -= lost
		if self_destruct.has(unit.id) or sacrifices.has(unit.id):unit.hp=0.0
		if unit.hp<=0:deaths.append(unit)
		if unit.hp > 0:
			unit_model(unit).restore(dt, tick, float(rules.tick_rate))
			skill_system.survived({"sim":self,"unit":unit,"dt":dt,"ranged_impact":ranged_impact})
			# 在旧形态结算完本步受伤后再变形，两个阵营的索敌和护甲判定均取步初值。
			if form_changes.has(unit.id):
				var new_kind: String = form_changes[unit.id]
				unit_model(unit).change_form(definitions[new_kind])
				skill_system.attach(self,unit)
			alive.append(unit)
		elif is_structure(unit):
			# 结构体不计击杀。调试重建的宝库不能再发放一次奖励。
			var destroyed := {"type":"structure_destroyed","id":unit.id,"kind":unit.kind,"pos":unit.pos,"team":unit.team}
			if unit.kind == "treasury":
				if unit.get("debug_restored", false):
					destroyed.debug_restored = true
				else:
					economy.reward_outpost(self,1-int(unit.team))
			elif int(unit.id) == _built_tower_ids[unit.team]:
				_tower_rebuild_at[unit.team] = tick + ceili(float(rules.tower_rebuild_seconds) * float(rules.tick_rate))
			events.append(destroyed)
		else:
			var original_team := int(unit.get("neural_original_team", unit.team))
			losses[original_team] += 1
			if not sacrifices.has(unit.id):
				kills[1 - original_team] += 1
			var death := {"type":"death","id":unit.id,"pos":unit.pos,"team":unit.team}
			sludge.record_death(self,unit,death)
			if not death_style.is_empty():death.death_style=death_style
			events.append(death)
	for dead in deaths:
		AttackSequences.target_died(self,dead)
		AttackTypes.target_died(self,dead)
		skill_system.death({"sim":self,"dead":dead})
	units = alive
	for carrier in brood_carriers.values():carrier.settle_loads(self)
	SummonService.flush(self)
	skill_system.prune(self,units)
	_prune_unit_instances()
	NeuralParasite.settle(self)
	assimilation.settle(self)
	skill_system.end_frame(units)
	RadarScan.advance(self)
	for team in range(2):
		BaseDefense.settle(self, team, float(base_hits[team]), dt)
	if not revealed and (not hits.is_empty() or float(base_hits[0]) + float(base_hits[1]) > 0.0):
		revealed = true
		revealed_tick = tick
		events.append({"type":"revealed","races":races.duplicate()})
	economy.step(self)
	# 先结算双方基地伤害，再判断同一步双双归零。
	# 最后一波出场后，先失去全部可攻击部队的一方判负；超过安全时限则比较基地剩余生命。
	if bases[0] <= 0 or bases[1] <= 0:
		_end(-1 if bases[0] <= 0 and bases[1] <= 0 else (0 if bases[1] <= 0 else 1))
	elif final_wave_tick >= 0:
		var armed: Array = [combat_units(0) > 0, combat_units(1) > 0]
		if not armed[0] or not armed[1]:
			_end(-1 if not armed[0] and not armed[1] else (0 if armed[0] else 1))
		elif tick - final_wave_tick >= int(float(rules.final_phase_max_seconds) * float(rules.tick_rate)):
			_end(-1 if is_equal_approx(bases[0], bases[1]) else (0 if bases[0] > bases[1] else 1))
	return events

func ticks_to_next_wave() -> int:
	return maxi(0,next_wave_tick-tick) if wave<int(rules.wave_limit) else 0

func wave_ticks() -> int:
	return int(float(rules.wave_seconds) * float(rules.tick_rate))

## 记录最终结果，发出 ended 事件；界面收到后显示结算页、保存战报。
func _end(result: int) -> void:
	finished = true
	winner = result
	journal["result"] = {"winner":winner,"tick":tick,"bases":bases.duplicate(),"base_max_hp":[base_max_hp(0),base_max_hp(1)],"base_defenses":base_defenses.duplicate(true),"kills":kills.duplicate(),"losses":losses.duplicate(),"minerals":minerals.duplicate(),"economy":economy.ledger()}
	events.append({"type":"ended","winner":winner})

## viewer 能看到的对方上一波阵容：首次交战前为空数组。电脑与敌情栏都只能用它。
func visible_enemy_formation(viewer: int) -> Array:
	return last_formations[1 - viewer].duplicate(true) if revealed else []

## viewer 眼中某方的种族；首次交战前对方种族为空字符串。
func visible_race(viewer: int, team: int) -> String:
	return str(races[team]) if revealed or team == viewer else ""

func visible_force(viewer: int, team: int) -> String:
	if forces.is_empty() or (not revealed and viewer != team):return ""
	return forces[team]

## 基地以负编号作为光束端点；普通单位的端点沿用对应阵营的侦测结果。
func beam_endpoint_visible(viewer: int, unit_id: int) -> bool:
	if unit_id < 0:
		return true
	var unit = by_id.get(unit_id)
	return unit != null and is_visible_to(viewer, unit)

## 给指定玩家一份可读取的状态副本。包含已公开阵容、自己的兵营与矿物。
## 不包含对方兵营的最新改动与对方矿物；首次交战前也不含对方种族与上一波阵容。
func get_snapshot(viewer: int = 0) -> Dictionary:
	var public_formations: Array = [[], []]
	public_formations[viewer] = last_formations[viewer].duplicate(true)
	public_formations[1 - viewer] = visible_enemy_formation(viewer)
	return {"tick":tick,"wave":wave,"minerals":minerals[viewer],"economy":economy.snapshot(viewer,wave),"next_wave_tick":next_wave_tick,"bases":bases.duplicate(),
		"own_tower":{"alive":tower_alive(viewer),"level":tower_level(viewer),"max_level":tower_max_level(viewer),"upgrade_cost":tower_upgrade_cost(viewer),"cooldown_left":tower_cooldown_left(viewer),"builds":tower_builds[viewer]},
		"active_beams":active_beams.filter(func(beam): return beam_endpoint_visible(viewer, beam.source_id) and beam_endpoint_visible(viewer, beam.target_id)).duplicate(true),"radar_scans":radar_scans.filter(func(area): return area.team == viewer).duplicate(true),
		# 未发射的出手序列含有攻击者的精确坐标。已发射的弹体与地刺继续独立显示。
		"attack_sequences":attack_sequences.filter(func(seq): return seq.team==viewer or beam_endpoint_visible(viewer,seq.source_id)).duplicate(true),
		"projectiles":projectiles.duplicate(true),"next_projectile_id":next_projectile_id,
		"incendiaries":incendiaries.duplicate(true),
		"gamma_waves":gamma_waves.duplicate(true),"gamma_blasts":gamma_blasts.duplicate(true),
		"sludge_cells":sludge_cells.duplicate(),
		"sludge":sludge.snapshot(),
		"airlift":airlift.snapshot(viewer),
		"base_max_hp":[base_max_hp(0),base_max_hp(1)],"base_defenses":base_defenses.duplicate(true),
		"units":units.filter(func(unit): return is_visible_to(viewer, unit)).map(func(unit): return unit_model(unit).snapshot()),"attack_waves":attack_waves.duplicate(true),"skill_areas":skill_areas.duplicate(true),"last_formations":public_formations,
		"forces":[visible_force(viewer, 0), visible_force(viewer, 1)],
		"races":[visible_race(viewer, 0), visible_race(viewer, 1)],"revealed":revealed,
		"own_formation":formations[viewer].duplicate(true),"finished":finished,"winner":winner}
