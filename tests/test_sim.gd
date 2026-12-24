# 中文导读：自动验证战斗规则的开发脚本，不是玩家游戏入口。
# 运行命令见 README；不需要打开游戏窗口，也不会修改玩家存档。
# 坐标为格制战场（196×118，中心 field(0,0) = (98,59)）；预期数值尽量从 data/ 读取。
# 有意改平衡后，应检查预期而非直接删除失败测试。运行时脚本错误也计为失败。
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
const LineAttack = preload("res://scripts/skills/line_attack.gd")
const AI = preload("res://scripts/commander_ai.gd")
const GroundContact = preload("res://scripts/units/ground_contact.gd")
const AirContact = preload("res://scripts/units/air_contact.gd")
const FormationLayout = preload("res://scripts/formation_layout.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Shield = preload("res://scripts/skills/services/shield_service.gd")
const WeaponDefinition = preload("res://scripts/units/weapon_definition.gd")
var failures := 0
var checks := 0
var errors: ErrorCounter

## 运行时脚本错误会中止当前分组但不会让进程失败；把错误计入失败数，避免半途崩溃的分组显示为通过。
class ErrorCounter extends Logger:
	var count := 0
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			count += 1
	func _log_message(_message: String, _error: bool) -> void:
		pass

## 记录一项检查；失败时打印原因并增加计数，最后用非零退出码提示失败。
func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + label)

## 不放置门口塔与宝库的模拟，用于隔离单位行为；结构体规则在 _structures() 中单独测试。
func bare(seed_value: int = 42, overrides: Dictionary = {}):
	var settings: Dictionary = overrides.duplicate(true)
	settings.structures = false
	return Sim.new(seed_value, settings)

## 测试辅助函数：生成单一兵种的简单阵容，按格子 0、1、2……放置。
func formation(kind: String, count: int) -> Array:
	var result: Array = []
	for i in range(count):
		result.append({"kind":kind,"cell":i})
	return result

## 连续推进若干模拟步，不等待真实时间，因此可以快速完成一整局测试。
func ticks(sim, count: int) -> void:
	for i in range(count):
		sim.step()

## 训练假人：只用于测试的人族重甲近战单位（格制，射程 1），不进入游戏数据。
## 很多旧测试用它当靶子；它没有护盾和护甲点数，便于手算伤害。
const DUMMY := {"name":"训练假人","symbol":"?","race":"terran","status":"ready","cost":100,"hp":480,"armor_type":"heavy","armor":0,"damage":16,"interval":1.2,"range":1.0,"speed":2.25,"splash":0,"size":[1.0,1.0],"collision_radius":0.5,"color":"7ed8ed","role":"测试","counter":"测试","layer":"ground","target_layers":["ground"],"sc2":"测试","attack_duration":0.1}

## SceneTree 脚本启动时运行测试集，覆盖校验、波次、残兵、胜负、AI 和性能。
const SECTIONS := ["_expanded_roster","_automatic_roster","_detector_roster","_oracle_beam","_raven_support","_swarm_evolution","_brood_reserve","_mutalisk_raids","_formation_pace","_recruit_center","_core","_targeting","_ghosts","_medics","_siege","_siege_splash","_siege_scanning","_piercers","_burrow_movement","_colossi_and_skills","_marauders","_stimulant_and_slow","_liberators","_spatial_equivalence","_structures","_tower_levels","_tower_scan","_setup_options","_armor_and_shields","_roster_data","_races","_ai_planning","_battlecruisers","_yamato_fallback","_economy","_desert_economy","_final_phase","_playtest_fixes","_sentry","_adepts","_medivacs","_hellbat_mechs","_proximity_morph","_viking_assault","_zerg_contact_and_splash","_massive_traffic","_ground_detour","_air_contact"]

## 可用 `-- --only=_siege,_piercers` 只跑部分分组；每组打印耗时，便于定位慢测试。
func _initialize() -> void:
	Catalog.extra_units = {"dummy": DUMMY}
	errors = ErrorCounter.new()
	OS.add_logger(errors)
	var only: Array = []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=").split(",",false)
	for section in SECTIONS:
		if not only.is_empty() and not only.has(section):continue
		var before := failures
		var errors_before := errors.count
		var begin := Time.get_ticks_msec()
		call(section)
		if errors.count>errors_before:
			failures += errors.count-errors_before
			printerr("FAIL: %s raised %d engine/script errors" % [section,errors.count-errors_before])
		print("SECTION %s: %d failures, %d ms" % [section,failures-before,Time.get_ticks_msec()-begin])
	print("RESULT %d checks, %d failures" % [checks,failures])
	quit(1 if failures>0 else 0)

## 校验、出兵、残兵、胜负、AI、镜像公平、重放、克制与压力测试。
func _core() -> void:
	var sim = bare()
	var grid: int = int(sim.rules.columns * sim.rules.rows)
	var start: int = int(sim.rules.start_minerals)
	check(sim.minerals==[start,start],"both sides start with start_minerals")
	var too_many: int = start/int(DUMMY.cost)+1
	check(sim.submit_formation(0,formation("dummy",too_many))!="" and sim.formations[0].is_empty() and sim.minerals[0]==start,"reject over minerals without partial purchase")
	check(sim.submit_formation(0,[{"kind":"dummy","cell":0},{"kind":"rifle","cell":0}])!="","reject duplicate cell")
	check(sim.submit_formation(0,[{"kind":"dummy","cell":grid}])!="","reject out of range")
	check(sim.submit_formation(0,[{"kind":"dummy","cell":1.5}])!="","reject fractional cell")
	check(sim.submit_formation(0,[{"kind":"unknown","cell":0}])!="","reject unknown unit")
	check(sim.submit_formation(0,[])=="","allow empty formation")
	# 开局资金只够两个假人；两队用同一校验器与同一阵容。
	var roster: Array = formation("dummy",start/int(DUMMY.cost))
	for team in range(2):
		check(sim.submit_formation(team,roster)=="","same validator team %d" % team)
	check(sim.minerals==[0,0],"roster spends all start minerals")
	check(not sim.get_snapshot(0).has("formations") and sim.get_snapshot(0).minerals==0,"snapshot hides opponent roster and minerals")
	var first_wave: int = int(float(sim.rules.first_wave_seconds)*float(sim.rules.tick_rate))
	ticks(sim,first_wave-1)
	check(sim.units.is_empty() and sim.wave==0,"no spawn before first_wave_seconds")
	sim.step()
	check(sim.wave==1 and sim.units.size()==roster.size()*2,"simultaneous first wave")
	# 首波这一步已经结算当步收入，总次数为 floor(首波tick/收入间隔)。
	var income_ticks: int = int(float(sim.rules.economy.income_seconds)*float(sim.rules.tick_rate))
	var paid: int = (first_wave/income_ticks)*sim.economy.base_income(0)
	check(sim.minerals==[paid,paid],"timed income accrues independently of waves")
	var id: int = sim.units[0].id
	sim.submit_formation(0,[])
	check(sim.units[0].id==id and sim.last_formations[0].size()==roster.size(),"editing leaves battlefield intact")
	check(sim.minerals[0]==paid,"cancelling deployed units refunds nothing")
	check(sim.journal.waves[0].formations[0].size()==roster.size() and sim.journal.actions.size()==roster.size()*3,"journal records waves and every buy/sell")
	ticks(sim,sim.wave_ticks())
	check(sim.wave==2 and sim.units.size()>=roster.size() and sim.last_formations[0].is_empty() and sim.last_formations[1].size()==roster.size(),"permanent roster respawns every wave")
	# 寿命为可选规则：默认 0 不撤离；配置为 90 秒时精确检查前一刻和刚到 90 秒的区别。
	var immortal = bare()
	var veteran: Dictionary = immortal.spawn_unit(0,"dummy",field(-40,0))
	veteran.born = -100000
	immortal.step()
	check(immortal.units.size()==1,"default rules never expire units")
	var lifetime = bare(42,{"unit_lifetime":90})
	var survivor: Dictionary = lifetime.spawn_unit(0,"dummy",field(-40,0))
	survivor.born = -1798
	lifetime.step()
	check(lifetime.units.size()==1,"survivor retained before expiry")
	lifetime.step()
	check(lifetime.units.is_empty(),"optional expiry exactly 90 seconds")
	var retained = bare()
	retained.spawn_unit(0,"dummy",field(-40,0))
	retained.tick=retained.next_wave_tick-1
	retained.minerals[0]=1000
	retained.submit_formation(0,formation("dummy",1))
	retained.step()
	check(retained.units.size()==2 and retained.units[0].id==1,"next wave retains survivors")
	# 同时摧毁基地必须判平，不能因为某队先被处理就先判负。
	var draw = bare()
	draw.bases=[1.0,1.0]
	for team in range(2):
		draw.spawn_unit(team,"rifle",draw.base_pos(1-team)+Vector2(-4.0 if team==0 else 4.0,0))
	ticks(draw,40)
	check(draw.finished and draw.winner==-1 and draw.bases==[0.0,0.0],"simultaneous base destruction draws")
	var mutual = bare()
	for team in range(2):
		mutual.spawn_unit(team,"rifle",field(-2.0 if team==0 else 2.0,0)).hp = 1
	var guard := 0
	while mutual.units.size()==2 and guard<100:
		mutual.step()
		guard+=1
	check(mutual.units.is_empty() and mutual.kills==[1,1],"simultaneous lethal attacks both fire")
	var commander = AI.new()
	for minerals in [0,50,600,900,1200,5000]:
		check(sim.validate_formation(commander.choose(Catalog.starter(),minerals),minerals)=="","AI obeys minerals and grid %d" % minerals)
	# 镜像公平测试：相同配置放在两侧，击杀数与基地状态应保持一致。
	var mirror = bare(42,{"start_minerals":2000})
	mirror.submit_formation(0,Catalog.starter())
	mirror.submit_formation(1,Catalog.starter())
	ticks(mirror,first_wave+1200)
	check(mirror.kills[0]+mirror.kills[1]>0,"mirror battle actually fights")
	check(is_equal_approx(mirror.bases[0],mirror.bases[1]) and mirror.kills[0]==mirror.kills[1],"mirror battle has no side advantage")
	var replay = bare(42,{"start_minerals":2000})
	replay.submit_formation(0,Catalog.starter())
	replay.submit_formation(1,Catalog.starter())
	ticks(replay,first_wave+1200)
	check(replay.get_snapshot()==mirror.get_snapshot(),"same inputs reproduce same simulation")
	_counter("ghost","dummy",1500,"ghost vs armored ground")
	_counter("rifle","swarm",600,"rifle vs light")
	_counter("mortar","swarm",1700,"splash vs swarm")
	_counter("ultralisk","rifle",1800,"ultralisk armor vs rifles")
	_counter("mortar","marauder",1700,"siege outranges marauders")
	_counter("hellbat","zergling",900,"flame vs light melee")
	_counter("immortal","roach",1500,"immortal vs heavy")
	_counter("viking","liberator",2400,"viking vs heavy air")
	# 压力测试使用 200 个高血量单位，避免测试过程中快速减员；这个测试不测画面 FPS。
	var stress = bare()
	for team in range(2):
		for i in range(100):
			var u: Dictionary = stress.spawn_unit(team,"dummy",field((-12.0 if team==0 else 2.0)+(i%10)*1.1,-25.0+(i/10)*5.0))
			u.hp=1000000.0
	var begin := Time.get_ticks_usec()
	ticks(stress,600)
	var elapsed: float = float(Time.get_ticks_usec()-begin)/1000.0
	print("PERF 200 units, 600 ticks: %.2f ms total, %.3f ms/tick" % [elapsed,elapsed/600.0])

## 战场中心附近的坐标（格）；测试统一以中心为原点摆放单位，避免依赖出生点和基地位置。
func field(dx: float, dy: float) -> Vector2:
	return Vector2(98.0+dx,59.0+dy)

## 让两个等预算单兵种编队作战（每份按 spawn_count 出生），交换左右位置再测一次，排查阵营顺序优势。
func _counter(a: String, b: String, budget: int, label: String) -> void:
	var outcomes: Array = []
	for reverse in range(2):
		var sim = bare(42,{"races":["terran","terran"]})
		var sides: Array = [[a,reverse],[b,1-reverse]]
		for side in sides:
			var stats: Dictionary = sim.catalog[side[0]]
			var count: int = (budget/int(stats.cost))*maxi(1,int(stats.get("spawn_count",1)))
			var x: float = -7.0 if int(side[1])==0 else 7.0
			for i in range(count):
				sim.spawn_unit(int(side[1]),side[0],field(x+(-1.0 if int(side[1])==0 else 1.0)*float(i/4)*1.6,-2.4+float(i%4)*1.6))
		ticks(sim,1200)
		var a_survivors:=0
		var b_survivors:=0
		for unit in sim.units:
			if unit.team==reverse:a_survivors+=1
			else:b_survivors+=1
		outcomes.append([a_survivors,b_survivors])
	# 胜负属于平衡结论（见 PROJECT_BACKLOG G05/G06），只打印供平衡评审；规则层只要求换边结果完全一致。
	check(outcomes[0]==outcomes[1],label+" matchup is identical after swapping sides")
	print("COUNTER %s (budget %d): %s %s" % [label,budget,str(outcomes[0]),"A wins" if outcomes[0][0]>0 and outcomes[0][1]==0 else "A does not win"])

## 发现边界、追击重选、实际开火锁定、冷却保持及失效后的重新索敌。
func _targeting() -> void:
	_low_threat_targeting()
	for kind in Catalog.units():
		var boundary = bare()
		var observer = boundary.spawn_unit(0, kind, field(0,0))
		var search: Dictionary = boundary._search_stats(observer)
		var enemy_kind: String = "liberator" if search.get("target_layers",["ground"]) == ["air"] else "dummy"
		var enemy = boundary.spawn_unit(1, enemy_kind, field(30,0))
		boundary._build_buckets()
		# 发现半径 = 搜索射程（从边缘量的近战加双方体积）× 150%，再经技能修正。
		var reach: float = float(search.range)
		if bool(search.get("range_from_edge",false)):
			reach += boundary.body_radius(observer)+boundary.max_body_radius
		var radius: float = boundary.skill_system.discovery_radius(boundary,observer,reach*1.5)
		# Vector2 为 32 位浮点，边界两侧各留极小余量。
		enemy.pos = observer.pos+Vector2(radius-0.001,0)
		boundary._build_buckets()
		check(boundary._target(observer).get("id",0)==enemy.id,kind+" discovers at 150% range")
		enemy.pos.x += 0.011
		boundary._build_buckets()
		check(boundary._target(observer).is_empty(),kind+" ignores beyond discovery range")
	var sim = bare()
	# 静止、无攻击、高生命敌人用于隔离索敌行为，避免移动或死亡干扰测试。
	tune(sim,"dummy",{"speed":0,"damage":0,"hp":10000})
	var range_rifle: float = float(sim.catalog.rifle.range)
	var shooter = sim.spawn_unit(0,"rifle",field(0,0))
	var first = sim.spawn_unit(1,"dummy",field(range_rifle*1.4,0))
	sim.step()
	check(shooter.pos.x>field(0,0).x and shooter.locked_target_id==0,"pursuit moves without locking")
	var closer = sim.spawn_unit(1,"dummy",shooter.pos+Vector2(range_rifle*0.8,0))
	shooter.cooldown = 1.0
	sim.step()
	check(shooter.locked_target_id==0 and closer.hp==10000,"in range before first shot stays unlocked")
	shooter.cooldown = 0.0
	ticks(sim,strike_ticks(sim,"rifle"))
	check(shooter.locked_target_id==closer.id and closer.hp<10000,"first shot locks newly closer target")
	first.pos = shooter.pos+Vector2(range_rifle*0.4,0)
	var original_hp: float = first.hp
	sim.step()
	check(shooter.locked_target_id==closer.id,"cooldown preserves lock despite closer enemy")
	shooter.cooldown = 0.0
	var locked_hp: float = closer.hp
	ticks(sim,strike_ticks(sim,"rifle"))
	check(first.hp==original_hp and closer.hp<locked_hp,"subsequent shot retains target")
	# 锁定目标仍在发现范围，却已离开攻击范围：必须释放并重新选择。
	closer.pos = shooter.pos + Vector2(range_rifle*1.45,0)
	shooter.cooldown = 0.0
	ticks(sim,strike_ticks(sim,"rifle"))
	check(shooter.locked_target_id==first.id and first.hp<original_hp,"leaving attack range triggers reselection")
	first.hp = 1
	shooter.cooldown = 0.0
	ticks(sim,strike_ticks(sim,"rifle"))
	check(not sim.units.has(first),"locked target killed")
	closer.pos = shooter.pos + Vector2(range_rifle*0.8,0)
	shooter.cooldown = 0.0
	ticks(sim,strike_ticks(sim,"rifle"))
	check(shooter.locked_target_id==closer.id,"dead target replaced")
	sim.rules.unit_lifetime = 90
	closer.born = sim.tick - int(sim.rules.unit_lifetime * sim.rules.tick_rate)
	sim.step()
	check(shooter.locked_target_id==0,"expired target releases lock")
	# 雷神：对地固定用重锤炮，目标换成空中时立即换到默认对空模式，无需换弹等待。
	var hammer = bare()
	tune(hammer,"dummy",{"speed":0,"damage":0,"hp":10000})
	tune(hammer,"liberator",{"speed":0,"damage":0,"hp":10000})
	var thor_modes: Array = hammer.catalog.thor.skills.weapon_switch.weapons
	var thor = hammer.spawn_unit(0,"thor",field(0,0))
	var walker = hammer.spawn_unit(1,"dummy",field(5,0))
	ticks(hammer,strike_ticks(hammer,"thor",2)+2)
	check(int(thor.get("weapon_index",-1))==2 and walker.hp==10000-2*hammer.expected_damage(thor_modes[2],walker),"thor uses two-hit ground cannon on ground")
	hammer.units.erase(walker)
	var flyer = hammer.spawn_unit(1,"liberator",field(6,0))
	thor.cooldown = 0
	var air_events: Array = []
	for i in range(strike_ticks(hammer,"thor",0)+2):
		air_events.append_array(hammer.step())
	check(int(thor.weapon_index)==0 and flyer.hp<10000 and not air_events.any(func(e): return e.type=="weapon_switch"),"thor swaps to default anti-air mode instantly")
	check(is_equal_approx(float(10000-flyer.hp),2*hammer.expected_damage(thor_modes[0],flyer)),"anti-air shells add heavy bonus minus armor per hit")

## 一轮出手到最后一段命中所需的步数（前摇 + 出手时长 + 定时弹道），用于不依赖具体数值地等待命中。
func strike_ticks(sim, kind: String, mode: int = -1) -> int:
	var weapon: Dictionary = sim.definitions[kind].primary_weapon_data
	if mode>=0:weapon=sim.catalog[kind].skills.weapon_switch.weapons[mode]
	var flight: float = float(weapon.delivery.get("seconds",0)) if str(weapon.delivery.get("flight",""))=="fixed" else 0.0
	return ceili((float(weapon.windup)+float(weapon.attack_duration)+flight)*float(sim.rules.tick_rate)-0.0001)+1

## 测试专用：修改兵种参数后重建模板，使移动、武器（含全部 attack_modes）都使用新值。
func tune(sim, kind: String, fields: Dictionary) -> void:
	var data: Dictionary = sim.catalog[kind].duplicate(true)
	for key in fields:
		data[key] = fields[key]
		for mode in data.get("attack_modes",[]):
			if mode.has(key) or key in ["damage","interval","range"]:mode[key]=fields[key]
	sim.definitions[kind] = Catalog.UnitDefinition.new(kind,data,sim.rules)
	sim.catalog[kind] = sim.definitions[kind].to_data()

## 幽灵的隐身、范围电磁脉冲和每名一次的狙杀均从实际战斗入口验证。
func _ghosts() -> void:
	var vision = bare()
	var rifle = vision.spawn_unit(0,"rifle",field(0,0))
	var hidden = vision.spawn_unit(1,"ghost",field(4,0))
	vision._build_buckets()
	check(not vision.catalog.has("agent") and vision.catalog.ghost.name=="幽灵","only Ghost is registered")
	check(vision.is_visible_to(1,hidden) and vision._target(rifle).is_empty(),"friendly Ghost is visible and enemy rifle cannot acquire it")
	vision.reveal_unit(hidden,0.5)
	check(vision._target(rifle).get("id")==hidden.id,"revealed Ghost can be acquired")
	rifle.locked_target_id=hidden.id
	vision.tick+=ceili(0.5*float(vision.rules.tick_rate))
	check(vision._target(rifle).is_empty() and rifle.locked_target_id==0,"an existing lock is lost at reveal expiry")
	vision.spawn_unit(0,"protoss_photon_cannon",rifle.pos)
	vision._build_buckets()
	check(vision._target(rifle).get("id")==hidden.id,"nearby allied detector enables the rifle to see the Ghost")

	# 三个目标挤在同一落点，其中只有一个可见敌人时不会发射，友军不计入施放阈值。
	var emp = bare()
	tune(emp,"ghost",{"speed":0,"energy_regen":0,"damage":0,"bonus":{}})
	tune(emp,"dummy",{"hp":500,"speed":0,"damage":0,"energy":150,"initial_energy":120,
		"energy_regen":0,"shield":70,"shield_regen":0,"collision_radius":0.1})
	var caster = emp.spawn_unit(0,"ghost",field(0,0))
	var first = emp.spawn_unit(1,"dummy",field(8.5,0))
	var ally = emp.spawn_unit(0,"dummy",field(8.5,0.3))
	var unseen = emp.spawn_unit(1,"ghost",field(8.5,-0.3))
	caster.energy=200
	unseen.energy=0
	unseen.hp=100
	ticks(emp,2)
	check(caster.energy==200 and first.shield==70,"a friendly and a cloaked contact do not satisfy EMP's two-enemy trigger")
	var second = emp.spawn_unit(1,"dummy",field(8.5,0.6))
	wait_until(emp,func(): return second.shield==0,40)
	check(caster.energy==170 and first.shield==0 and second.shield==0 and first.energy==20 and second.energy==20,"one EMP costs 30 and drains up to 100 shield and energy per enemy")
	check(first.hp==500 and second.hp==500 and ally.shield==70 and ally.energy==120,"EMP shield overflow spares health and allies")
	check(emp.is_visible_to(0,unseen),"EMP reveals a hidden enemy caught in its area")

	var aim = bare()
	tune(aim,"ghost",{"speed":0,"energy_regen":0,"damage":0,"bonus":{}})
	tune(aim,"marauder",{"hp":400,"armor":300,"speed":0,"damage":0,"skills":{}})
	var sniper = aim.spawn_unit(0,"ghost",field(0,0))
	sniper.energy=200
	var too_small = aim.spawn_unit(1,"marauder",field(8.5,-1))
	too_small.hp=119
	var machine = aim.spawn_unit(1,"dummy",field(8.5,1))
	ticks(aim,3)
	check(sniper.energy==200 and machine.hp==aim.catalog.dummy.hp,"no snipe against low-life biological or mechanical targets")
	var victim = aim.spawn_unit(1,"marauder",field(8.5,0))
	aim.step()
	check(victim.hp==400,"snipe channels before damaging its target")
	wait_until(aim,func(): return victim.hp<400,60)
	check(victim.hp==230 and sniper.energy==150,"snipe deals 170 through armor for 50 energy")
	var replacement = aim.spawn_unit(1,"marauder",victim.pos+Vector2(0,2))
	ticks(aim,80)
	check(victim.hp==230 and replacement.hp==400 and sniper.energy==150,"only one snipe per Ghost despite spare energy")
	# 新出场的幽灵有独立充能。引导期间丢失目标返还能量，充能仍然耗尽。
	var next_sniper = aim.spawn_unit(0,"ghost",field(0,0))
	aim.step()
	var cast: Dictionary = next_sniper.skill_states.snipe
	check(cast.has("target_id") and int(cast.charges)==0,"new Ghost starts its own snipe")
	if cast.has("target_id"):
		aim.units.erase(aim.by_id[int(cast.target_id)])
		aim.step()
		check(next_sniper.energy==200 and int(next_sniper.skill_states.snipe.charges)==0 and not next_sniper.has("channeling_skill"),"aborted snipe refunds energy without rearming the charge")

## 治疗、冷却、上限、阵营与前排安全站位，双方方向均需一致。
## 医疗兵为持续光束：首个病人无切换等待，每 tick_interval 秒完整结算一次 healing。
func _medics() -> void:
	for team in range(2):
		var sim = bare()
		tune(sim,"dummy",{"speed":0,"damage":0})
		var heal: float = float(sim.definitions.medic.primary_weapon_data.healing)
		var pulse: int = ceili(float(sim.definitions.medic.primary_weapon_data.delivery.tick_interval)*float(sim.rules.tick_rate))
		var direction: float = 1 if team == 0 else -1
		var medic = sim.spawn_unit(team,"medic",field(0,0))
		var ally = sim.spawn_unit(team,"dummy",field(direction*2.5,0))
		ally.hp = 200
		var enemy = sim.spawn_unit(1-team,"dummy",field(direction*1.5,0))
		enemy.hp = 100
		var beams := false
		for i in range(pulse):
			sim.step()
			beams = beams or sim.active_beams.any(func(b): return bool(b.healing) and int(b.target_id)==ally.id)
		check(ally.hp==200+heal and enemy.hp==100 and medic.hp==float(sim.catalog.medic.hp),"medic only heals injured ally %d" % team)
		check(beams,"healing beam shown on patient %d" % team)
		sim.step()
		check(ally.hp==200+heal,"healing waits for the next pulse")
		check(float(medic.pos.x)*direction<field(0,0).x*direction,"medic retreats from nearby enemy")
		sim.units.erase(enemy)
		ally.hp=479
		ticks(sim,pulse)
		check(ally.hp==480,"healing capped at max hp")
		medic.hp=50
		sim.step()
		check(medic.hp==50 and not sim.active_beams.any(func(b): return bool(b.healing)),"no self healing or healing full ally")
		# 医疗兵误放在前排时主动后撤；战斗单位消失后继续退向己方出兵点。
		medic.pos=ally.pos+Vector2(direction*2,0)
		var before: float = medic.pos.x
		sim.step()
		check(float(medic.pos.x)*direction<before*direction,"medic moves behind frontline")
		sim.units.erase(ally)
		before=medic.pos.x
		sim.step()
		var base_hp: float = float(sim.rules.base_hp)
		check(float(medic.pos.x)*direction<before*direction and sim.bases==[base_hp,base_hp],"isolated medic retreats and never attacks base")
	var priority = bare()
	tune(priority,"dummy",{"speed":0,"damage":0})
	tune(priority,"rifle",{"speed":0,"damage":0,"skills":{}})
	tune(priority,"medic",{"speed":0})
	var heal: float = float(priority.definitions.medic.primary_weapon_data.healing)
	var pulse: int = ceili(float(priority.definitions.medic.primary_weapon_data.delivery.tick_interval)*float(priority.rules.tick_rate))
	var switch_wait: int = ceili(float(priority.definitions.medic.primary_weapon_data.delivery.switch_delay)*float(priority.rules.tick_rate))
	var healer=priority.spawn_unit(0,"medic",field(0,0))
	var tank=priority.spawn_unit(0,"dummy",field(2,0))
	var rifle=priority.spawn_unit(0,"rifle",field(1.8,0.8))
	tank.hp=240
	rifle.hp=20
	ticks(priority,pulse)
	check(rifle.hp==20+heal and tank.hp==240,"heal lowest health ratio, not largest missing hp")
	rifle.pos=field(8,0)
	ticks(priority,switch_wait+pulse)
	check(rifle.hp==20+heal and tank.hp==240+heal,"out of range ally cannot be healed")
	# 持续光束保持当前病人，即使更低比例的友军回到射程内也不频繁换人。
	rifle.pos=field(1.8,0.8)
	rifle.hp=10
	ticks(priority,pulse)
	check(rifle.hp==10 and tank.hp==240+heal*2,"beam keeps current patient while it is still injured")
	tank.hp=480
	rifle.hp=float(priority.catalog.rifle.hp)
	var support=priority.spawn_unit(0,"medic",field(-0.5,0))
	support.hp=10
	ticks(priority,switch_wait+pulse)
	check(support.hp==10+heal,"medic can heal another medic")
	# 两个治疗同时生效，过量治疗不能抵消本步本应致死的伤害：先按上限封顶再扣伤害。
	var lethal=bare()
	tune(lethal,"rifle",{"speed":0,"damage":0,"skills":{}})
	tune(lethal,"medic",{"speed":0})
	var hit: float = float(lethal.catalog.rifle.hp)+float(lethal.catalog.rifle.armor)+2
	tune(lethal,"dummy",{"speed":0,"damage":hit,"interval":5.0,"range":3.0})
	var victim=lethal.spawn_unit(0,"rifle",field(0,0))
	victim.hp=float(lethal.catalog.rifle.hp)-1
	lethal.spawn_unit(0,"medic",field(-2,-1))
	lethal.spawn_unit(0,"medic",field(-2,1))
	var attacker=lethal.spawn_unit(1,"dummy",field(2.5,0))
	# 攻击者出手后 2 步命中；令命中恰好落在两名医疗兵的第一次治疗结算步。
	attacker.cooldown=float(pulse-2)/float(lethal.rules.tick_rate)
	var died_at := -1
	var healed_that_step := false
	for i in range(pulse+2):
		lethal.step()
		if died_at<0 and not lethal.units.has(victim):
			died_at=lethal.tick
			healed_that_step=lethal.active_beams.filter(func(b): return int(b.target_id)==victim.id).size()==2
	check(died_at==pulse and healed_that_step,"two heals and a lethal hit resolve on the same step")
	check(not lethal.units.has(victim),"overhealing cannot act as a shield")
	var ai=AI.new()
	var support_formation: Array=ai.buy_list([],[],2000,0)
	check(support_formation.any(func(s): return s.kind=="medivac" and int(s.cell) % int(lethal.rules.columns)==0),"AI buys medivac in rear column")
	check(not support_formation.any(func(s):return s.kind=="medic"),"AI never buys dormant medic")
	check(lethal.validate_formation(support_formation,2000)=="","AI support formation within budget")

## 寡妇雷只在实际发射后显形；按武器攻击时钟重新隐形。
func _mine_cloak() -> void:
	var sim = bare()
	tune(sim,"dummy",{"speed":0,"damage":0,"hp":1000})
	var mine = sim.spawn_unit(0,"widow_mine",field(0,0))
	var target = sim.spawn_unit(1,"dummy",field(3,0))
	check(not sim.is_cloaked(mine),"surface mine is visible")
	wait_until(sim,func(): return mine.siege_state=="deploying",20)
	check(mine.siege_state=="deploying" and not sim.is_cloaked(mine),"unfinished burrow grants no mine cloak")
	wait_until(sim,func(): return mine.siege_state=="deployed",20)
	check(mine.attack_phase=="firing" and not sim.is_visible_to(1,mine),"aiming mine stays hidden until launch")
	mine.interference_until_tick=sim.tick+2
	sim.step()
	check(not mine.attack_emitted and sim.projectiles.is_empty() and sim.is_cloaked(mine),"cancel before launch keeps the mine hidden")
	wait_until(sim,func(): return not sim.projectiles.is_empty(),20)
	check(not sim.projectiles.is_empty() and sim.projectiles[0].cloaked,"mine projectile retains the cloaked shot for bunker radar")
	check(mine.cooldown>0 and not sim.is_cloaked(mine) and sim.is_visible_to(1,mine),"actual launch reveals the mine before impact")
	mine.cooldown=2.0/float(sim.rules.tick_rate)
	sim.step()
	check(sim.is_visible_to(1,mine),"mine remains visible on the last tick of cooldown")
	sim.step()
	check(not sim.is_visible_to(1,mine),"mine cloaks as soon as the next attack is ready")
	sim.units.erase(target)
	sim.step()
	check(mine.siege_state=="packing" and not sim.is_cloaked(mine),"a ready mine loses cloak when emerging")

## 架设与收起按模拟时间推进；未确认前保持移动形态（可用移动炮），架设后换攻城炮与架设护甲。
func _siege() -> void:
	_mine_cloak()
	for team in range(2):
		var sim=bare()
		tune(sim,"dummy",{"speed":0,"damage":0,"hp":1000})
		tune(sim,"rifle",{"speed":0,"damage":0,"hp":1000,"skills":{}})
		var config: Dictionary=sim.catalog.mortar.skills.deployment
		var siege_weapon: Dictionary=config.weapon
		var rate: float=float(sim.rules.tick_rate)
		var scan: int=ceili(float(config.scan_seconds)*rate)
		var deploy: int=ceili(float(config.deploy_seconds)*rate)
		var pack: int=ceili(float(config.pack_seconds)*rate)
		var cycle: int=roundi((float(siege_weapon.attack_duration)+float(siege_weapon.interval))*rate)
		var forward: float = 1 if team==0 else -1
		var far: float=float(siege_weapon.range)*0.85
		var gone: float=float(siege_weapon.range)*float(config.hold_range_multiplier)+1.0
		var gun=sim.spawn_unit(team,"mortar",field(0,0))
		var heavy=sim.spawn_unit(1-team,"dummy",field(forward*far,0))
		var light=sim.spawn_unit(1-team,"rifle",field(forward*(far+0.5),0.8))
		var friend=sim.spawn_unit(team,"dummy",field(forward*(far+0.3),-0.5))
		sim.step()
		check(gun.siege_state=="mobile" and gun.locked_target_id==0,"first scan does not deploy")
		check(float(gun.pos.x)*forward>field(0,0).x*forward,"unconfirmed tank keeps advancing in mobile mode")
		ticks(sim,scan)
		check(gun.siege_state=="deploying" and gun.locked_target_id==0,"same enemy on next scan begins setup without firing lock")
		var initial: Vector2=gun.pos
		ticks(sim,deploy-1)
		check(gun.pos==initial and heavy.hp==1000 and light.hp==1000,"setup blocks movement and early firing")
		sim.step()
		check(gun.siege_state=="deployed","setup completes after deploy_seconds")
		var waited := wait_until(sim,func(): return heavy.hp<1000,20)
		# 轻甲旁兵距落点约 0.94 格，按中圈 50% 计算后再扣护甲。
		var light_hit := 52.0 * 0.5 - float(sim.catalog.rifle.armor)
		check(waited>0 and heavy.hp==1000-sim.expected_damage(siege_weapon,heavy) and is_equal_approx(light.hp,1000-light_hit),"first deployed shot: siege damage + heavy bonus, reduced splash to light")
		check(friend.hp==1000 and gun.locked_target_id==heavy.id,"splash ignores friends and locks main target")
		check(sim.expected_damage({"damage":10},gun)==10-float(config.armor_override),"deployed tank uses armor_override")
		var first_hp: float=heavy.hp
		ticks(sim,cycle-1)
		check(heavy.hp==first_hp and gun.pos==initial,"deployed cooldown blocks early shot and movement")
		sim.step()
		check(heavy.hp<first_hp,"deployed second shot respects attack duration plus interval")
		# 目标仍在发现范围内，却离开 120% 保持距离，必须收起，不能边架设边追击。
		heavy.pos=gun.pos+Vector2(forward*gone,0)
		light.pos=gun.pos+Vector2(forward*(gone+0.5),0.8)
		sim.step()
		check(gun.siege_state=="packing" and gun.locked_target_id==0,"out of range releases lock and starts packing")
		ticks(sim,pack-1)
		check(gun.pos==initial and gun.siege_state=="packing","packing blocks movement")
		sim.step()
		check(gun.siege_state=="mobile" and gun.pos==initial,"packing completes after full duration")
		sim.step()
		check(float(gun.pos.x)*forward>initial.x*forward,"mobile tank resumes pursuit")
		# 转换期间新敌人出现也不能跳过收起/架设时间。
		heavy.pos=gun.pos+Vector2(forward*far,0)
		check(wait_until(sim,func(): return gun.siege_state=="deploying",scan*2+2)>0,"returning target requires new setup")
		heavy.pos=gun.pos+Vector2(forward*gone,0)
		sim.step()
		check(gun.siege_state=="packing","lost target during setup triggers packing")
		heavy.pos=gun.pos+Vector2(forward*far,0)
		var before: float=heavy.hp
		ticks(sim,pack)
		check(gun.siege_state=="mobile" and heavy.hp==before,"target returning during packing cannot fire")
		check(wait_until(sim,func(): return gun.siege_state=="deploying",scan*2+2)>0,"returning target starts another setup")
		ticks(sim,deploy-1)
		check(heavy.hp==before,"new setup cannot fire early")
		wait_until(sim,func(): return heavy.hp<before,deploy)
		check(heavy.hp==before-sim.expected_damage(siege_weapon,heavy),"new setup fires when complete")
		# 已架设时目标消失，只要另一个目标仍在射程内就直接转火。
		sim.units.erase(heavy)
		light.pos=gun.pos+Vector2(forward*far,0)
		var stayed := true
		for i in range(cycle+10):
			sim.step()
			stayed = stayed and gun.siege_state=="deployed"
			if gun.locked_target_id==light.id:break
		check(stayed and gun.locked_target_id==light.id,"deployed gun reacquires without unnecessary setup")
	var base=bare()
	var base_config: Dictionary=base.catalog.mortar.skills.deployment
	var reach: float=float(base_config.weapon.range)+float(base.rules.layout.base_radius)-1.0
	var siege=base.spawn_unit(0,"mortar",base.base_pos(1)-Vector2(reach,0))
	base.step()
	ticks(base,ceili(float(base_config.deploy_seconds)*float(base.rules.tick_rate))-1)
	var full: float=float(base.rules.base_hp)
	check(base.bases[1]==full,"base attack also requires setup")
	wait_until(base,func(): return base.bases[1]<full,30)
	var regen_tick: float=float(base.rules.base_regen_per_second)/float(base.rules.tick_rate)
	check(is_equal_approx(base.bases[1],full-float(base_config.weapon.damage)+regen_tick) and siege.siege_state=="deployed","deployed tank attacks base; base regenerates in the same step")
	# 受伤坦克在完成架设前仍可被射程内的陆战队员击杀。
	var ambush=bare()
	var fragile=ambush.spawn_unit(0,"mortar",field(0,0))
	fragile.hp=1
	ambush.spawn_unit(1,"rifle",field(4,0))
	ticks(ambush,10)
	check(not ambush.units.has(fragile),"rifle ambush kills wounded tank before setup")

## 攻城炮的三圈半径比原图扩大 30%，主目标只受直击的体型阈值独立判定。
func _siege_splash() -> void:
	var config = bare()
	var weapon: Dictionary = config.catalog.mortar.skills.deployment.weapon
	for sample in [[0.60931, 1.0], [0.60932, 0.5], [1.01556, 0.5], [1.01557, 0.25], [1.625, 0.25], [1.62501, 0.0]]:
		check(WeaponDefinition.splash_damage_multiplier(weapon, sample[0]) == sample[1],
			"siege splash multiplier at distance %s" % sample[0])

	# 宝库是普通地面建筑，和单位用同一半径条件；命中后额外检查友方和空中目标。
	for test_case in [["dummy", 1.249, true], ["dummy", 1.25, false], ["treasury", 1.0, true], ["treasury", 1.5, false]]:
		var kind: String = test_case[0]
		var radius: float = test_case[1]
		var explodes: bool = test_case[2]
		for remove_target in [false, true]:
			var sim = bare()
			tune(sim, "mortar", {"primary_mode":"siege_cannon", "skills":{}, "speed":0})
			tune(sim, kind, {"hp":1000, "shield":0, "health_regen":0, "armor":0,
				"collision_radius":radius, "speed":0, "damage":0})
			tune(sim, "rifle", {"hp":1000, "armor":3, "speed":0, "damage":0, "skills":{}})
			tune(sim, "marauder", {"hp":1000, "armor":3, "collision_radius":1.5, "speed":0, "damage":0, "skills":{}})
			tune(sim, "viking", {"hp":1000, "speed":0, "damage":0, "skills":{}})
			var gun = sim.spawn_unit(0, "mortar", field(0,0))
			var center := field(10,0)
			var main = sim.spawn_unit(1, kind, center)
			# 三名旁兵分别站在每圈比原图多覆盖的范围里。
			var near = sim.spawn_unit(1, "rifle", center + Vector2(0.55,0))
			var middle = sim.spawn_unit(1, "marauder", center + Vector2(0.9,0))
			var far = sim.spawn_unit(1, "rifle", center + Vector2(1.45,0))
			var outside = sim.spawn_unit(1, "rifle", center + Vector2(1.65,0))
			var ally = sim.spawn_unit(0, "rifle", center + Vector2(0,0.3))
			var air = sim.spawn_unit(1, "viking", center)
			gun.locked_target_id = main.id
			sim.step()
			var label := "%s radius %.3f, removed %s" % [kind, radius, remove_target]
			check(sim.attack_sequences.any(func(seq): return seq.target_id == main.id), "siege round aims at " + label)
			if remove_target:
				sim.units.erase(main)
			ticks(sim, 12)
			if not remove_target:
				check(main.hp == 915, "single full direct hit including heavy bonus: " + label)
			# 中圈重甲旁兵：(52 + 33) × 50% − 3 = 39.5。其自身体积不屏蔽旁伤。
			check(near.hp == (951 if explodes else 1000) and middle.hp == (960.5 if explodes else 1000)
				and far.hp == (990 if explodes else 1000), "three splash tiers apply before armor: " + label)
			check(outside.hp == 1000 and ally.hp == 1000 and air.hp == 1000,
				"siege blast spares out-of-range, allied and air targets: " + label)

## 推进模拟直到条件成立；返回推进的步数，超过上限仍未成立返回 -1。
func wait_until(sim, condition: Callable, limit: int) -> int:
	for i in range(limit):
		sim.step()
		if condition.call():return i+1
	return -1

## 防止短暂目标导致反复架设：确认同一敌人，以及外圈接近方向。距离按攻城炮射程的比例摆放。
func _siege_scanning() -> void:
	var scan=bare()
	tune(scan,"dummy",{"speed":0})
	var weapon: Dictionary=scan.catalog.mortar.skills.deployment.weapon
	var config: Dictionary=scan.catalog.mortar.skills.deployment
	var reach: float=float(weapon.range)
	var hold: float=reach*float(config.hold_range_multiplier)
	var scan_ticks: int=ceili(float(config.scan_seconds)*float(scan.rules.tick_rate))
	var gun=scan.spawn_unit(0,"mortar",field(0,0))
	var first=scan.spawn_unit(1,"dummy",field(reach*0.9,0))
	scan.spawn_unit(0,"dummy",field(0.6,1.2))
	scan.step()
	check(gun.siege_state=="mobile" and gun.locked_target_id==0,"single transient enemy only observed")
	scan.units.erase(first)
	var second=scan.spawn_unit(1,"dummy",field(reach*0.92,0))
	ticks(scan,scan_ticks)
	check(gun.siege_state=="mobile","different ID on second scan cannot confirm first enemy")
	scan.units.erase(second)
	ticks(scan,scan_ticks)
	scan.spawn_unit(1,"dummy",field(reach*0.93,0))
	ticks(scan,scan_ticks)
	check(gun.siege_state=="mobile","empty scan clears old observations")
	ticks(scan,scan_ticks)
	check(gun.siege_state=="deploying","same enemy across consecutive scans confirms setup")
	var threshold: int=int(config.deploy_enemy_threshold)
	var crowd=bare()
	tune(crowd,"dummy",{"speed":0})
	var artillery=crowd.spawn_unit(0,"mortar",field(0,0))
	for i in range(threshold):
		crowd.spawn_unit(1,"dummy",field(reach*0.9,-1.0+2.0*i))
	crowd.step()
	check(artillery.siege_state=="mobile","exactly threshold enemies still need confirmation")
	crowd.spawn_unit(1,"dummy",field(reach*0.92,0.2))
	crowd.step()
	check(artillery.siege_state=="deploying","more than threshold enemies deploy immediately between scans")
	# 靠近判断采用上一模拟步的位移；双方镜像均须保持架设并最终开火。
	for team in range(2):
		var sim=bare()
		var direction: float=1 if team==0 else -1
		var cannon=sim.spawn_unit(team,"mortar",field(0,0))
		set_skill_state(sim,cannon,"deployment","siege_state","deployed")
		cannon.cooldown=10
		var victim=sim.spawn_unit(1-team,"dummy",field(direction*reach*0.9,0))
		victim.hp=1
		sim.spawn_unit(team,"rifle",field(direction*(reach*0.9-4.0),0))
		var incoming=sim.spawn_unit(1-team,"dummy",field(direction*(hold-0.4),1.7))
		wait_until(sim,func(): return not sim.units.has(victim),20)
		check(not sim.units.has(victim),"ally kills original target")
		sim.step()
		check(cannon.siege_state=="deployed" and cannon.pos==field(0,0),"approaching outer enemy prevents packing after ally kill")
		cannon.cooldown=0
		var held := true
		for i in range(80):
			sim.step()
			held = held and cannon.siege_state=="deployed"
			if cannon.locked_target_id==incoming.id:break
		check(held and cannon.locked_target_id==incoming.id,"held artillery fires when next enemy reaches range")
	# 120% 边界包含接近敌人；静止、远离、切向及超出边界不算接近。Vector2 为 32 位浮点，边界两侧各留极小余量。
	for scenario in ["approaching","stationary","away","tangent","outside"]:
		var sim=bare()
		tune(sim,"dummy",{"speed":0})
		var cannon=sim.spawn_unit(0,"mortar",field(0,0))
		set_skill_state(sim,cannon,"deployment","siege_state","deployed")
		var x: float=hold+0.01 if scenario=="outside" else hold-0.001
		var enemy=sim.spawn_unit(1,"dummy",field(x,0))
		enemy.prev=enemy.pos
		if scenario=="approaching" or scenario=="outside": enemy.prev.x+=0.05
		elif scenario=="away": enemy.prev.x-=0.05
		elif scenario=="tangent": enemy.prev.y-=0.05
		sim.step()
		check(cannon.siege_state==("deployed" if scenario=="approaching" else "packing"),"outer approach check: "+scenario)
	# 架设中也保持相同的外圈判定，避免刚启动就因原目标死亡取消。
	var setup=bare()
	var cannon=setup.spawn_unit(0,"mortar",field(0,0))
	set_skill_state(setup,cannon,"deployment","siege_state","deploying")
	set_skill_state(setup,cannon,"deployment","siege_until_tick",2)
	var enemy=setup.spawn_unit(1,"dummy",field(reach+1.0,0))
	enemy.prev.x+=0.05
	setup.step()
	check(cannon.siege_state=="deploying","approaching enemy preserves ongoing setup")
	setup.step()
	check(cannon.siege_state=="deployed" and cannon.locked_target_id==0,"setup completes while waiting for approaching enemy")

## 技能状态以组件 state 为准（单位字典上的同名字段只是每步发布的副本）；测试需改组件状态。
func set_skill_state(sim, unit: Dictionary, skill: String, key: String, value) -> void:
	sim.skill_system.get_component(unit,skill).state[key]=value
	sim.skill_system.publish(unit)

## 蟑螂只在地表出手。养伤与随队行军的埋地条件独立。
func _burrow_movement() -> void:
	var sim = bare()
	tune(sim, "dummy", {"speed":0, "damage":0, "hp":1000})
	var roach = sim.spawn_unit(0,"roach",field(0,0))
	var target = sim.spawn_unit(1,"dummy",field(3,0))
	var full: float = sim.definitions.roach.max_hp
	var rate: int = sim.rules.tick_rate
	var duration: int = ceili(0.8*rate)
	roach.hp = full*0.15
	sim.step()
	check(roach.burrow_phase=="surface","15 percent exactly does not force a retreat")
	roach.hp = full*0.15-1
	sim.step()
	check(roach.burrow_phase=="digging" and roach.locked_target_id==0,"critical health cancels the current attack")
	ticks(sim,duration-1)
	check(not roach.burrowed and sim.is_visible_to(1,roach),"the roach is visible until the dig is complete")
	sim.step()
	check(roach.burrowed and not sim.is_visible_to(1,roach) and sim.low_threat(roach),"completed dig conceals and lowers threat")
	roach.hp = full*0.8-25
	ticks(sim,rate)
	check(is_equal_approx(roach.hp,full*0.8) and roach.burrowed,"25 HP per second replaces natural recovery")
	sim.step()
	check(roach.burrowed and roach.hp>full*0.8 and target.hp==1000,"80 percent exactly does not start emergence before regeneration")
	sim.step()
	check(roach.burrow_phase=="emerging" and sim.is_visible_to(1,roach) and not sim.low_threat(roach),"healthy roach emerges into nearby combat")
	ticks(sim,duration-1)
	check(roach.attack_phase=="idle" and sim.projectiles.is_empty(),"no underground shots while healing or emerging")
	check(wait_until(sim,func(): return target.hp<1000,rate)>0,"healed roach resumes attacking")
	sim.units.erase(target)
	sim.step()
	check(roach.burrow_phase=="surface","brief gaps between enemies do not restart a dig")
	check(wait_until(sim,func(): return roach.burrowed,rate+duration+2)>0,"disengaged roach returns underground")

	for team in range(2):
		var march = bare()
		var forward := Vector2.RIGHT if team==0 else Vector2.LEFT
		var start := field(0,0)-forward*20
		var traveler = march.spawn_unit(team,"roach",start)
		var hydra = march.spawn_unit(team,"hydralisk",start+Vector2(0,2))
		# 跨过原先出生 1 秒后的自动加速时刻。
		ticks(march,rate+2)
		check(traveler.burrowed and (traveler.pos-start).dot(forward)>0,"the underground unit marches on either side")
		check(is_equal_approx(march._march_speed(traveler),3.0) and is_equal_approx(march._march_speed(hydra),3.0),"hydralisks keep pace with buried roaches without sprinting")
		march.spawn_unit(team,"dummy",start+Vector2(0,4))
		march._build_buckets()
		for member in [traveler,hydra]:
			check(is_equal_approx(march._march_speed(member),march.definitions.dummy.speed),"both marchers match slower nearby allies")
		march.spawn_unit(1-team,"dummy",traveler.pos+forward*5.9)
		march.step()
		check(traveler.burrow_phase=="emerging","a visible ground contact prompts emergence before weapon range")

## 地刺沿开火方向传播到固定长度，每波对每个敌人最多命中一次；出手时长结束才发出。
func _piercers() -> void:
	for team in range(2):
		var sim=bare()
		tune(sim,"dummy",{"speed":0,"damage":0,"hp":1000})
		var weapon: Dictionary=sim.definitions.piercer.primary_weapon_data
		var length: float=float(weapon.delivery.length)
		var half: float=float(weapon.delivery.half_width)
		var forward: float=1 if team==0 else -1
		check(weapon.range==9 and length==9 and is_equal_approx(weapon.delivery.speed,18.5714),"piercer range, line length and doubled travel speed")
		# 中央井与已空的宝库坐标都是行军路点，不能把它们当作敌方基地。
		for waypoint in [sim.economy.center_pos(),sim.layout_pos(1-team,"treasury")]:
			var start: Vector2=waypoint-Vector2(forward*6,0)
			var walker=sim.spawn_unit(team,"piercer",start)
			sim.step()
			check(walker.siege_state=="mobile" and (walker.pos.x-start.x)*forward>0,"empty waypoint never stops the piercer")
			sim.units.erase(walker)
		var gun=sim.spawn_unit(team,"piercer",field(0,0))
		set_skill_state(sim,gun,"deployment","siege_state","deployed")
		var near=sim.spawn_unit(1-team,"dummy",field(forward*2,0))
		var far=sim.spawn_unit(1-team,"dummy",field(forward*7,0))
		var edge=sim.spawn_unit(1-team,"dummy",field(forward*(length-0.001),0))
		var beyond=sim.spawn_unit(1-team,"dummy",field(forward*(length+0.01),0))
		var width_edge=sim.spawn_unit(1-team,"dummy",field(forward*4,half-0.001))
		var outside=sim.spawn_unit(1-team,"dummy",field(forward*5,half+0.01))
		var friend=sim.spawn_unit(team,"dummy",field(forward*3,0))
		var hit: float=sim.expected_damage(weapon,near)
		check(wait_until(sim,func(): return sim.attack_waves.size()==1,20)>1 and near.hp==1000 and far.hp==1000,"piercer launches after attack duration without instant damage")
		check(gun.locked_target_id==near.id and sim.attack_waves[0].length==length,"near target sets direction, not line length")
		var snapshot: Dictionary=sim.get_snapshot()
		snapshot.attack_waves[0].distance=999
		check(sim.attack_waves[0].distance<999,"wave snapshot is independent")
		var behind=sim.spawn_unit(1-team,"dummy",field(-forward*0.5,0))
		check(wait_until(sim,func(): return near.hp<1000,20)>1,"near enemy unharmed before wave arrives")
		check(near.hp==1000-hit and far.hp==1000,"wave reaches near enemy before far enemy")
		# 发射者死亡和原目标死亡都不能取消已经发出的地刺。
		sim.units.erase(gun)
		sim.units.erase(near)
		check(wait_until(sim,func(): return far.hp<1000,40)>1,"far enemy unharmed until travel time elapses")
		check(far.hp==1000-hit,"wave survives shooter and original target removal")
		wait_until(sim,func(): return sim.attack_waves.is_empty(),40)
		check(edge.hp==1000-hit and beyond.hp==1000,"fixed length includes endpoint and excludes beyond it")
		check(width_edge.hp==1000-hit and outside.hp==1000,"line half-width boundary")
		check(friend.hp==1000 and behind.hp==1000,"no friendly fire or damage behind origin")
		check(far.hp==1000-hit and sim.attack_waves.is_empty(),"one hit per victim and completed wave cleaned up")
	var dodge=bare()
	tune(dodge,"dummy",{"speed":0,"damage":0,"hp":1000})
	var gun=dodge.spawn_unit(0,"piercer",field(0,0))
	set_skill_state(dodge,gun,"deployment","siege_state","deployed")
	var target=dodge.spawn_unit(1,"dummy",field(4,0))
	var far=dodge.spawn_unit(1,"dummy",field(9,0))
	wait_until(dodge,func(): return dodge.attack_waves.size()==1,20)
	var origin: Vector2=target.pos
	target.pos=origin+Vector2(0,3)
	dodge.units.erase(gun)
	wait_until(dodge,func(): return dodge.attack_waves.is_empty() or float(dodge.attack_waves[0].distance)>5.0,40)
	var late=dodge.spawn_unit(1,"dummy",origin)
	wait_until(dodge,func(): return dodge.attack_waves.is_empty(),40)
	check(target.hp==1000 and far.hp<1000,"wave does not home; target can dodge while rear enemy is hit")
	check(late.hp==1000,"entering behind passed wave causes no retroactive damage")
	# 本步横穿路径的敌人必须在波前到达时位于线宽内，不能只检查两个端点。
	var wave={"origin":Vector2.ZERO,"direction":Vector2.RIGHT,"distance":0.0,"half_width":0.7}
	check(LineAttack.crosses(wave,Vector2(0.5,1.5),Vector2(0.5,-1.5),1.0),"swept hit catches crossing during tick")
	check(not LineAttack.crosses(wave,Vector2(0.5,2.0),Vector2(0.5,1.0),1.0),"swept hit excludes missed path")
	var setup=bare()
	tune(setup,"dummy",{"speed":0,"damage":0})
	var config: Dictionary=setup.catalog.piercer.skills.deployment
	var rate: float=float(setup.rules.tick_rate)
	var reach: float=setup.catalog.piercer.range
	check(config.deploy_seconds==1.5,"burrow takes 1.5 seconds after confirmation")
	var burrower=setup.spawn_unit(0,"piercer",field(0,0))
	var enemy=setup.spawn_unit(1,"dummy",field(reach,0))
	setup.step()
	check(burrower.siege_state=="mobile" and setup.attack_waves.is_empty(),"burrow uses same two-scan confirmation")
	enemy.pos=field(reach+1,0)
	setup.step()
	check(burrower.siege_state=="mobile" and burrower.siege_scan_ids.is_empty() and burrower.pos.x>field(0,0).x,"losing the last target clears the pending scan and resumes pursuit")
	enemy.pos=burrower.pos+Vector2(reach-0.5,0)
	setup.step()
	check(burrower.siege_state=="mobile","re-entry starts a fresh confirmation")
	ticks(setup,ceili(float(config.scan_seconds)*rate))
	check(burrower.siege_state=="deploying","confirmed piercer starts burrowing")
	var spot: Vector2=burrower.pos
	ticks(setup,ceili(float(config.deploy_seconds)*rate)-1)
	check(setup.attack_waves.is_empty() and burrower.pos==spot,"burrowing forbids early attack and movement")
	check(not setup.is_cloaked(burrower) and setup.is_visible_to(1,burrower),"digging does not hide the piercer early")
	setup.step()
	check(burrower.siege_state=="deployed","burrow completes after deploy_seconds")
	check(setup.is_cloaked(burrower) and setup.is_visible_to(0,burrower) and not setup.is_visible_to(1,burrower),"burrow cloak hides the unit only from enemies")
	var enemy_view: Dictionary=setup.get_snapshot(1)
	check(not enemy_view.units.any(func(u): return u.id==burrower.id),"enemy snapshot omits an undetected burrower")
	check(not enemy_view.attack_sequences.any(func(seq): return seq.source_id==burrower.id),"hidden attack preparations cannot reveal its position")
	check(wait_until(setup,func(): return setup.attack_waves.size()==1,20)>0,"burrowed piercer launches attack")
	check(not setup.attack_waves.is_empty() and setup.attack_waves[0].cloaked and not setup.is_visible_to(1,burrower),"a spine wave carries cloak for bunker radar without breaking concealment")
	var hunter=setup.spawn_unit(1,"rifle",spot+Vector2(0,4))
	ticks(setup,5)
	check(hunter.locked_target_id==0 and burrower.hp==setup.catalog.piercer.hp,"a nearby rifle cannot fire without detection")
	var scout=setup.spawn_unit(1,"overseer",spot+Vector2(0,6))
	check(setup.is_visible_to(1,burrower),"an overseer shares detection with nearby allies")
	wait_until(setup,func(): return burrower.hp<float(setup.catalog.piercer.hp),20)
	check(hunter.locked_target_id==burrower.id and burrower.hp<float(setup.catalog.piercer.hp),"detection allows an ally to lock and damage the piercer")
	setup.units.erase(scout)
	setup.step()
	check(hunter.locked_target_id==0 and not setup.is_visible_to(1,burrower),"losing detection drops the attack lock")
	setup.reveal_unit(burrower,0.1)
	check(setup.is_visible_to(1,burrower) and setup.is_cloaked(burrower),"temporary reveal does not remove burrow cloak")
	ticks(setup,ceili(0.1*rate))
	check(not setup.is_visible_to(1,burrower),"burrow cloak resumes when reveal expires")
	setup.units.erase(enemy)
	setup.units.erase(hunter)
	setup.step()
	check(burrower.siege_state=="packing" and setup.is_visible_to(1,burrower),"starting to emerge removes burrow cloak")
	ticks(setup,ceili(float(config.pack_seconds)*rate)-1)
	check(burrower.pos==spot and burrower.siege_state=="packing","cannot move during emergence")
	setup.step()
	setup.step()
	check(burrower.siege_state=="mobile" and burrower.pos.x>spot.x,"movement resumes only after emerging")
	var other_forms=bare()
	var tank=other_forms.spawn_unit(1,"mortar",field(0,0))
	set_skill_state(other_forms,tank,"deployment","siege_state","deployed")
	check(not other_forms.is_cloaked(tank),"ordinary siege deployment keeps its normal visibility")
	var crowd=bare()
	tune(crowd,"dummy",{"speed":0,"damage":0})
	var ambusher=crowd.spawn_unit(0,"piercer",field(0,0))
	for i in range(3):
		crowd.spawn_unit(1,"dummy",field(reach-1,i-1))
	crowd.step()
	check(ambusher.siege_state=="deploying","three enemies trigger immediate burrow")
	var incoming=crowd.units.back()
	crowd.units=[ambusher,incoming]
	incoming.pos=field(reach*config.hold_range_multiplier-0.1,0)
	incoming.prev=incoming.pos+Vector2(0.1,0)
	crowd.step()
	check(ambusher.siege_state=="deploying","approaching enemies in the outer ring keep the dig active")
	crowd.step()
	check(ambusher.siege_state=="packing","a stationary enemy outside reach does not keep the dig active")
	var base=bare()
	var base_weapon: Dictionary=base.definitions.piercer.primary_weapon_data
	var radius: float=float(base.rules.layout.base_radius)
	var attacker=base.spawn_unit(0,"piercer",base.base_pos(1)-Vector2(float(base_weapon.delivery.length)+radius-0.5,0))
	base.step()
	check(attacker.siege_state=="deploying","the real enemy base still triggers immediate burrow at its edge")
	var full: float=float(base.rules.base_hp)
	var launched := wait_until(base,func(): return not base.attack_waves.is_empty(),ceili(config.deploy_seconds*rate)+20)
	base.step()
	check(launched>0 and base.bases[1]==full,"base waits for wave to reach its edge")
	wait_until(base,func(): return base.bases[1]<full,40)
	var regen_tick: float=float(base.rules.base_regen_per_second)/float(base.rules.tick_rate)
	check(is_equal_approx(base.bases[1],full-float(base_weapon.damage)+regen_tick),"base takes delayed wave damage near maximum length")
	var multi=bare()
	tune(multi,"dummy",{"speed":0,"damage":0,"hp":1000})
	var source=multi.spawn_unit(0,"piercer",field(0,0))
	var victim=multi.spawn_unit(1,"dummy",field(4,0))
	LineAttack.launch(multi,source,victim.pos)
	LineAttack.launch(multi,source,victim.pos)
	multi.units.erase(source)
	ticks(multi,30)
	check(victim.hp==1000-2*multi.expected_damage(multi.definitions.piercer.primary_weapon_data,victim),"separate waves each hit once without duplicate damage")

## 巨像横向双束传播与可配置技能复用，不保证必中。两段扫射在出手时长内先后发出、方向相反。
func _colossi_and_skills() -> void:
	for team in range(2):
		var sim=bare()
		tune(sim,"rifle",{"speed":0,"damage":0,"hp":1000,"skills":{}})
		tune(sim,"dummy",{"speed":0,"damage":0,"hp":1000})
		var weapon: Dictionary=sim.definitions.colossus.primary_weapon_data
		var half_length: float=float(weapon.delivery.length)*0.5
		var half_width: float=float(weapon.delivery.half_width)
		var forward: float=1 if team==0 else -1
		var giant=sim.spawn_unit(team,"colossus",field(0,0))
		var x: float=forward*6.0
		var center=sim.spawn_unit(1-team,"rifle",field(x,0))
		var top=sim.spawn_unit(1-team,"rifle",field(x,-1.5))
		var bottom=sim.spawn_unit(1-team,"dummy",field(x,1.5))
		var width_edge=sim.spawn_unit(1-team,"dummy",field(x+forward*(half_width-0.001),0.8))
		var off_line=sim.spawn_unit(1-team,"dummy",field(x+forward*(half_width+0.01),1.2))
		var end=sim.spawn_unit(1-team,"dummy",field(x,half_length-0.001))
		var outside=sim.spawn_unit(1-team,"dummy",field(x,half_length+0.01))
		var friend=sim.spawn_unit(team,"dummy",field(x,1.0))
		var light_hit: float=sim.expected_damage(weapon,center)
		var heavy_hit: float=sim.expected_damage(weapon,bottom)
		var log: Dictionary={}
		var waves: Dictionary={}
		for i in range(40):
			for event in sim.step():
				if event.type=="attack_hit" and event.team==team:
					if not log.has(event.id):log[event.id]=[]
					log[event.id].append([sim.tick,int(event.strike)])
			for wave in sim.attack_waves:waves["%d:%d" % [int(wave.born),int(wave.strike)]]=wave
			if i==0:
				check(sim.attack_waves.is_empty() and not giant.has("siege_state"),"colossus starts its sweep without deployment or instant waves")
		var first_round: Array=waves.values().filter(func(w): return int(w.born)<=sim.tick-20)
		check(first_round.size()==2 and int(first_round[0].born)!=int(first_round[1].born),"one attack emits two sweeps at separate strike times")
		check(first_round.size()==2 and first_round[0].direction.is_equal_approx(-first_round[1].direction) and is_zero_approx(first_round[0].direction.dot(Vector2(forward,0))),"sweeps start at opposite sides perpendicular to aim")
		check(giant.locked_target_id==center.id,"sweep locks primary target")
		var first_tick := func(unit): return int(log[unit.id][0][0]) if log.has(unit.id) else 1000000
		check(first_tick.call(top)<first_tick.call(center) and first_tick.call(bottom)<first_tick.call(center),"outer enemies receive a sweep before center")
		var center_hits: Array=log.get(center.id,[]).filter(func(h): return int(h[0])<=sim.tick-20)
		check(center_hits.size()==2 and center_hits[0][1]!=center_hits[1][1] and center_hits[0][0]!=center_hits[1][0],"center receives two distinct strikes at different times")
		check(top.hp<=1000-2*light_hit and bottom.hp<=1000-2*heavy_hit and end.hp<=1000-2*heavy_hit,"both beams cross entire fixed transverse segment")
		check(width_edge.hp<1000 and off_line.hp==1000 and outside.hp==1000,"transverse width and length boundaries")
		check(friend.hp==1000,"sweeps ignore friendly units")
		var cycle: int=roundi((float(weapon.attack_duration)+float(weapon.interval))*float(sim.rules.tick_rate))
		var borns: Array=[]
		for key in waves:borns.append(int(waves[key].born))
		borns.sort()
		check(borns.size()>=4 and borns[2]-borns[0]==cycle and borns[3]-borns[1]==cycle,"double attack shares one cooldown; next cycle launches exactly two sweeps")
	var dodge=bare()
	tune(dodge,"rifle",{"speed":0,"damage":0,"skills":{}})
	var giant=dodge.spawn_unit(0,"colossus",field(0,0))
	var target=dodge.spawn_unit(1,"rifle",field(6,0))
	wait_until(dodge,func(): return not dodge.attack_waves.is_empty(),20)
	target.pos.x+=2.0
	dodge.units.erase(giant)
	ticks(dodge,40)
	check(target.hp==float(dodge.catalog.rifle.hp) and dodge.attack_waves.is_empty(),"sweep stays fixed and can miss even after shooter disappears")
	# 侧翼单位第一次受击后离开横线，可躲开另一束，证明两段独立结算。
	var partial=bare()
	tune(partial,"rifle",{"speed":0,"damage":0,"hp":1000,"skills":{}})
	var shooter=partial.spawn_unit(0,"colossus",field(0,0))
	partial.spawn_unit(1,"rifle",field(6,0))
	var side=partial.spawn_unit(1,"rifle",field(6,-1.5))
	var single: float=partial.expected_damage(partial.definitions.colossus.primary_weapon_data,side)
	wait_until(partial,func(): return side.hp<1000,30)
	check(side.hp==1000-single,"first side hit deals one strike")
	side.pos.x+=2.0
	partial.units.erase(shooter)
	ticks(partial,40)
	check(side.hp==1000-single,"side target can dodge the second strike")
	# 相同技能挂载到全新 ID，仍然可以三重直线攻击并保留部署要求。
	var reuse=bare()
	reuse.catalog["borrowed"]=reuse.catalog.piercer.duplicate(true)
	reuse.catalog.borrowed.skills.multi_attack={"count":3}
	tune(reuse,"dummy",{"speed":0,"damage":0,"hp":1000})
	var custom=reuse.spawn_unit(0,"borrowed",field(0,0))
	var victim=reuse.spawn_unit(1,"dummy",field(4,0))
	reuse.step()
	check(custom.siege_state=="mobile" and reuse.attack_waves.is_empty(),"copied deployment skill gates another unit ID")
	var config: Dictionary=reuse.catalog.piercer.skills.deployment
	ticks(reuse,ceili((float(config.scan_seconds)+float(config.deploy_seconds))*float(reuse.rules.tick_rate)))
	var launched: Dictionary={}
	for i in range(20):
		reuse.step()
		for wave in reuse.attack_waves:launched["%d:%d" % [int(wave.born),int(wave.strike)]]=true
	check(custom.siege_state=="deployed" and launched.size()==3,"copied line and multi-attack skills compose")
	check(not reuse.is_visible_to(1,custom),"burrow cloak follows the Zerg skill configuration across unit IDs")
	check(victim.hp==1000-3*reuse.expected_damage(reuse.definitions.piercer.primary_weapon_data,victim),"three independent line hits apply to borrowed unit")
	# 普通单体攻击也能复用多段，不依赖波形攻击。
	var instant=bare()
	instant.catalog["borrowed"]=instant.catalog.rifle.duplicate(true)
	instant.catalog.borrowed.skills={"multi_attack":{"count":2}}
	tune(instant,"rifle",{"speed":0,"damage":0,"hp":1000,"skills":{}})
	instant.spawn_unit(0,"borrowed",field(0,0))
	var light=instant.spawn_unit(1,"rifle",field(4,0))
	var instant_hits := 0
	for i in range(strike_ticks(instant,"rifle")):
		instant_hits+=instant.step().filter(func(e): return e.type=="attack_hit" and e.team==0).size()
	check(light.hp==1000-2*instant.expected_damage(instant.definitions.borrowed.primary_weapon_data,light) and instant_hits==2,"ordinary weapon supports two separate strikes")
	var base=bare()
	var base_weapon: Dictionary=base.definitions.colossus.primary_weapon_data
	base.spawn_unit(0,"colossus",base.base_pos(1)-Vector2(float(base_weapon.range)+float(base.rules.layout.base_radius)-0.5,0))
	var full: float=float(base.rules.base_hp)
	var regen_tick: float=float(base.rules.base_regen_per_second)/float(base.rules.tick_rate)
	var base_hits: Array=[]
	for i in range(30):
		var before: float=base.bases[1]
		base.step()
		if base.bases[1]<before:base_hits.append(base.tick)
		if i==0:check(base.bases[1]==full,"base receives no instant beam damage")
	check(base_hits.size()==2 and base_hits[0]!=base_hits[1],"base receives both delayed beams separately")
	check(is_equal_approx(base.bases[1],minf(full,full-2*float(base_weapon.damage)+regen_tick*(30-base_hits[0]+1))),"each beam deals base damage once")
	# 全局旋转后的横线仍垂直于发射方向，不固定在屏幕上下方向。
	var diagonal=bare()
	var rotated=diagonal.spawn_unit(0,"colossus",field(0,-4))
	var goal=field(5,2)
	LineAttack.launch(diagonal,rotated,goal)
	var direction: Vector2=(goal-rotated.pos).normalized()
	check(is_zero_approx(diagonal.attack_waves[0].direction.dot(direction)) and diagonal.attack_waves[0].origin.lerp(diagonal.attack_waves[1].origin,0.5).is_equal_approx(goal),"transverse sweep rotates around target with aim")

## 掠夺者：单体榴弹、普通索敌、重甲加成；一格购买即一队（spawn_count）。
func _marauders() -> void:
	var sim = bare()
	var squad: int = int(sim.catalog.marauder.get("spawn_count",1))
	check(squad==4 and sim.formation_cost(formation("marauder",1))==int(sim.catalog.marauder.cost) and sim.validate_formation(formation("marauder",1),600)=="", "one marauder squad of four fits a 600 budget")
	tune(sim,"marauder",{"skills":{}})
	tune(sim,"rifle",{"speed":0,"damage":0,"hp":1000,"skills":{}})
	tune(sim,"dummy",{"speed":0,"hp":1000})
	var weapon: Dictionary = sim.definitions.marauder.primary_weapon_data
	var shooter = sim.spawn_unit(0,"marauder",field(0,0))
	var light = sim.spawn_unit(1,"rifle",field(4.5,0))
	var heavy = sim.spawn_unit(1,"dummy",field(5.2,0))
	wait_until(sim,func(): return light.hp<1000,30)
	check(light.hp==1000-sim.expected_damage(weapon,light) and heavy.hp==1000 and shooter.locked_target_id==light.id,"marauder targets nearest and has no splash")
	var first_tick: int = sim.tick
	var after: float = light.hp
	var gap := wait_until(sim,func(): return light.hp<after,80)
	var cycle: float = (float(weapon.attack_duration)+float(weapon.interval))*float(sim.rules.tick_rate)
	check(gap>=floori(cycle) and gap<=ceili(cycle),"marauder waits full attack duration plus interval (%d ticks)" % gap)
	light.pos.x = shooter.pos.x+float(weapon.range)*1.6
	shooter.cooldown = 0
	wait_until(sim,func(): return heavy.hp<1000,80)
	check(heavy.hp==1000-sim.expected_damage(weapon,heavy) and sim.expected_damage(weapon,heavy)>float(weapon.damage) and shooter.locked_target_id==heavy.id,"marauder switches after range exit and adds heavy bonus")
	var armor = bare()
	tune(armor,"marauder",{"skills":{},"speed":0,"damage":0})
	tune(armor,"rifle",{"skills":{},"speed":0})
	var marauder = armor.spawn_unit(0,"marauder",field(0,0))
	armor.spawn_unit(1,"rifle",field(4,0))
	wait_until(armor,func(): return marauder.hp<float(armor.catalog.marauder.hp),30)
	check(marauder.hp==float(armor.catalog.marauder.hp)-(float(armor.catalog.rifle.damage)-float(armor.catalog.marauder.armor)),"marauder armor points reduce rifle damage")
	var found := false
	for seed_value in range(32):
		var army = AI.new(seed_value).choose(formation("marauder",4),2400)
		check(sim.validate_formation(army,2400)=="","AI handles marauder roster seed %d" % seed_value)
		for slot in army:
			found = found or slot.kind=="marauder"
	check(found,"AI can purchase marauder")
	# 回归：买不起需要瓦斯的辅助兵种时，电脑仍按随机池选兵，不会只买最便宜的兵种。
	var kinds: Dictionary = {}
	for seed_value in range(8):
		for slot in AI.new(seed_value).buy_list([],[],3000,0):kinds[slot.kind]=true
	check(kinds.size()>=3 and not kinds.has("medic"),"AI without gas still buys a varied roster")

## 强化剂与减速必须独立于兵种 ID，按模拟时钟到期并维持同时行动公平。
func _stimulant_and_slow() -> void:
	var rate: float = float(Catalog.rules().tick_rate)
	var stim = bare()
	tune(stim,"dummy",{"speed":0,"damage":0,"hp":100000})
	var config: Dictionary = stim.catalog.marauder.skills.stimulant
	var cost: float = float(config.health_cost)
	var duration: int = ceili(float(config.duration)*rate)
	var max_hp: float = float(stim.catalog.marauder.hp)
	var base_speed: float = float(stim.catalog.marauder.speed)
	var caster = stim.spawn_unit(0,"marauder",field(0,0))
	var target = stim.spawn_unit(1,"dummy",field(4,0))
	var events: Array = stim.step()
	check(caster.hp==max_hp-cost and caster.stim_until_tick==stim.tick+duration,"stim costs health_cost and lasts duration")
	check(events.filter(func(e):return e.type=="skill_used").size()==1 and stim.damage_done[1]==0,"stim cost is one skill event, not enemy damage")
	check(is_equal_approx(stim.skill_system.movement_multiplier(stim,caster),float(config.speed_multiplier)),"stim grants movement speed multiplier")
	var weapon: Dictionary = stim.definitions.marauder.primary_weapon_data
	var shots: Array = []
	var casts := 0
	var before_hp: float = target.hp
	for i in range(120):
		for event in stim.step():
			casts += 1 if event.type=="skill_used" else 0
		if target.hp<before_hp:shots.append(stim.tick)
		before_hp=target.hp
	var stim_cycle: float = (float(weapon.attack_duration)+float(weapon.interval))/float(config.attack_multiplier)*rate
	check(casts==0 and caster.hp==max_hp-cost,"stim neither stacks nor recasts while active")
	check(shots.size()>=3 and shots[2]-shots[1]>=floori(stim_cycle) and shots[2]-shots[1]<=ceili(stim_cycle),"stim attack multiplier shortens the whole round")
	stim.tick = int(caster.stim_until_tick)-1
	stim.step()
	check(caster.hp==max_hp-cost*2 and caster.stim_until_tick==stim.tick+duration,"stim can renew after expiration if still fighting")
	stim.units.erase(target)
	stim.tick = int(caster.stim_until_tick)-1
	stim.step()
	check(is_equal_approx(stim._movement_speed(caster),base_speed),"stim expires without combat and restores base speed")
	check(caster.hp==max_hp-cost*2,"stim does not consume health without enemy target")
	for kind in ["rifle", "marauder"]:
		var low = bare()
		tune(low, "dummy", {"speed":0, "damage":0, "hp":1000})
		var soldier: Dictionary = low.spawn_unit(0, kind, field(0,0))
		var foe: Dictionary = low.spawn_unit(1, "dummy", field(4,0))
		var dose: float = low.catalog[kind].skills.stimulant.health_cost
		var threshold := 2.0 * dose
		soldier.hp = threshold - 0.25
		low.step()
		check(not soldier.has("stim_until_tick"), "%s holds stimulant below twice its dose" % kind)
		soldier.hp = threshold
		wait_until(low, func(): return foe.hp < 1000, 30)
		check(soldier.hp == threshold and not soldier.has("stim_until_tick") and foe.hp < 1000, "%s can fire at the exact threshold without injecting" % kind)
		soldier.hp = threshold + 0.25
		soldier.cooldown = 10
		low.step()
		check(soldier.hp == threshold + 0.25 - dose and soldier.has("stim_until_tick") and soldier.cooldown > 0, "%s injects as soon as healing crosses its threshold during combat" % kind)
	var base = bare()
	var sieger = base.spawn_unit(0,"marauder",base.base_pos(1)-Vector2(float(weapon.range)+float(base.rules.layout.base_radius)-0.5,0))
	wait_until(base,func(): return base.bases[1]<float(base.rules.base_hp),40)
	check(sieger.hp==max_hp-cost and sieger.has("stim_until_tick") and base.bases[1]<float(base.rules.base_hp),"engaging an enemy base triggers stimulant")
	var air = bare()
	var ground_only: Dictionary = air.spawn_unit(0, "marauder", field(0,0))
	air.spawn_unit(1, "medivac", field(3,0))
	air.step()
	check(ground_only.hp == max_hp and not ground_only.has("stim_until_tick"), "a ground-only soldier cannot trigger stimulant against an air target")
	for reverse in range(2):
		var healing = bare()
		tune(healing,"dummy",{"speed":0,"damage":0,"hp":100000})
		tune(healing,"medic",{"speed":0})
		var heal: float = float(healing.definitions.medic.primary_weapon_data.healing)
		var pulse: int = ceili(float(healing.definitions.medic.primary_weapon_data.delivery.tick_interval)*rate)
		if reverse==0:healing.spawn_unit(0,"medic",field(-2,0))
		var ally = healing.spawn_unit(0,"marauder",field(0,0))
		if reverse==1:healing.spawn_unit(0,"medic",field(-2,0))
		healing.spawn_unit(1,"dummy",field(4,0))
		healing.step()
		check(ally.hp==max_hp-cost,"medic cannot see future stim cost, order %d" % reverse)
		ticks(healing,pulse)
		check(ally.hp==max_hp-cost+heal,"medic heals stim cost on its first pulse, order %d" % reverse)
	# 比较不同单位处理顺序；首次命中的同一步仍走完整基础速度，下一步才减速。
	var slow_config: Dictionary = Catalog.units().marauder.skills.on_hit_slow
	var slow_ticks: int = ceili(float(slow_config.duration)*rate)+1
	for reverse in range(2):
		var slow = bare()
		tune(slow,"marauder",{"speed":0,"skills":{"on_hit_slow":slow_config}})
		tune(slow,"swarm",{"damage":0,"hp":1000})
		var victim: Dictionary
		if reverse==0:victim=slow.spawn_unit(1,"swarm",field(5.5,0))
		var attacker = slow.spawn_unit(0,"marauder",field(0,0))
		if reverse==1:victim=slow.spawn_unit(1,"swarm",field(5.5,0))
		var swarm_speed: float = float(slow.catalog.swarm.speed)/rate
		var start: Vector2 = victim.pos
		wait_until(slow,func(): return victim.hp<1000,30)
		var hit_tick: int = slow.tick
		check(is_equal_approx(victim.pos.distance_to(victim.prev),swarm_speed),"on-hit slow does not alter already decided movement order %d" % reverse)
		attacker.cooldown=1000
		slow.units.erase(attacker)
		slow.step()
		check(is_equal_approx(victim.pos.distance_to(victim.prev),swarm_speed*float(slow_config.speed_multiplier)) and victim.pos!=start,"slow applies next tick and survives source removal order %d" % reverse)
		slow.tick=hit_tick+slow_ticks-2
		slow.step()
		check(is_equal_approx(slow._movement_speed(victim),float(slow.catalog.swarm.speed)*float(slow_config.speed_multiplier)),"slow includes entire final tick order %d" % reverse)
		slow.step()
		check(is_equal_approx(slow._movement_speed(victim),float(slow.catalog.swarm.speed)),"slow expires after exactly duration movement ticks order %d" % reverse)
	var refresh = bare()
	tune(refresh,"dummy",{"speed":0,"damage":0,"hp":1000})
	tune(refresh,"marauder",{"skills":{"on_hit_slow":slow_config}})
	var a = refresh.spawn_unit(0,"marauder",field(0,0))
	var b = refresh.spawn_unit(1,"dummy",field(4,0))
	wait_until(refresh,func(): return b.hp<1000,30)
	var first_hp: float = b.hp
	a.cooldown=0
	wait_until(refresh,func(): return b.hp<first_hp,60)
	check(b.slow_multiplier==float(slow_config.speed_multiplier) and b.slow_until_tick==refresh.tick+slow_ticks,"repeated hits refresh slow without multiplying it")
	var both = bare()
	var left = both.spawn_unit(0,"marauder",field(-2.5,0))
	var right = both.spawn_unit(1,"marauder",field(2.5,0))
	wait_until(both,func(): return left.has("slow_until_tick"),40)
	check(left.hp==right.hp and is_equal_approx(both._movement_speed(left),base_speed*float(config.speed_multiplier)*float(slow_config.speed_multiplier)),"simultaneous stim and slow multiply speed symmetrically")
	var snapshot: Dictionary=both.get_snapshot()
	snapshot.units[0].slow_until_tick=0
	check(left.slow_until_tick>0,"snapshot status changes cannot mutate simulation")
	# 减速光束只有实际命中才施加减速；改名兵种仍可组合多段攻击和被动。
	var wave = bare()
	wave.catalog["borrowed_slow"] = wave.catalog.colossus.duplicate(true)
	wave.catalog.borrowed_slow.skills.on_hit_slow={"speed_multiplier":0.5,"duration":2}
	tune(wave,"dummy",{"speed":0,"damage":0,"hp":1000})
	wave.spawn_unit(0,"borrowed_slow",field(0,0))
	var center=wave.spawn_unit(1,"dummy",field(6,0))
	wait_until(wave,func(): return not wave.attack_waves.is_empty(),20)
	check(not center.has("slow_until_tick"),"line attack does not slow before arrival")
	var strikes: Array = []
	for i in range(30):
		for event in wave.step():
			if event.type=="attack_hit" and event.id==center.id:strikes.append(wave.tick)
	check(strikes.size()>=2 and center.slow_multiplier==0.5,"each delayed hit applies the same nonstacking slow on actual impact")
	var support = bare()
	var medic = support.spawn_unit(0,"medic",field(0,0))
	medic.slow_until_tick=100
	medic.slow_multiplier=0.5
	support.step()
	check(is_equal_approx(medic.pos.distance_to(medic.prev),float(support.catalog.medic.speed)*0.5/rate),"support movement also respects reusable slow")
	var renamed = bare()
	renamed.catalog["borrowed_stim"] = renamed.catalog.rifle.duplicate(true)
	renamed.catalog.borrowed_stim.skills={"stimulant":renamed.catalog.marauder.skills.stimulant.duplicate(true)}
	tune(renamed,"dummy",{"speed":0,"damage":0})
	var borrowed=renamed.spawn_unit(0,"borrowed_stim",field(0,0))
	renamed.spawn_unit(1,"dummy",field(4,0))
	renamed.step()
	check(borrowed.hp==float(renamed.catalog.rifle.hp)-cost and borrowed.has("stim_until_tick"),"stimulant can be assigned to another unit without ID checks")
	var entry = bare()
	tune(entry,"dummy",{"speed":0,"damage":0,"hp":1000})
	var approaching = entry.spawn_unit(0,"marauder",field(0,0))
	entry.spawn_unit(1,"dummy",field(float(weapon.range)+0.1,0))
	approaching.cooldown=10
	entry.step()
	check(not approaching.has("stim_until_tick"),"discovery alone does not trigger stimulant")
	entry.step()
	check(approaching.hp==max_hp-cost and approaching.cooldown>0,"first combat tick activates stimulant even while attack is cooling down")
	approaching.hp=2.0*cost
	entry.tick=int(approaching.stim_until_tick)-1
	entry.step()
	check(approaching.hp==2.0*cost and is_equal_approx(entry.skill_system.movement_multiplier(entry,approaching),1.0) and not entry.skill_system.get_component(approaching,"stimulant").active_at(entry.tick),"expired stimulant rechecks the strict double-cost threshold")

## 解放者：对空普通武器，以及围绕架设目标固定的对地扇区。
func _liberators() -> void:
	for team in range(2):
		var sim = bare()
		tune(sim,"dummy",{"speed":0,"damage":0,"hp":10000})
		var config: Dictionary = sim.catalog.liberator.skills.defender_zone
		var zone_weapon: Dictionary = config.weapon
		var reach: float = float(zone_weapon.range)
		var angle: float = float(config.angle_degrees)
		var rate: float = float(sim.rules.tick_rate)
		var aim := Vector2(-0.6,0.8) if team == 0 else Vector2(0.6,-0.8)
		var ship = sim.spawn_unit(team,"liberator",field(0,0))
		var start: Vector2 = ship.pos
		var near = sim.spawn_unit(1-team,"dummy",start+aim.rotated(deg_to_rad(30))*reach*0.7)
		var outside = sim.spawn_unit(1-team,"dummy",start-aim*reach*0.85)
		var zone = sim.skill_system.get_component(ship,"defender_zone")
		sim._build_buckets()
		check(sim._target(ship).is_empty(),"mobile liberator cannot target ground %d" % team)
		check(sim._target(near).is_empty(),"ground-only dummy cannot target air %d" % team)
		sim.step()
		check(ship.siege_state=="mobile" and ship.pos==start,"liberator stops to scan ground target %d" % team)
		near.pos=start+aim*reach*0.7
		ticks(sim,ceili(float(config.scan_seconds)*rate))
		check(ship.siege_state=="deploying","confirmed ground target starts defender mode %d" % team)
		check(aim.is_equal_approx(ship.get("defender_direction",Vector2.ZERO)),"defender publishes the confirmed direction during setup %d" % team)
		# 目标从初扫位置移到斜后方，扇形两侧均以开始架设时的目标方向为准。
		near.pos=start+aim.rotated(deg_to_rad(8))*reach*0.7
		ticks(sim,ceili(float(config.deploy_seconds)*rate)-1)
		check(near.hp==10000 and ship.siege_state=="deploying","defender transform takes deploy_seconds %d" % team)
		for side in [-1,1]:
			var just_inside := aim.rotated(deg_to_rad(side*(angle*0.5-1.0)))
			var just_outside := aim.rotated(deg_to_rad(side*(angle*0.5+1.0)))
			check(zone.contains(sim,ship,start+just_inside*reach*0.9) and not zone.contains(sim,ship,start+just_outside*reach*0.9),
				"defender cone stays centered on the confirmed direction, team %d side %d" % [team,side])
		check(not zone.contains(sim,ship,start+aim*(reach+0.1)),"defender cone stops at weapon range %d" % team)
		sim.step()
		check(ship.siege_state=="deployed","defender mode completes %d" % team)
		wait_until(sim,func(): return near.hp<10000,40)
		check(near.hp==10000-sim.expected_damage(zone_weapon,near),"deployed liberator hits ground target in zone %d" % team)
		check(outside.hp==10000,"ground target outside zone is ignored %d" % team)
		check(ship.pos==start,"defender mode is stationary %d" % team)
		# 原扇区外圈内的接近目标可延缓收起，反侧仍在射程内的敌人不能占住原扇区。
		var hold_distance := reach*(1.0+float(config.hold_range_multiplier))*0.5
		near.pos=start+aim*hold_distance
		near.prev=near.pos+aim*0.1
		var hp: float = near.hp
		sim.step()
		check(ship.siege_state=="deployed" and near.hp==hp,"approach through the aimed outer sector holds deployment %d" % team)
		sim.step()
		check(ship.siege_state=="packing" and ship.locked_target_id==0,"an empty cone releases the attack lock and packs %d" % team)
		check(aim.is_equal_approx(ship.get("defender_direction",Vector2.ZERO)),"packing retains the last direction for the visible cone %d" % team)
		ticks(sim,ceili(float(config.pack_seconds)*rate))
		check(ship.siege_state=="mobile","defender packs before aiming another way %d" % team)
		check(ship.get("defender_direction",Vector2.ZERO)==Vector2.ZERO,"mobile defender clears the published cone direction %d" % team)
		wait_until(sim,func(): return ship.siege_state=="deploying",ceili(float(config.scan_seconds)*rate)+2)
		check(ship.siege_state=="deploying" and zone.contains(sim,ship,outside.pos) and not zone.contains(sim,ship,start+aim*reach*0.7),
			"next deployment aims at the opposite target %d" % team)
	var air = bare()
	var hunter = air.spawn_unit(0,"liberator",field(0,0))
	var prey = air.spawn_unit(1,"liberator",field(4,0))
	var wing = air.spawn_unit(1,"liberator",field(4,1.0))
	tune(air,"liberator",{"speed":0})
	var anti_air: Dictionary = air.definitions.liberator.primary_weapon_data
	wait_until(air,func(): return prey.hp<float(air.catalog.liberator.hp) or wing.hp<float(air.catalog.liberator.hp),30)
	check(hunter.siege_state=="mobile" and prey.hp==float(air.catalog.liberator.hp)-air.expected_damage(anti_air,prey) and wing.hp==float(air.catalog.liberator.hp),"mobile liberator hits nearest air target; anti-air burst has no splash")
	var rifle_sim = bare()
	var rifle = rifle_sim.spawn_unit(0,"rifle",field(0,0))
	var flyer = rifle_sim.spawn_unit(1,"liberator",field(4,0))
	rifle_sim._build_buckets()
	check(rifle_sim._target(rifle).get("id",0)==flyer.id,"anti-air rifle targets liberator")
	var siege = bare()
	var raider = siege.spawn_unit(0,"liberator",siege.base_pos(1)-Vector2(4,0))
	ticks(siege,200)
	check(siege.bases[1]==float(siege.rules.base_hp) and raider.siege_state=="mobile","liberator never attacks base")

## 招募只改准备队形；验证玩家连续招募、旧格位、重放以及没有空位时的原子性。
func _recruit_center() -> void:
	var sim = bare(42,{"start_minerals":2000})
	var center: Vector2 = sim.deployment_bounds().get_center()
	var pack_size: int = int(sim.catalog.rifle.spawn_count)
	check(sim.recruit(0,"rifle",0)=="","recruit first rifle pack")
	var first: Array = sim.deployment_members(0)
	check(first.size()==pack_size and first.any(func(member): return member.position.is_equal_approx(center)),"first pack occupies the board center")
	check(sim.recruit(0,"rifle",1)=="","recruit another pack beside the first")
	var members: Array = sim.deployment_members(0)
	check(members.size()==2*pack_size and members.slice(0,first.size())==first,"second pack preserves the first and places every recruit")
	check(sim.minerals[0]==2000-2*int(sim.catalog.rifle.cost),"each centered pack charges its price once")
	for i in range(members.size()):
		var member: Dictionary = members[i]
		check(member.position.distance_to(center)<3.0,"recruit %d stays near the occupied center" % i)
		for j in range(i):
			var other: Dictionary = members[j]
			check(member.position.distance_to(other.position)>=float(member.radius)+float(other.radius)+FormationLayout.GAP-0.001,"recruits %d and %d have clearance" % [i,j])
	check(sim.arrange_members(0,[{"cell":0,"member":0,"position":[5,5]}])=="","customize a member before another recruitment")
	check(sim.buy(0,"dummy",2)=="","add a legacy slot without explicit positions")
	var before: Array = sim.deployment_members(0)
	check(sim.recruit(0,"dummy",int(sim.rules.columns)-1)=="","recruit at a slot that changes the legacy column center")
	check(sim.deployment_members(0).slice(0,before.size())==before,"recruitment keeps both custom positions and legacy slot positions")
	var replay = bare(42,sim.journal.settings)
	var actions: Array = JSON.parse_string(JSON.stringify(sim.journal.actions))
	for action in actions:
		check(replay.apply_action(action)=="","saved recruitment action replays: %s" % action.type)
	check(replay.deployment_members(0)==sim.deployment_members(0) and replay.wallet(0)==sim.wallet(0),"saved actions reproduce the same roster, positions, and funds")
	# 场地仅够一名假人站立，仍有空购买槽与足够矿物，但放不下整组陆战队员。
	var layout: Dictionary = Catalog.rules().layout
	layout.bounds={"left":layout.spawn_x-0.55,"right":layout.spawn_x+0.55,"top":layout.spawn_y-0.55,"bottom":layout.spawn_y+0.55}
	var crowded = bare(42,{"start_minerals":2000,"layout":layout})
	check(crowded.recruit(0,"dummy",0)=="","a single unit fits in the small deployment region")
	var roster: Array = crowded.formations[0].duplicate(true)
	var wallet: Dictionary = crowded.wallet(0)
	var log_before: Array = crowded.journal.actions.duplicate(true)
	check(crowded.recruit(0,"rifle",1)!="","reject the whole pack when it cannot fit")
	check(crowded.formations[0]==roster and crowded.wallet(0)==wallet and crowded.journal.actions==log_before,"failed placement keeps the roster, wallet, and journal intact")

## 永久兵营的买、卖、移动与退款规则；动作写入战报并可按 tick 重放。
func _economy() -> void:
	# 足够覆盖假人、幽灵、陆战队员与后续替换用的恶火，让测试独立于准备期收入。
	var funds := 1600
	var sim = bare(42,{"start_minerals":funds})
	var cost: Dictionary = {}
	for kind in ["dummy","ghost","rifle","hellbat"]:cost[kind]=int(sim.catalog[kind].cost)
	check(sim.buy(0,"dummy",5)=="" and sim.minerals[0]==funds-cost.dummy,"buy deducts cost immediately")
	check(sim.buy(0,"rifle",5)!="" and sim.minerals[0]==funds-cost.dummy,"cannot buy into occupied cell")
	check(sim.buy(0,"gate_tower",6)!="" and sim.buy(0,"unknown",6)!="","cannot buy unknown kinds")
	check(sim.refund_value(0,5)==cost.dummy and sim.sell(0,5)=="" and sim.minerals[0]==funds,"undeployed unit refunds 100 percent")
	check(sim.sell(0,5)!="","cannot sell empty cell")
	sim.buy(0,"dummy",5)
	var recorded := {"team":0,"type":"buy","kind":"agent","cell":0}
	check(sim.apply_action(recorded)=="" and sim.formations[0].back().kind=="ghost" and sim.journal.actions.back().kind=="ghost", "legacy purchase resolves to ghost in barracks and new journal")
	check(sim.move(0,5,11)=="" and sim.move(0,0,11)=="" and sim.formations[0].any(func(s): return s.kind=="dummy" and s.cell==0),"move swaps cells for free")
	var spent: int = funds-cost.dummy-cost.ghost
	check(sim.minerals[0]==spent,"moves cost nothing")
	var income_ticks: int = int(float(sim.rules.economy.income_seconds)*float(sim.rules.tick_rate))
	ticks(sim,int(sim.next_wave_tick)+1)
	var paid: int = (sim.tick/income_ticks)*sim.economy.base_income(0)
	check(sim.is_deployed(0,0) and sim.is_deployed(0,11) and sim.minerals[0]==spent+paid,"spawned units become deployed and timed income arrives")
	check(sim.move(0,0,1)=="" and sim.is_deployed(0,1),"moving keeps deployed status")
	var held: int = sim.minerals[0]
	check(sim.refund_value(0,1)==0 and sim.sell(0,1)=="" and sim.minerals[0]==held,"deployed unit can be cancelled without refund")
	sim.buy(0,"rifle",2)
	check(not sim.is_deployed(0,2) and sim.refund_value(0,2)==cost.rifle,"new purchase after a wave is undeployed again")
	# 整份提交：替换已出场单位不退款；矿物不足时整份拒绝，兵营不变。
	var before: Array = sim.formations[0].duplicate(true)
	held = sim.minerals[0]
	check(sim.submit_formation(0,[{"kind":"thor","cell":11},{"kind":"thor","cell":12},{"kind":"thor","cell":13}])!="" and sim.formations[0]==before and sim.minerals[0]==held,"unaffordable replacement is atomic")
	check(sim.submit_formation(0,[{"kind":"hellbat","cell":11},{"kind":"rifle","cell":2}])=="" and sim.minerals[0]==held-cost.hellbat,"replacing deployed unit charges full price without refund")
	sim.finished = true
	check(sim.buy(0,"rifle",3)!="" and sim.sell(0,2)!="" and sim.move(0,2,3)!="","finished match rejects edits")
	# 开局资金与出兵间隔来自 rules，可被开局设置覆盖；收入按定时经济发放，与出兵无关。
	var custom = bare(7,{"start_minerals":0,"wave_seconds":20})
	check(custom.minerals==[0,0] and custom.submit_formation(0,[{"kind":"rifle","cell":0}])!="","zero start funds reject purchases")
	ticks(custom,int(custom.next_wave_tick)+1)
	var first_paid: int = (custom.tick/income_ticks)*custom.economy.base_income(0)
	check(custom.wave==1 and custom.units.is_empty() and custom.minerals==[first_paid,first_paid],"first wave empty; timed income still paid")
	ticks(custom,20*int(custom.rules.tick_rate))
	check(custom.wave==2,"custom wave interval")
	check(custom.journal.settings.wave_seconds==20 and custom.journal.settings.start_minerals==0,"journal records match settings")
	# 动作日志重放：按记录的 tick 在下一步前执行，结果与原局逐项一致。
	var live = bare(3, {"start_minerals": cost.rifle})
	var ai = AI.new(3)
	for team in range(2):
		for slot in ai.buy_list([],live.formations[team],live.minerals[team]):
			live.buy(team,slot.kind,slot.cell)
	ticks(live,live.ticks_to_next_wave()-1)
	live.sell(0,int(live.formations[0][0].cell))
	for slot in ai.buy_list(live.visible_enemy_formation(1),live.formations[1],live.minerals[1]):
		live.buy(1,slot.kind,slot.cell)
	if live.formations[0].size()>1:
		live.move(0,int(live.formations[0][1].cell),int(live.rules.columns)-1)
	ticks(live,live.ticks_to_next_wave()+live.wave_ticks())
	var copy = bare(3,live.journal.settings)
	var index := 0
	while copy.tick < live.tick:
		while index < live.journal.actions.size() and int(live.journal.actions[index].tick)==copy.tick:
			check(copy.apply_action(live.journal.actions[index])=="","replayed action %d valid" % index)
			index += 1
		copy.step()
	check(copy.get_snapshot(0)==live.get_snapshot(0) and copy.minerals==live.minerals,"action log reproduces simulation")
	# AI 长期增量购买：每波只用自己的矿物、只放空格，总价不超过当时矿物。
	# 只检查购买逻辑，不推进战斗：每轮直接发放收入。
	var shop = bare()
	var buyer = AI.new(11)
	var ok := true
	for round_number in range(120):
		var plan: Array = buyer.buy_list(Catalog.starter(),shop.formations[1],shop.minerals[1])
		ok = ok and shop.formation_cost(plan) <= shop.minerals[1]
		for slot in plan:
			ok = ok and shop.buy(1,slot.kind,slot.cell)==""
		shop.minerals[1] += 1000
	check(ok and shop.formations[1].size()==int(shop.rules.columns*shop.rules.rows),"AI buys incrementally within minerals until grid is full")

## 沙漠风暴周期经济：分档收入、停薪、气厂分流与上限、瓦斯兑换、中央井占领。预期值从 rules.economy 读取。
## 直接改 sim.wave 只为跳到指定阶段；测试期间始终早于首波出兵时刻，不会触发出兵。
func _desert_economy() -> void:
	var config: Dictionary = Catalog.rules().economy
	var tiers: Array = config.income_tiers
	var probe = bare(42,{"start_minerals":0})
	var tier_ok := true
	for index in range(tiers.size()):
		var tier: Dictionary = tiers[index]
		tier_ok = tier_ok and probe.economy.base_income(int(tier.wave))==int(tier.minerals)
		if index>0:tier_ok = tier_ok and probe.economy.base_income(int(tier.wave)-1)==int(tiers[index-1].minerals)
	check(tier_ok,"income tiers switch exactly at configured waves")
	var income_ticks: int = int(float(config.income_seconds)*float(probe.rules.tick_rate))
	var base: int = probe.economy.base_income(0)
	ticks(probe,income_ticks-1)
	check(probe.minerals==[0,0],"no income before the first income interval")
	ticks(probe,1)
	check(probe.minerals==[base,base],"both sides receive the same timed income")
	ticks(probe,income_ticks)
	check(probe.minerals==[2*base,2*base],"income repeats every income interval")
	var halted = bare(42,{"start_minerals":0,"wave_limit":int(config.income_stop_wave)+10})
	halted.wave = int(config.income_stop_wave)
	ticks(halted,income_ticks*2)
	check(halted.minerals==[0,0] and halted.economy.set_gasworks(halted,0,1)!="","income and gasworks stop at income_stop_wave")
	# 气厂：按当前阶段上限建造；每座把基础收入的固定比例转为瓦斯，矿物相应减少，不额外生成资源。
	var works = bare(42,{"start_minerals":0})
	var initial_limit: int = int(config.gasworks_initial_limit)
	var expanded_limit: int = int(config.gasworks_expanded_limit)
	check(works.economy.set_gasworks(works,0,initial_limit+1)!="" and works.economy.set_gasworks(works,0,-1)!="","gasworks above the initial limit are rejected")
	works.wave = int(config.gasworks_unlock_wave)
	check(works.economy.set_gasworks(works,0,expanded_limit)=="" and works.economy.set_gasworks(works,0,expanded_limit+1)!="","gasworks limit expands at the unlock wave")
	var split = bare(42,{"start_minerals":0})
	split.wave = int(tiers[1].wave)
	var count := 2
	check(split.economy.set_gasworks(split,0,count)=="","gasworks can be built within the limit")
	var tier_income: int = split.economy.base_income(split.wave)
	var diverted: int = int(round(tier_income*float(config.gasworks_fraction)*count))
	ticks(split,income_ticks)
	check(diverted>0 and split.minerals[0]==tier_income-diverted and split.economy.gas[0]==diverted,"gasworks divert part of base income into gas")
	check(split.minerals[1]==tier_income and split.economy.gas[1]==0,"opponent income is unaffected by our gasworks")
	check(split.economy.exchange_gas(split,0)=="" and split.minerals[0]==tier_income and split.economy.gas[0]==0,"gas exchanges back to minerals one to one")
	check(split.economy.exchange_gas(split,0)!="","exchange needs gas")
	var logged: Array = split.journal.actions.map(func(action): return str(action.type))
	check(logged.has("gasworks") and logged.has("exchange_gas"),"economy actions are journaled")
	# 中央井：开放前不占领；开放后最近的一方占领；无人或等距时保持原归属；结构体不能占领；控制方获得额外矿物。
	var well = bare(42,{"start_minerals":0})
	var runner = well.spawn_unit(0,"rifle",field(0,0))
	ticks(well,1)
	check(well.economy.center_owner==-1,"center cannot be captured before it opens")
	well.wave = int(config.center_unlock_wave)
	well.economy.last_scan_tick = -1
	runner.pos = field(0,0)
	runner.prev = runner.pos
	ticks(well,1)
	check(well.economy.center_owner==0 and well.journal.economy_events.any(func(event): return event.type=="center_captured" and int(event.team)==0),"nearest side captures the open center and it is journaled")
	var rates: Array = [well.economy.rates(0,well.wave),well.economy.rates(1,well.wave)]
	var open_income: int = well.economy.base_income(well.wave)
	check(int(rates[0].minerals)==open_income+int(config.center_bonus) and int(rates[1].minerals)==open_income,"center owner gets the bonus minerals")
	well.units.clear()
	well.spawn_unit(1,"rifle",field(0,0))
	well.economy.last_scan_tick = -1
	ticks(well,1)
	check(well.economy.center_owner==1,"the other side can take the center")
	well.units.clear()
	well.spawn_unit(0,"treasury",field(0,0))
	well.economy.last_scan_tick = -1
	ticks(well,1)
	check(well.economy.center_owner==1,"structures cannot capture and an empty center keeps its owner")
	# 等距判定若落到“否则归后者”，会把归属交给 1；先让 0 占领，才能检出这种偏向。
	well.units.clear()
	well.spawn_unit(0,"rifle",field(0,0))
	well.economy.last_scan_tick = -1
	ticks(well,1)
	well.units.clear()
	well.spawn_unit(0,"rifle",field(-1,0))
	well.spawn_unit(1,"rifle",field(1,0))
	well.economy.last_scan_tick = -1
	ticks(well,1)
	check(well.economy.center_owner==0,"equal distance keeps the previous owner")

## 最后一波后的胜负：先失去可攻击部队的一方失败；治疗单位不算；双方同时失去为平局；安全时限比较基地。
func _final_phase() -> void:
	var rules: Dictionary = Catalog.rules()
	var rate: int = int(rules.tick_rate)
	var first_tick: int = int(float(rules.first_wave_seconds)*rate)
	var wave_ticks: int = int(float(rules.wave_seconds)*rate)
	var quick = bare(42,{"wave_limit":2})
	quick.submit_formation(0,[{"kind":"dummy","cell":0}])
	wait_until(quick,func(): return quick.finished,first_tick+wave_ticks+10)
	check(quick.wave==2 and quick.final_wave_tick==first_tick+wave_ticks and quick.finished and quick.winner==0,"after final wave, side without attackers loses")
	var limited = bare(42,{"wave_limit":1})
	wait_until(limited,func(): return limited.finished,first_tick+10)
	check(limited.finished and limited.winner==-1 and limited.tick==first_tick,"both sides without attackers after final wave draw")
	var stop = bare(42,{"wave_limit":1})
	tune(stop,"dummy",{"speed":0})
	stop.spawn_unit(0,"dummy",field(-60,0))
	stop.spawn_unit(1,"dummy",field(60,0))
	ticks(stop,first_tick+1)
	var frozen: Array = stop.minerals.duplicate()
	ticks(stop,wave_ticks*2)
	check(stop.wave==1 and not stop.finished and stop.minerals==frozen and stop.economy.set_gasworks(stop,0,1)!="","no spawns or income after final wave")
	var medics = bare(42,{"wave_limit":1})
	tune(medics,"dummy",{"speed":0})
	medics.spawn_unit(0,"medic",field(-60,0))
	medics.spawn_unit(1,"dummy",field(60,0))
	wait_until(medics,func(): return medics.finished,first_tick+10)
	check(medics.finished and medics.winner==1,"medic-only side has no attackers")
	var capped = bare(42,{"wave_limit":1,"final_phase_max_seconds":10})
	tune(capped,"dummy",{"speed":0})
	capped.spawn_unit(0,"dummy",field(-60,0))
	capped.spawn_unit(1,"dummy",field(60,0))
	capped.bases=[9500.0,9000.0]
	ticks(capped,first_tick+10*rate-1)
	check(not capped.finished,"safety limit not reached early")
	capped.step()
	check(capped.finished and capped.winner==0,"safety limit compares base hp")
	var empty = Sim.new()
	var last_wave: int = int(rules.wave_limit)
	wait_until(empty,func(): return empty.finished,first_tick+(last_wave-1)*wave_ticks+10)
	check(empty.finished and empty.winner==-1 and empty.wave==last_wave and empty.final_wave_tick==first_tick+(last_wave-1)*wave_ticks,"default match runs wave_limit waves")

## 加速后的索敌必须与逐个比较的暴力搜索结果完全一致（含多武器单位、空地层、防卫圈与同距 ID）。
func _spatial_equivalence() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var kinds: Array = Catalog.units().keys()
	var mismatches := 0
	var compared := 0
	for trial in range(6):
		var sim = bare()
		var size := Vector2(float(sim.rules.world_width), float(sim.rules.world_height))
		for i in range(160):
			var unit = sim.spawn_unit(i % 2, kinds[rng.randi_range(0, kinds.size()-1)], Vector2(rng.randf_range(2,size.x-2), rng.randf_range(2,size.y-2)))
			for skill in ["deployment","defender_zone"]:
				if sim.skill_system.get_component(unit,skill) != null and rng.randf() < 0.5:
					if skill=="defender_zone":
						set_skill_state(sim,unit,skill,"defender_direction",Vector2(-0.6,0.8) if unit.team==0 else Vector2(0.6,-0.8))
					set_skill_state(sim,unit,skill,"siege_state","deployed")
		# 制造同距并列：复制位置，让 ID 决定先后。
		sim.units[3].pos = sim.units[5].pos
		sim._build_buckets()
		for unit in sim.units:
			unit.locked_target_id = 0
			var expected := _brute_target(sim, unit)
			var actual: Dictionary = sim._target(unit)
			compared += 1
			if actual.get("id", 0) != expected.get("id", 0):
				mismatches += 1
			var ground := _brute_ground(sim, unit, 40.0)
			if sim.nearest_ground_enemy(unit, 40.0).get("id", 0) != ground.get("id", 0):
				mismatches += 1
	check(mismatches == 0 and compared == 960, "spatial target search matches brute force (%d mismatches)" % mismatches)

## 与 _target 相同的发现半径（贴边射程加体型）与优先级规则，但逐个遍历全部单位。
func _brute_target(sim, unit: Dictionary) -> Dictionary:
	var weapon: Dictionary = sim._search_stats(unit)
	var discovery: float = float(weapon.range)
	if bool(weapon.get("range_from_edge",false)):
		discovery += sim.body_radius(unit)+sim.max_body_radius
	var radius: float = sim.skill_system.discovery_radius(sim,unit,discovery*1.5)
	var prioritized: bool = sim.skill_system.has_priority(unit)
	var best: Dictionary = {}
	var best_score := INF
	var best_weight := -1
	for other in sim.units:
		if other.team == unit.team or other.hp <= 0 or unit.pos.distance_to(other.pos) > radius or not sim._can_hit_unit(unit, other, weapon):
			continue
		var score: float = unit.pos.distance_to(other.pos)
		var weight: int = sim.skill_system.target_priority(sim,unit,other) if prioritized else 0
		# 低威胁最后选择。其他单位先比较专属技能，再比较吸引火力和普通距离。
		if sim.low_threat(other):
			weight = 0
		elif weight > 0:
			weight += 2
		else:
			weight = 2 if other.get("draw_fire",false) else 1
		if weight > best_weight or (weight == best_weight and (score < best_score or (is_equal_approx(score, best_score) and int(other.id) < int(best.get("id", 2147483647))))):
			best = other
			best_score = score
			best_weight = weight
	return best

func _brute_ground(sim, unit: Dictionary, radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	for other in sim.units:
		if other.team == unit.team or other.hp <= 0 or not sim.is_visible_to(unit.team,other) or sim.catalog[other.kind].get("layer","ground") != "ground" or sim.is_structure(other):
			continue
		var distance: float = unit.pos.distance_to(other.pos)
		if distance > radius:
			continue
		if sim.low_threat(other):distance += radius+1.0
		if distance < best_distance or (is_equal_approx(distance, best_distance) and int(other.id) < int(best.get("id", 2147483647))):
			best = other
			best_distance = distance
	return best

## 蟑螂已埋地且能被侦测时，验证低威胁的选敌、失锁和恢复。直接摆位置，避免受行军计时影响。
func _low_threat_targeting() -> void:
	var sim=bare()
	var rifle=sim.spawn_unit(0,"rifle",field(0,0))
	var roach=sim.spawn_unit(1,"roach",field(1,0))
	var fighter=sim.spawn_unit(1,"dummy",field(4,0))
	sim.spawn_unit(0,"raven",field(-1,0))
	sim._build_buckets()
	check(sim._target(rifle).get("id")==roach.id,"above-ground roach follows normal distance priority")
	rifle.locked_target_id=roach.id
	roach.burrowed=true
	check(sim.is_visible_to(0,roach) and sim.low_threat(roach),"a detected underground roach remains a low threat")
	check(sim._target(rifle).get("id")==fighter.id and rifle.locked_target_id==0,"burrowing yields the old lock to an in-range fighter")
	var escort=sim.spawn_unit(1,"overseer",field(2,0))
	var bunker=sim.spawn_unit(0,"terran_bunker",field(0,0))
	var battery=sim.skill_system.get_component(bunker,"independent_weapons")
	sim._build_buckets()
	check(sim.low_threat(escort) and sim._target(rifle).get("id")==fighter.id,"escort detectors and underground roaches share low threat")
	check(sim.nearest_ground_enemy(rifle,8).get("id")==fighter.id,"defender zones prefer an exposed fighter")
	check(battery.pick_target(sim,battery.config.weapons[0].weapon,{fighter.id:2}).get("id")==fighter.id,"a loaded target still outranks a low-threat target for a bunker")
	fighter.pos=field(6,0)
	rifle.locked_target_id=roach.id
	sim._build_buckets()
	check(sim._target(rifle).get("id")==roach.id and rifle.locked_target_id==roach.id,"discovery outside gun range cannot interrupt a low-threat lock")
	fighter.pos=field(10,0)
	rifle.locked_target_id=0
	sim._build_buckets()
	check(sim._target(rifle).get("id")==roach.id,"the nearer low-threat target is still attackable when no fighter qualifies")
	roach.burrowed=false
	check(not sim.low_threat(roach),"surfacing restores normal threat")

## 基地防御层、宝库与可建造防御塔：中心对称、静止、攻击、灵核奖励、选址与建造上限、AI 规则。
func _structures() -> void:
	var sim = Sim.new()
	var center := Vector2(float(sim.rules.world_width), float(sim.rules.world_height))
	var kinds: Array = sim.units.map(func(u): return "%s:%d" % [u.kind,u.team])
	check(kinds.size()==2 and kinds.has("treasury:0") and kinds.has("treasury:1"),"each side starts with one treasury unit")
	check(sim.units[0].pos+sim.units[1].pos==center,"treasury positions are point-symmetric")
	var full: float = float(sim.rules.base_hp)+float(sim.catalog.gate_tower.hp)
	check(sim.bases==[full,full] and sim.base_has_defense(0) and sim.base_has_defense(1),"base starts with defense layer on top of core hp")
	check(sim.buy(0,"treasury",0)!="" and sim.buy(0,"tower",0)!="" and sim.buy(0,"gate_tower",0)!="" and sim.buy(0,sim.tower_kind(0),0)!="","structures are not purchasable roster units")
	# 基地防御层：不在 units 中，静止在基地中心，对地对空单体反击。
	var gate_weapon: Dictionary = sim.definitions.gate_tower.primary_weapon_data
	var gate_range: float = float(gate_weapon.range)
	var guard = Sim.new()
	guard.units = guard.units.filter(func(u): return u.kind!="treasury")
	tune(guard,"dummy",{"speed":0,"damage":0,"hp":10000})
	var raider = guard.spawn_unit(0,"dummy",guard.base_pos(1)-Vector2(gate_range-1.0,0))
	check(wait_until(guard,func(): return raider.hp<10000,40)>=0 and raider.hp==10000-guard.expected_damage(gate_weapon,raider),"base defense hits ground intruder for gate damage")
	check(guard.bases==[full,full],"structures never attack base")
	guard.units.erase(raider)
	var flyer = guard.spawn_unit(0,"liberator",guard.base_pos(1)-Vector2(gate_range-1.0,1.0))
	tune(guard,"liberator",{"speed":0})
	var flyer_hp: float = flyer.hp
	check(wait_until(guard,func(): return flyer.hp<flyer_hp,40)>=0,"base defense hits air")
	var treasury_enemy: Dictionary = sim.units.filter(func(u): return u.kind=="treasury" and u.team==1)[0]
	check(not sim._can_hit_unit(flyer,treasury_enemy,sim.catalog.liberator.skills.defender_zone.weapon),"liberator cannot attack structures")
	# 防御层在基地生命跌到核心上限时永久失效，此后基地没有反击，回血改为核心回血。
	var open = Sim.new()
	open.units.clear()
	open.bases[1] = float(open.rules.base_hp)+1.0
	tune(open,"dummy",{"speed":0,"hp":10000})
	var intruder = open.spawn_unit(0,"dummy",open.base_pos(1)-Vector2(1.0+float(open.catalog.dummy.range)*0.5,0))
	var lost := false
	for i in range(60):
		for event in open.step():
			if event.type=="base_defense_lost" and event.team==1:lost=true
	check(lost and not open.base_has_defense(1) and open.base_max_hp(1)==float(open.rules.base_hp),"defense layer is lost permanently at core hp")
	var hp_after: float = intruder.hp
	ticks(open,40)
	check(intruder.hp==hp_after and open.bases[1]<float(open.rules.base_hp),"base without defense layer cannot fight back")
	# 宝库：反击弱；摧毁后攻击方得灵核奖励，不计击杀，只奖励一次。
	var loot = Sim.new()
	var treasury: Dictionary = loot.units.filter(func(u): return u.kind=="treasury" and u.team==1)[0]
	var treasury_weapon: Dictionary = loot.definitions.treasury.primary_weapon_data
	tune(loot,"marauder",{"speed":0,"hp":10000,"skills":{}})
	var looter = loot.spawn_unit(0,"marauder",treasury.pos-Vector2(float(treasury_weapon.range)-0.5,0))
	check(wait_until(loot,func(): return looter.hp<10000,60)>=0 and looter.hp==10000-loot.expected_damage(treasury_weapon,looter),"treasury counterattack is weak")
	treasury.hp = 1
	treasury.shield = 0
	var destroyed := false
	for i in range(200):
		for event in loot.step():
			if event.type=="structure_destroyed" and event.kind=="treasury" and event.team==1:destroyed=true
		if destroyed:break
	var reward: int = int(loot.rules.economy.outpost_core_reward)
	check(destroyed and not loot.units.has(treasury) and loot.economy.cores==[reward,0] and loot.kills==[0,0],"destroying treasury rewards attacker cores once without kill credit")
	ticks(loot,10)
	check(loot.economy.cores==[reward,0],"treasury reward is not repeated")
	# 可建造防御塔：种族专用、按次扣矿、选址校验、摧毁后按模拟时间冷却。
	var build = Sim.new(42,{"races":["terran","terran"],"start_minerals":600})
	var tower_kind: String = build.tower_kind(0)
	var tower_cost: int = int(build.catalog[tower_kind].cost)
	check(tower_kind=="terran_bunker" and tower_cost==600,"terran bunker costs 600 minerals")
	var middle: float = float(build.rules.world_width)*0.5
	check(build.tower_error(0,Vector2(middle,40))!="" and build.tower_error(0,build.base_pos(0))!="" and build.tower_error(0,build.layout_pos(0,"treasury"))!="" and build.tower_error(0,Vector2(0.5,40))!="","tower placement rejects midline, base, treasury and border")
	check(build.tower_error(0)=="" and build.build_tower(0)=="" and build.minerals[0]==0,"exact bunker price can be spent to build")
	var built: Dictionary = build.units.filter(func(u): return u.kind==tower_kind)[0]
	check(built.team==0 and built.pos==build.layout_pos(0,"tower"),"tower without position uses layout site")
	build.minerals[0] = 5000
	check(build.tower_alive(0) and build.build_tower(0)!="" and build.minerals[0]==5000,"a standing tower blocks a duplicate purchase")
	built.hp = 1
	tune(build,"rifle",{"speed":0,"hp":100000,"skills":{}})
	build.spawn_unit(1,"rifle",built.pos+Vector2(3.0,0))
	wait_until(build,func(): return not build.units.has(built),60)
	check(not build.tower_alive(0) and build.economy.cores==[0,0] and build.kills[1]==0,"destroyed tower gives no reward")
	var remaining: float = build.tower_cooldown_left(0)
	check(is_equal_approx(remaining,60.0) and build.tower_cooldown_left(1)==0,"destruction starts a full minute of cooldown for its owner")
	check(build.build_tower(1)=="" and build.tower_alive(1),"opponent can build during the owner’s cooldown")
	var rate := int(build.rules.tick_rate)
	ticks(build,60*rate-1)
	var new_site: Vector2 = build.suggested_tower_position(0)
	var held: int = build.minerals[0]
	var recorded: int = build.journal.actions.size()
	check(is_equal_approx(build.tower_cooldown_left(0),1.0/rate) and build.build_tower(0,new_site)=="1秒后才能再次建造","rebuild remains locked on the final cooldown tick")
	check(build.minerals[0]==held and build.journal.actions.size()==recorded,"cooldown rejection spends and records nothing")
	build.step()
	held = build.minerals[0]
	check(build.tower_cooldown_left(0)==0 and build.build_tower(0,new_site)=="" and build.minerals[0]==held-tower_cost,"rebuild opens exactly sixty seconds after death and charges the full price")
	check(build.tower_alive(0) and build.tower_builds[0]==2 and build.journal.actions.back().position==[new_site.x,new_site.y],"second purchase records its selected location")
	var replacements: Array = build.units.filter(func(u): return u.team==0 and u.kind==tower_kind)
	check(replacements.size()==1 and replacements[0].id!=built.id,"replacement is a single new tower")
	if replacements.size()==1:
		replacements[0].hp=0
		build.step()
		check(not build.tower_alive(0) and is_equal_approx(build.tower_cooldown_left(0),60.0),"destruction of a rebuilt tower starts a fresh cooldown")
	var poor = Sim.new(42,{"races":["terran","terran"],"start_minerals":tower_cost-1})
	check(poor.build_tower(1)!="" and poor.minerals[1]==tower_cost-1 and poor.tower_builds==[0,0],"unaffordable bunker spends neither minerals nor build allowance")
	check(build.journal.actions.any(func(a): return a.type=="build_tower" and a.team==0),"tower build is journaled")
	# 医疗兵不治疗结构体；结构体不算最后阶段的可攻击部队。
	var care = Sim.new()
	var own_treasury: Dictionary = care.units.filter(func(u): return u.kind=="treasury" and u.team==0)[0]
	own_treasury.hp = 100
	care.spawn_unit(0,"medic",own_treasury.pos+Vector2(2,0))
	ticks(care,20)
	check(own_treasury.hp<=100+float(care.catalog.treasury.health_regen)+0.01 and care.combat_units(0)==0,"medics ignore structures; structures are not combat units")
	# 带结构体的镜像对局仍然完全对称。
	var mirror = Sim.new(42,{"start_minerals":2000})
	mirror.submit_formation(0,Catalog.starter())
	mirror.submit_formation(1,Catalog.starter())
	mirror.build_tower(0)
	mirror.build_tower(1)
	ticks(mirror,int(float(mirror.rules.first_wave_seconds)*float(mirror.rules.tick_rate))+1200)
	var hp: Array = [0.0,0.0]
	for unit in mirror.units:
		hp[unit.team] += float(unit.hp)
	check(is_equal_approx(mirror.bases[0],mirror.bases[1]) and mirror.kills[0]==mirror.kills[1] and is_equal_approx(hp[0],hp[1]) and mirror.minerals[0]==mirror.minerals[1],"mirror battle with structures has no side advantage")
	# AI：落后（对方上一波总价高于自己兵营）且未建塔时优先建塔，买不起就攒矿。
	var ai = AI.new()
	var bunker: int = int(ai.catalog[Catalog.tower_kind(ai.race)].cost)
	check(ai.wants_tower(Catalog.starter(),[],bunker,0) and not ai.wants_tower([],[],bunker,0) and not ai.wants_tower(Catalog.starter(),[],bunker,1),"AI builds tower only when behind and allowed")
	check(ai.tower_plan(Catalog.starter(),[],bunker-1,0)=="save","AI saves minerals for tower when behind")
	check(not ai.wants_tower(Catalog.starter(),[],bunker,0,0.05),"AI waits through the final fraction of the cooldown")
	check(not ai.wants_tower(Catalog.starter(),Catalog.starter(),2000,0),"AI skips tower when roster is not behind")
	_terran_bunker()

## 同一塔在逐级解锁炮位后继续作战，并可通过同一份建造/升级记录重放。
func _tower_levels() -> void:
	var settings := {"races":["zerg","protoss"], "start_minerals":650}
	var sim = bare(42,settings)
	var site := field(-12,0)
	check(sim.upgrade_tower(0)!="" and sim.tower_upgrade_cost(0)==0, "cannot upgrade before building")
	check(sim.build_tower(0,site)=="" and sim.minerals[0]==450 and sim.tower_level(0)==1, "first crawler tower costs 200 and starts at level one")
	var tower: Dictionary = sim.units.filter(func(u):return u.kind=="zerg_tower_cluster")[0]
	tune(sim,"dummy",{"damage":0,"speed":0,"hp":10000})
	tune(sim,"medivac",{"speed":0,"hp":10000,"skills":{}})
	tune(sim,"ghost",{"damage":0,"speed":0,"skills":{"permanent_cloak":{}}})
	for i in range(3):
		sim.spawn_unit(1,"dummy",site+Vector2(4,i-1))
	for i in range(2):
		sim.spawn_unit(1,"medivac",site+Vector2(5,i))
	var hidden: Dictionary = sim.spawn_unit(1,"ghost",site+Vector2(10,0))
	tower.hp -= 100
	var rate := int(sim.rules.tick_rate)
	var mount_counts := [[1,0],[1,1],[3,1],[3,2]]
	for level in range(1,5):
		if level>1:
			var funds: int = sim.minerals[0]
			var records: int = sim.journal.actions.size()
			sim.minerals[0] = 149
			check(sim.upgrade_tower(0)!="" and sim.minerals[0]==149 and sim.journal.actions.size()==records and sim.tower_level(0)==level-1, "insufficient funds keep the tower and journal unchanged")
			sim.minerals[0] = funds
			check(sim.tower_upgrade_cost(0)==150 and sim.upgrade_tower(0)=="" and sim.minerals[0]==funds-150 and sim.tower_level(0)==level, "upgrade pays exactly 150 for level %d" % level)
		var hp: float = tower.hp
		ticks(sim,rate)
		check(is_equal_approx(tower.hp-hp,10.0 if level==4 else 3.0), "level %d heals at the specified rate" % level)
		check(sim.is_visible_to(0,hidden)==(level>=2), "crawler detection unlocks at level two")
		var locked := {"ground":{}, "air":{}}
		var mounts: Array = sim.skill_system.get_component(tower,"independent_weapons").state.mounts
		for mount in mounts:
			var target = sim.by_id.get(mount.locked_target_id)
			if target!=null:
				locked[sim.catalog[target.kind].layer][target.id] = true
		var expected: Array = mount_counts[level-1]
		check(mounts.size()==expected[0]+expected[1] and [locked.ground.size(),locked.air.size()]==expected, "level %d locks its prescribed number of distinct ground and air targets" % level)
	var held: int = sim.minerals[0]
	check(sim.upgrade_tower(0)!="" and sim.tower_upgrade_cost(0)==0 and sim.minerals[0]==held, "max-level crawler cannot buy a fifth level")
	var replay = bare(42,settings)
	for action in sim.journal.actions:
		check(replay.apply_action(action)=="", "crawler tower purchase/upgrade is replayable")
	check(replay.tower_level(0)==4 and replay.minerals[0]==0 and replay.tower_builds[0]==1, "replay spends 650 for one fully upgraded tower")
	var cannon_site := field(12,0)
	sim.minerals[1] = int(sim.catalog.protoss_photon_cannon.cost)
	check(sim.build_tower(1,cannon_site)=="" and sim.upgrade_tower(1)!="", "photon cannon has no upgrade purchases")
	var cannon_vision = bare()
	var cannon: Dictionary = cannon_vision.spawn_unit(1,"protoss_photon_cannon",cannon_site)
	var reach: float = cannon_vision.definitions.protoss_photon_cannon.primary_weapon_data.range
	var ghost: Dictionary = cannon_vision.spawn_unit(0,"ghost",cannon.pos+Vector2(0,reach+2))
	check(cannon_vision.is_visible_to(1,ghost), "photon cannon detects up to two tiles beyond weapon reach")
	ghost.pos.y += 0.1
	check(not cannon_vision.is_visible_to(1,ghost), "the extra two tiles set the photon cannon detection boundary")
	tower.hp = 0
	sim.step()
	check(sim.tower_level(0)==0 and sim.tower_upgrade_cost(0)==0 and sim.upgrade_tower(0)!="" and sim.build_tower(0,site)!="", "destruction removes all upgrades and starts the rebuilding cooldown")
	sim.tick += ceili(sim.tower_cooldown_left(0)*rate)
	sim.minerals[0] = 200
	check(sim.build_tower(0,site)=="" and sim.tower_level(0)==1 and sim.minerals[0]==0 and sim.tower_builds[0]==2 and not sim.is_visible_to(0,hidden), "replacement costs 200 and has neither purchased upgrades nor detection")
	var commander = AI.new(42,"zerg")
	check(commander.tower_plan(Catalog.starter(),[],149,1,0,150)=="save" and commander.tower_plan(Catalog.starter(),[],150,1,0,150)=="upgrade", "Zerg commander saves for its next tower level when behind")
	check(commander.tower_plan(Catalog.starter(),[],150,4,0,0)!="upgrade", "Zerg commander does not try to upgrade at level four")

## 不可见敌人命中护盾同样触发扫描。检验实际伤害入口、圆心、边界和短暂留显。
func _tower_scan() -> void:
	var sim = bare()
	tune(sim,"dummy",{"hp":10000,"damage":20,"speed":0,"range":2,"skills":{"permanent_cloak":{}}})
	tune(sim,"sentry",{"speed":0,"damage":0,"shield":1000,"skills":{}})
	tune(sim,"ghost",{"speed":0,"damage":0,"skills":{"permanent_cloak":{}}})
	var bunker: Dictionary = sim.spawn_unit(0,"terran_bunker",field(0,0))
	var friend: Dictionary = sim.spawn_unit(0,"sentry",field(7.8,0))
	var attacker: Dictionary = sim.spawn_unit(1,"dummy",friend.pos+Vector2(1.5,0))
	var edge: Dictionary = sim.spawn_unit(1,"ghost",friend.pos+Vector2(0,10))
	var outside: Dictionary = sim.spawn_unit(1,"ghost",friend.pos-Vector2(10.1,0))
	check(not sim.is_visible_to(0,attacker) and not sim.is_visible_to(0,outside), "an idle bunker is not a permanent detector")
	var shield: float = friend.shield
	var arrival := wait_until(sim,func():return not sim.radar_scans.is_empty(),60)
	check(arrival>=0 and friend.shield<shield and friend.hp==sim.catalog.sentry.hp, "a cloaked hit on an ally's shield triggers the bunker scan")
	if arrival<0:return
	var area: Dictionary = sim.radar_scans[0]
	var rate := int(sim.rules.tick_rate)
	var starts: int = area.start_tick
	var ends: int = area.until_tick
	check(area.team==bunker.team and area.pos.distance_to(friend.pos)<0.001 and area.radius==10, "scan is centered on the attacked ally with radius ten")
	check(absf(float(ends-starts)/rate-6.43) <= 1.0/rate, "radar duration follows the converted map scan lifetime")
	check(sim.is_visible_to(0,edge) and not sim.is_visible_to(0,outside), "scan includes its edge and excludes targets just outside")
	var shield_after_first_hit: float = friend.shield
	ticks(sim,2*rate)
	check(friend.shield<shield_after_first_hit and sim.radar_scans.size()==1 and sim.radar_scans[0].until_tick==ends, "successive hits inside an active scan do not stack or perpetually renew it")
	# 已开始的攻击可以继续，但这里将攻击者移走，便于精确区分区域寿命与留显寿命。
	attacker.pos = field(30,0)
	edge.pos = friend.pos+Vector2(0,12)
	sim.step()
	check(sim.is_visible_to(0,edge), "a target remains briefly visible after leaving the scan")
	ticks(sim,ceili(0.5*rate)+1)
	check(not sim.is_visible_to(0,edge), "a departed target cloaks again even while the scan still runs")
	edge.pos = friend.pos+Vector2(0,9)
	sim.step()
	check(sim.is_visible_to(0,edge), "an enemy entering a scan later is revealed")
	ticks(sim,ends-sim.tick-1)
	check(sim.is_visible_to(0,edge), "scan still covers enemies on its last active tick")
	ticks(sim,ceili(0.5*rate)+2)
	check(sim.radar_scans.is_empty() and not sim.is_visible_to(0,edge), "the field and its residual reveal expire")
	for scenario in ["bunker","out_of_reach","visible"]:
		var battle = bare()
		var cloaking: Dictionary = {} if scenario=="visible" else {"permanent_cloak":{}}
		tune(battle,"dummy",{"hp":10000,"damage":20,"speed":0,"range":2,"skills":cloaking})
		tune(battle,"sentry",{"speed":0,"damage":0,"skills":{}})
		var hull: Dictionary = battle.spawn_unit(0,"terran_bunker",field(0,0))
		var target: Dictionary = hull if scenario=="bunker" else battle.spawn_unit(0,"sentry",field(12 if scenario=="out_of_reach" else 6,0))
		battle.spawn_unit(1,"dummy",target.pos+Vector2(1.5,0))
		var before: float = target.hp+target.shield
		check(wait_until(battle,func():return target.hp+target.shield<before,60)>=0, "actual damage lands for radar case "+scenario)
		check(battle.radar_scans.is_empty()==(scenario!="bunker"), "only an in-range cloaked attack triggers the bunker scan: "+scenario)

func _terran_bunker() -> void:
	var sim = bare()
	tune(sim, "medivac", {"speed":0, "hp":5000, "skills":{}})
	tune(sim, "dummy", {"speed":0, "hp":5000, "damage":0})
	var hull: Dictionary = sim.spawn_unit(0, "terran_bunker", field(0,0))
	var rate := int(sim.rules.tick_rate)
	check(hull.hp == 1800 and sim.catalog.terran_bunker.armor == 3, "standard Desert Storm bunker hull")
	hull.hp = 1000
	ticks(sim, rate)
	check(hull.hp == 1000, "fire suppression stays off above half health")
	hull.hp = 880
	ticks(sim, rate)
	check(is_equal_approx(hull.hp, 895.0), "fire suppression restores 15 HP per second")
	ticks(sim, rate)
	check(is_equal_approx(hull.hp, 900.0), "fire suppression stops exactly at half health")

	# 飞行目标仅在步枪射程内，地面目标仅在榴弹射程内。记录两组独立炮位的实际出手。
	var flyer: Dictionary = sim.spawn_unit(1, "medivac", field(0,6.5))
	var ground: Dictionary = sim.spawn_unit(1, "dummy", field(7.5,0))
	var mounts: Array = sim.skill_system.get_component(hull, "independent_weapons").state.mounts
	check(mounts.size() == 9, "the bunker has eight garrison weapons and one turret")
	for mount in mounts:
		var group: Dictionary = sim.catalog.terran_bunker.skills.independent_weapons.weapons[mount.group_index]
		var expected_rate := 1.0 if group.mode_id == "shrike_turret" else 1.5
		check(is_equal_approx(mount.attack_rate, expected_rate), "mount has its permanent rate while idle: " + str(group.mode_id))
		check(not mount.has("crew") and not mount.has("stimulant"), "mount has no virtual soldier health or stimulant timer")

	for engagement in range(2):
		if engagement == 1:
			flyer.pos = field(0,12)
			ground.pos = field(12,0)
			ticks(sim, 16 * rate)
			flyer.pos = field(0,6.5)
			ground.pos = field(7.5,0)
		var first_volley := {"garrison_rifle":0, "garrison_marauder":0}
		var volleys := {"garrison_rifle":[], "garrison_marauder":[]}
		var injections := 0
		for _step in range(rate):
			for event in sim.step():
				if event.type == "skill_used" and event.id == hull.id and event.skill == "stimulant":
					injections += 1
				if event.type != "attack" or event.source_id != hull.id:
					continue
				var mode := str(event.mode)
				if not volleys.has(mode):
					continue
				var times: Array = volleys[mode]
				if times.is_empty() or not is_equal_approx(times.back(), event.time):
					times.append(event.time)
				if times.size() == 1:
					first_volley[mode] += 1
		check(first_volley == {"garrison_rifle":6, "garrison_marauder":2}, "six rifles and two grenadiers engage simultaneously")
		check(injections == 0 and hull.hp == 900, "passive garrison fire neither injects nor costs hull health")
		for mode in volleys:
			var times: Array = volleys[mode]
			var base_period := 0.8608 / 3.0 if mode == "garrison_rifle" else 0.5
			check(times.size() >= 2 and absf(times[1] - times[0] - base_period / 1.5) < 0.002, "opening volleys have full passive rate, engagement %d: %s" % [engagement, mode])
	check(flyer.hp < 5000 and int(flyer.get("slow_until_tick", 0)) == 0, "rifle impacts never apply concussive slow")
	check(ground.hp < 5000 and ground.get("slow_multiplier", 1.0) == 0.5, "grenade impacts slow an eligible ground target")
	var immune: Dictionary = sim.spawn_unit(1, "thor", field(7,1))
	var pending: Dictionary = {}
	sim.skill_system.hit(sim, hull, immune, {}, pending, sim.definitions.terran_bunker.weapons.garrison_marauder.to_data())
	check(pending.is_empty(), "massive targets are immune to bunker concussive shells")
	flyer.pos = field(0,4)
	var turret_times: Array = []
	for _step in range(rate):
		for event in sim.step():
			if event.type == "attack" and event.kind == "terran_bunker" and event.mode == "shrike_turret":
				turret_times.append(event.time)
	check(turret_times.size() >= 2 and absf(turret_times[1] - turret_times[0] - 0.8608 / 3.0) < 0.002, "the built-in Shrike turret fires independently with no crew stimulant")
	hull.hp = 0
	sim.step()
	check(sim.skill_system.get_component(hull, "independent_weapons") == null, "destroying the bunker removes its mounts")
	var shots_after_destruction := 0
	for _step in range(rate):
		for event in sim.step():
			if event.type == "attack" and event.source_id == hull.id:
				shots_after_destruction += 1
	check(shots_after_destruction == 0, "destroyed bunker emits no new shots")

## 开局设置选项：推荐值即 rules 默认值，预设都在自定义范围内且能被步进到达。
func _setup_options() -> void:
	var rules: Dictionary = Catalog.rules()
	for field in rules.setup_options:
		var option: Dictionary = rules.setup_options[field]
		check(int(option.recommended)==int(rules[field]) and option.choices.has(option.recommended),"recommended %s equals default" % field)
		for choice in option.choices:
			check(choice>=option.min and choice<=option.max and int(choice-option.min) % int(option.step)==0,"%s choice %d reachable by custom step" % [field,int(choice)])
		var sim = Sim.new(1,{field:option.max})
		check(int(sim.rules[field])==int(option.max) and int(sim.journal.settings[field])==int(option.max),"%s override applied and journaled" % field)

## 护甲五类：无甲/特殊甲不吃穿甲加成；轻/重甲 = 攻击 + 对应加成 − 护甲点数；护盾是独立一层，先减护盾护甲。
func _armor_and_shields() -> void:
	var sim = bare()
	var weapon := {"damage":10,"bonus":{"light":5,"heavy":7}}
	check(sim.raw_damage(weapon,"rotling")==10 and sim.raw_damage(weapon,"thor")==10,"none and special armor receive no bonus")
	check(sim.raw_damage(weapon,"rifle")==15 and sim.raw_damage(weapon,"marauder")==17,"light and heavy receive their own bonus only")
	var tank = sim.spawn_unit(1,"marauder",field(0,0))
	var tank_armor: float = float(sim.catalog.marauder.armor)
	var floor_damage: float = float(sim.rules.min_damage)
	check(sim.expected_damage(weapon,tank)==17-tank_armor and sim.expected_damage({"damage":tank_armor-1},tank)==floor_damage and sim.expected_damage({"damage":0},tank)==0,"armor points subtract; positive hits deal at least min_damage")
	var zealot = sim.spawn_unit(1,"vanguard",field(0,3))
	var max_shield: float = float(sim.catalog.vanguard.shield)
	var max_hp: float = float(sim.catalog.vanguard.hp)
	var shield_armor: float = float(sim.catalog.vanguard.shield_armor)
	var hp_armor: float = float(sim.catalog.vanguard.armor)
	check(max_shield>0 and zealot.shield==max_shield and zealot.hp==max_hp,"protoss units spawn with full shields")
	check(Shield.absorb(sim,zealot,30)==0 and zealot.shield==max_shield-(30-shield_armor),"shield absorbs raw damage minus shield armor, ignoring hp armor")
	zealot.shield = 10
	check(Shield.absorb(sim,zealot,30)==30-shield_armor-10-hp_armor and zealot.shield==0,"overflow passes through and is reduced by hp armor")
	check(Shield.absorb(sim,zealot,30)==30-hp_armor,"no shield: damage minus armor")
	check(Shield.absorb(sim,zealot,30,true)==30,"armor-ignoring damage skips both armors")
	# 战斗中：同一步多次命中按顺序先扣盾；脱战 shield_regen_delay 秒后按 shield_regen 回盾，治疗不回盾。
	var fight = bare()
	var rate: float = float(fight.rules.tick_rate)
	tune(fight,"rifle",{"speed":0,"skills":{}})
	tune(fight,"vanguard",{"speed":0,"damage":0,"skills":{}})
	var target = fight.spawn_unit(1,"vanguard",field(0,0))
	var shooters: Array = []
	for i in range(3):
		shooters.append(fight.spawn_unit(0,"rifle",field(-4,i-1)))
	var per_hit: float = maxf(fight.raw_damage(fight.definitions.rifle.primary_weapon_data,"vanguard")-shield_armor,floor_damage)
	wait_until(fight,func(): return target.shield<max_shield,40)
	check(is_equal_approx(target.shield,max_shield-3*per_hit) and target.hp==max_hp,"three rifle hits in one step all land on shields")
	for shooter in shooters:
		fight.units.erase(shooter)
	var after_hits: float = target.shield
	var delay_ticks: int = roundi(float(fight.catalog.vanguard.shield_regen_delay)*rate)
	var regen_step: float = float(fight.catalog.vanguard.shield_regen)/rate
	ticks(fight,delay_ticks-2)
	check(target.shield==after_hits,"no shield regeneration before delay without damage")
	ticks(fight,3)
	check(target.shield>after_hits and target.shield<=after_hits+2*regen_step+0.0001,"shield regenerates shield_regen per second after delay")
	target.hp = max_hp-50
	fight.spawn_unit(1,"medic",field(1.5,0))
	var heal: float = float(fight.definitions.medic.primary_weapon_data.healing)
	var shield_before: float = target.shield
	var steps: int = wait_until(fight,func(): return target.hp>max_hp-50,40)
	check(target.hp==max_hp-50+heal and is_equal_approx(target.shield,minf(max_shield,shield_before+steps*regen_step)),"medic heals hp only; shields regenerate on their own")
	# 再生：憎恶脱战 health_regen_delay 秒后每秒回 health_regen 生命。
	var regen = bare()
	tune(regen,"abomination",{"speed":0})
	var abomination = regen.spawn_unit(0,"abomination",field(0,0))
	var hp_regen: float = float(regen.catalog.abomination.health_regen)
	var hp_delay: int = roundi(float(regen.catalog.abomination.health_regen_delay)*rate)
	abomination.hp = 100
	abomination.last_hit_tick = regen.tick
	ticks(regen,hp_delay-2)
	check(abomination.hp==100,"regen waits for delay")
	ticks(regen,3)
	check(abomination.hp>100 and abomination.hp<=100+2*hp_regen/rate+0.0001,"regen restores health_regen per second after delay")
	var kills = bare()
	tune(kills,"rifle",{"speed":0,"skills":{}})
	var brittle = kills.spawn_unit(1,"stalker",field(0,0))
	brittle.shield = 0
	brittle.hp = 1
	kills.spawn_unit(0,"rifle",field(-4,0))
	wait_until(kills,func(): return not kills.units.has(brittle),40)
	check(not kills.units.has(brittle) and kills.kills[0]==1,"damage through broken shields can kill")

## 数据完整性：四个种族、合法护甲、预留兵种标注清楚、每族都有对空与反重甲手段、开局阵容合法。
func _roster_data() -> void:
	var units: Dictionary = Catalog.units()
	units.erase("dummy")
	var races: Dictionary = Catalog.races()
	check(races.keys()==Catalog.RACES,"four races in fixed order")
	var counts: Dictionary = {}
	for kind in units:
		var stats: Dictionary = units[kind]
		var structure: bool = bool(stats.get("structure",false))
		check(["none","light","heavy","special"].has(stats.get("armor_type","")) and stats.has("armor"),kind+" has valid armor type and points")
		# armor_type=none 只表示未分类（不吃轻/重甲加成），仍可有护甲点数，见 SC2_BALANCE_REFERENCE。
		check(float(stats.get("armor",0))>=0,kind+" armor points are not negative")
		if structure:
			check(stats.race=="neutral" or Catalog.tower_kind(str(stats.race))==kind,"structure %s is neutral or its race's tower" % kind)
			continue
		check(Catalog.RACES.has(stats.get("race","")) and ["ready","stub","summoned"].has(stats.get("status","")),kind+" has race and status")
		if stats.status=="summoned":
			check(not Catalog.race_units(units,str(stats.race),true).has(kind) and stats.has("layer"),kind+" summon is not purchasable and has a layer")
			continue
		check(stats.status=="ready" or not stats.get("pending",[]).is_empty(),kind+" stub lists pending skills")
		check(stats.has("sc2") and stats.has("role") and stats.has("counter") and stats.has("layer") and stats.has("target_layers"),kind+" has reference, descriptions and layers")
		for prereq in stats.get("requires",[]):
			check(units.has(prereq) and units[prereq].race==stats.race,"%s prerequisite %s is same race" % [kind,prereq])
		counts[stats.race] = int(counts.get(stats.race,0)) + 1
	for race in Catalog.RACES:
		var ready: Array = Catalog.race_units(units,race)
		check(int(counts.get(race,0))>=10 and ready.size()>=5,race+" has full roster and at least five ready units")
		check(ready.any(func(k): return units[k].target_layers.has("air") and float(units[k].damage)>0),race+" has ready anti-air")
		check(ready.any(func(k): return float(units[k].get("bonus",{}).get("heavy",0))>0 or units[k].get("skills",{}).has("weapon_switch") or float(units[k].get("armor",0))>=6 or units[k].get("armor_type")=="special"),race+" has a tool against heavy armor")
		var starter_cost := 0
		for slot in Catalog.starter(race):starter_cost+=int(units[slot.kind].cost)
		var sim = bare(1,{"races":[race,race],"start_minerals":starter_cost})
		check(sim.submit_formation(0,Catalog.starter(race))=="" and sim.minerals[0]==0,race+" starter is valid and costs its catalog total")
		var default_start: int = int(Catalog.rules().start_minerals)
		if starter_cost>default_start:
			print("WARN: %s starter costs %d > start_minerals %d; default match falls back to an empty roster" % [race,starter_cost,default_start])
	for kind in ["guard","breaker","sniper"]:
		check(not units.has(kind),"retired id %s removed" % kind)
	check(units.rifle.name=="陆战队员" and units.piercer.name=="潜伏者" and units.vanguard.name=="狂热者","unit display names match the roster")
	check(units.vanguard.race=="protoss" and units.swarm.race=="blight" and units.piercer.race=="zerg" and units.colossus.race=="protoss","unit reassignment follows decisions")

## 逐步比较双方总生命、护盾、击杀、基地与单位数。返回首次交战 tick、交战后 1 秒内是否仍完全对称、首次失衡 tick（0 表示未失衡）。
func _mirror_run(sim, total: int) -> Dictionary:
	var contact := 0
	var diverged := 0
	var through := true
	var rate := int(sim.rules.tick_rate)
	for i in range(total):
		var events: Array = sim.step()
		if contact==0 and events.any(func(e): return e.type=="damage"):contact=sim.tick
		var totals: Array = [[0.0,0.0,0],[0.0,0.0,0]]
		for unit in sim.units:
			totals[unit.team][0]+=float(unit.hp)
			totals[unit.team][1]+=float(unit.shield)
			totals[unit.team][2]+=1
		var even: bool = is_equal_approx(totals[0][0],totals[1][0]) and is_equal_approx(totals[0][1],totals[1][1]) and totals[0][2]==totals[1][2] and sim.kills[0]==sim.kills[1] and is_equal_approx(sim.bases[0],sim.bases[1])
		if not even and diverged==0:
			diverged=sim.tick
			if contact==0 or sim.tick<=contact+rate:through=false
	return {"contact":contact,"diverged":diverged,"symmetric_through_contact":through}

## 按兵营组数构造公开阵容，不依赖现场存活人数或战斗进度。
func _ai_groups(groups: Dictionary) -> Array:
	var slots := []
	for kind in groups:
		for i in range(groups[kind]):
			slots.append({"kind":kind, "cell":slots.size()})
	return slots

func _ai_order(ai, own: Dictionary, enemy: Dictionary, minerals: int, options: Dictionary = {}) -> Dictionary:
	var ctx := {"enemy_public":true, "last_enemy":_ai_groups(enemy), "own_roster":_ai_groups(own),
		"wallet":{"minerals":minerals, "gas":0, "cores":0}, "waves_remaining":20}
	ctx.merge(options, true)
	var plan: Dictionary = ai.plan_turn(ctx)
	var kinds: Array = plan.purchases.map(func(slot): return slot.kind)
	check(ctx.wallet.minerals == minerals and ctx.own_roster == _ai_groups(own), "planning does not spend or edit the source roster")
	return {"kinds":kinds, "saving_for":plan.saving_for, "tower":plan.tower, "reason":plan.reason}

## 只调用采购规划。收入直接传入，验证多次决策间既能等待，也能取消失效计划。
func _ai_planning() -> void:
	var terran = AI.new(42, "terran")
	var income = terran.calculator.economy
	var budget: Dictionary = income.recruitment_income(0, 300, 900, 20, 1)
	check(budget.minerals == 120, "only four three-second payments arrive before a 15-second final spawn")
	check(income.recruitment_income(63, 60, 900, 20, 64).minerals == 0, "payday on the last spawn cannot pay for that wave")
	check(_ai_order(terran, {}, {}, 230).kinds == ["rifle"], "the first rifle pack can deploy before the front line is affordable")
	var infantry := {"hellbat_mech":2, "rifle":4}
	var ghosts := {"ghost":2}
	var tower := {"own_tower":{"level":0, "cooldown":0.0, "upgrade_cost":0}}
	var order := _ai_order(terran, infantry, ghosts, 700, {"enemy_public":false})
	check(order.saving_for != "raven" and not order.kinds.has("raven"), "unrevealed enemy information cannot trigger detection")
	for minerals in [300, 330, 570, 599]:
		order = _ai_order(terran, infantry, ghosts, minerals)
		check(order.saving_for == "raven" and order.kinds.is_empty(), "raven savings survive another affordable rifle pack")
	order = _ai_order(terran, infantry, {"ghost":4}, 599, tower)
	check(order.saving_for == "raven" and order.tower == "" and order.kinds.is_empty(), "a tower cannot consume emergency detection savings")
	order = _ai_order(terran, infantry, ghosts, 600)
	check(order.kinds == ["raven"], "600 minerals buy one raven")
	order = _ai_order(terran, infantry, {"ghost":5}, 600, tower)
	check(order.kinds == ["raven"] and order.tower == "save", "a tower uses only funds left after paying for detection")
	order = _ai_order(terran, {"hellbat_mech":8, "rifle":7, "raven":1}, ghosts, 600)
	check(not order.kinds.has("raven") and order.saving_for != "raven", "4580 combat minerals fall short of the 4800 redundancy threshold")
	var escort := {"hellbat_mech":8, "rifle":8, "raven":1}
	order = _ai_order(terran, escort, ghosts, 600)
	check(order.kinds == ["raven"], "4800 combat minerals allow a second raven against cloaked anti-air")
	escort.raven = 2
	order = _ai_order(terran, escort, ghosts, 600)
	check(not order.kinds.has("raven") and order.saving_for != "raven", "two ravens cover the escort limit")

	var zerg = AI.new(42, "zerg")
	var swarm := {"roach":2, "hydralisk":2}
	var banshees := {"banshee":4}
	order = _ai_order(zerg, swarm, banshees, 430)
	check(order.kinds.is_empty() and order.saving_for == "overseer", "reactive cloak prompts overseer savings")
	order = _ai_order(zerg, swarm, {"viking":2}, 460)
	check(order.saving_for != "overseer", "a different public wave releases obsolete detection savings")
	order = _ai_order(zerg, swarm, banshees, 550)
	check(order.kinds == ["overseer"], "existing hydralisks let detection come first")
	for detectors in [0, 1]:
		order = _ai_order(zerg, {"zergling":2, "overseer":detectors}, banshees, 1200)
		check(not order.kinds.is_empty() and zerg.calculator.definitions[order.kinds[0]].can_damage_layer("air"), "a detector cannot substitute for missing anti-air firepower")
	order = _ai_order(zerg, {"hydralisk":9, "overseer":1}, banshees, 550)
	check(not order.kinds.has("overseer") and order.saving_for != "overseer", "banshees alone pose no anti-air risk to an overseer")

	var protoss = AI.new(42, "protoss")
	var army := {"vanguard":2, "stalker":3}
	var blades := {"dark_templar":6}
	order = _ai_order(protoss, army, blades, int(protoss.catalog.vanguard.cost))
	check(order.kinds.is_empty() and order.saving_for == "observer", "save for an observer instead of buying another vanguard")
	order = _ai_order(protoss, army, blades, 400)
	check(order.kinds == ["observer"], "one observer answers multiple dark templars")
	order = _ai_order(protoss, {"stalker":1, "oracle":1}, {"oracle":1}, 400)
	check(order.kinds == ["observer"], "a secondary weapon makes an oracle a threat and one-shot revelation does not replace detection")
	var mixed_wave := [{"kind":"hydralisk", "cell":0, "member_kinds":["hydralisk","piercer","hydralisk"]}]
	order = _ai_order(protoss, army, {}, 400, {"last_enemy":mixed_wave, "enemy_public":false})
	check(not order.kinds.has("observer") and order.saving_for != "observer", "unrevealed burrowers cannot trigger detection")
	order = _ai_order(protoss, army, {}, 400, {"last_enemy":mixed_wave})
	check(order.kinds == ["observer"], "one public piercer in a partially evolved pack prompts detection")
	order = _ai_order(protoss, army, {"widow_mine":2}, 400)
	check(order.kinds == ["observer"], "a public mine warrants detection even though its shot breaks cloak")
	for enemy in [{"observer":1}, {"mothership":1}, {"roach":2}, {"mortar":2}, {"hydralisk":1}]:
		order = _ai_order(protoss, army, enemy, 400)
		check(not order.kinds.has("observer") and order.saving_for != "observer", "no detector needed against %s" % [enemy])
	var covered := {"vanguard":4, "stalker":6, "immortal":1, "observer":1}
	var field_army := {"mothership":1, "stalker":1, "observer":1}
	order = _ai_order(protoss, {"vanguard":10, "stalker":1, "observer":1}, field_army, 400)
	check(not order.kinds.has("observer"), "3160 combat minerals fall short of the 3200 redundancy threshold")
	order = _ai_order(protoss, covered, field_army, 350)
	check(order.kinds.is_empty() and order.saving_for == "observer", "a large army facing cloak, detection and anti-air saves for redundancy")
	order = _ai_order(protoss, covered, field_army, 400)
	check(order.kinds == ["observer"], "the redundant observer is purchased once affordable")
	order = _ai_order(protoss, covered, {"mothership":1, "stalker":1}, 400)
	check(not order.kinds.has("observer") and order.saving_for != "observer", "anti-air without detection does not justify a second cloaked observer")
	order = _ai_order(protoss, {"vanguard":4, "stalker":6, "immortal":1}, field_army, 1500)
	check(order.kinds.count("observer") == 2 and order.saving_for != "observer", "newly planned groups count toward the two-group limit")
	protoss.catalog.observer.roster_limit = 1
	order = _ai_order(protoss, covered, field_army, 400)
	check(not order.kinds.has("observer") and order.saving_for != "observer", "a roster limit releases the redundant detector goal")

	order = _ai_order(terran, {"rifle":int(terran.rules.columns * terran.rules.rows)}, ghosts, 700)
	check(order.reason == "no_capacity" and order.saving_for == "" and order.kinds.is_empty(), "a full roster cannot reserve a slot")
	order = _ai_order(terran, infantry, ghosts, 300, {"waves_remaining":1, "future_minerals":270})
	check(order.saving_for != "raven" and not order.kinds.has("raven"), "unreachable detection is dropped before the final spawn")
	order = _ai_order(terran, infantry, ghosts, 1500, {"waves_remaining":0})
	check(order.kinds.is_empty() and order.saving_for == "", "after the final wave no permanent recruits are planned")
	order = _ai_order(terran, infantry, {"ghost":5}, 1500, {"waves_remaining":0, "own_tower":tower.own_tower})
	check(order.tower == "build" and order.kinds.is_empty(), "an immediately useful tower remains available after the final wave")
	var buyer = AI.new(7, "terran")
	buyer.pool = ["rifle", "mortar"]
	buyer.config = {"front":"mortar", "front_min":1}
	for minerals in [250, 550, 820, 850]:
		order = _ai_order(buyer, {"rifle":1}, {"roach":2}, minerals)
		if minerals < 850:
			check(order.kinds.is_empty() and order.saving_for == "mortar", "ordinary planned recruits also survive small income payments")
		else:
			check(order.kinds == ["mortar"], "an expensive ordinary recruit is purchased at its full group price")
	var reserve = AI.new(7, "terran")
	reserve.pool = ["mortar", "medivac"]
	reserve.config = {"support":"medivac", "support_value":700}
	order = _ai_order(reserve, {"rifle":1}, {"roach":2}, 800)
	check(order.saving_for == "mortar", "routine expansion chooses a future counter before it becomes affordable")
	order = _ai_order(reserve, {"rifle":1}, {"roach":2}, 850)
	check(order.kinds == ["mortar"], "an equally priced support cannot intercept an existing saving goal")

## 种族：整局固定、只能买本族已实装兵种；电脑只选本族兵种；每个种族镜像对局对称。
func _races() -> void:
	var sim = bare()
	check(sim.races==["terran","terran"] and sim.buy(0,"zergling",0)=="不属于本方种族","default terran rejects zerg units")
	# 当前名册没有预留兵种，临时注入一个本族 stub 验证“尚未实装”拒绝规则。
	var stub: Dictionary = DUMMY.duplicate(true)
	stub.race = "zerg"
	stub.status = "stub"
	stub.pending = ["测试用预留"]
	Catalog.extra_units = {"dummy": DUMMY, "stub_probe": stub}
	var zerg = bare(1,{"races":["zerg","protoss"],"start_minerals":2000})
	Catalog.extra_units = {"dummy": DUMMY}
	check(zerg.buy(0,"zergling",0)=="" and zerg.buy(0,"stub_probe",1)=="该兵种尚未实装" and zerg.buy(1,"vanguard",0)=="" and zerg.buy(1,"zergling",1)!="","each side validated against its own race")
	check(zerg.journal.settings.races==["zerg","protoss"],"races are journaled for replay")
	check(zerg.minerals[1]==2000-280 and zerg.formations[1].size()==1,"one vanguard pack costs 280 minerals and takes one slot")
	var members: Array = zerg.deployment_members(1)
	check(members.size()==2 and is_equal_approx(members[0].radius,0.45) and is_equal_approx(members[0].position.distance_to(members[1].position),0.9+FormationLayout.GAP),"vanguard deployment uses a 0.9-cell model and the standard gap")
	zerg._spawn_wave()
	var pair: Array = zerg.units.filter(func(unit): return unit.team==1 and unit.kind=="vanguard")
	check(pair.size()==2 and pair.all(func(unit): return unit.hp==100 and unit.shield==50),"one pack spawns two vanguards with 100 health and 50 shields each")
	for race in Catalog.RACES:
		var ai = AI.new(5,race)
		var plan: Array = ai.choose(Catalog.starter("terran"),3000)
		var check_sim = bare(1,{"races":[race,race]})
		check(not plan.is_empty() and check_sim.validate_formation(plan,3000,0)=="","AI %s buys only ready units of its race" % race)
		var starter: Array = Catalog.starter(race)
		var mirror = bare(3,{"races":[race,race],"start_minerals":sim.formation_cost(starter)})
		mirror.submit_formation(0,starter)
		mirror.submit_formation(1,starter)
		var outcome: Dictionary = _mirror_run(mirror,int(mirror.next_wave_tick)+1200)
		check(outcome.contact>0 and outcome.symmetric_through_contact,race+" mirror battle is symmetric through first contact")
		if outcome.diverged>0:
			print("INFO: %s mirror diverges at tick %d (float32 rounding at point-symmetric coordinates)" % [race,outcome.diverged])
	var ai = AI.new(1,"protoss")
	check(ai.counter_for("liberator")!="" and Catalog.units()[ai.counter_for("liberator")].target_layers.has("air"),"AI counter picks a unit that can hit air")
	check(AI.new(1,"terran").counter_for("immortal")!="","AI finds counters across races")
	check(bare(1,{"races":["martian","zerg"]}).races==["terran","zerg"],"unknown race falls back to terran")
	var fleet = bare(1,{"races":["protoss","protoss"]})
	var flagship_cost := int(fleet.catalog.mothership.cost)
	fleet.minerals = [flagship_cost*3,flagship_cost]
	var duplicate_fleet := [{"kind":"mothership","cell":0},{"kind":"mothership","cell":1}]
	check(not fleet.submit_formation(0,duplicate_fleet).is_empty() and fleet.formations[0].is_empty() and fleet.minerals[0]==flagship_cost*3,"a preset with two motherships fails before spending")
	check(fleet.buy(0,"mothership",0).is_empty() and fleet.buy(1,"mothership",0).is_empty(),"each team may recruit its own mothership")
	check(not fleet.recruit(0,"mothership",1).is_empty() and fleet.minerals[0]==flagship_cost*2,"recruit panel cannot add a second mothership")
	var fleet_ai = AI.new(1,"protoss")
	fleet_ai.pool=["mothership"]
	fleet_ai.config={}
	check(fleet_ai.buy_list([],[],flagship_cost*3).size()==1 and fleet_ai.buy_list([],fleet.formations[0],flagship_cost).is_empty(),"AI counts existing and planned recruits against its roster limit")
	check(fleet.sell(0,0).is_empty() and fleet.buy(0,"mothership",1).is_empty(),"removing the purchase frees its roster slot")
	# 首次交战前看不到对方种族与上一波阵容；首次受伤后双方同时公开，之后保持公开。
	var zerg_starter: Array = Catalog.starter("zerg")
	var blight_starter: Array = Catalog.starter("blight")
	var budget := maxi(sim.formation_cost(zerg_starter),sim.formation_cost(blight_starter))
	var hidden = bare(2,{"races":["zerg","blight"],"start_minerals":budget})
	hidden.submit_formation(0,zerg_starter)
	hidden.submit_formation(1,blight_starter)
	ticks(hidden,int(hidden.next_wave_tick)+1)
	var before: Dictionary = hidden.get_snapshot(0)
	check(hidden.wave==1 and not hidden.revealed and hidden.last_formations[1].size()==blight_starter.size(),"first wave spawned before any engagement")
	check(before.races==["zerg",""] and before.last_formations[1].is_empty() and before.last_formations[0].size()==zerg_starter.size(),"snapshot hides enemy race and last wave before reveal")
	check(hidden.visible_enemy_formation(1).is_empty() and hidden.get_snapshot(1).races==["","blight"],"computer side is equally blind before reveal")
	var reveal_events: Array = []
	var guard := 0
	while not hidden.revealed and guard < 2000:
		for event in hidden.step():
			if event.type=="revealed":
				reveal_events.append(event)
		guard += 1
	var after: Dictionary = hidden.get_snapshot(0)
	check(hidden.revealed and reveal_events.size()==1 and hidden.revealed_tick==hidden.tick,"first hit reveals both races once")
	check(after.races==["zerg","blight"] and after.last_formations[1].size()==blight_starter.size() and hidden.visible_enemy_formation(1).size()==zerg_starter.size(),"after reveal both sides see races and last waves")
	var quiet = bare(2)
	ticks(quiet,200)
	check(not quiet.revealed,"no fighting keeps races hidden")

## 大和舰：激光连射按目标层换武器；大和炮引导期间不动、不开火，锁定目标后必中，目标先死则不耗冷却。
func _battlecruisers() -> void:
	var stats: Dictionary = Catalog.units().battlecruiser
	check(stats.status=="ready" and stats.race=="terran" and stats.layer=="air" and stats.armor_type=="heavy" and int(stats.armor)==6,"battlecruiser is a ready terran heavy-armor air unit")
	var shop = bare(42,{"start_minerals":int(stats.cost)})
	check(stats.requires==["liberator"] and shop.buy(0,"battlecruiser",0)=="","prerequisite recorded but not enforced")
	check(AI.new(1,"terran").pool.has("battlecruiser") and Catalog.race_units(Catalog.units(),"terran").has("battlecruiser"),"battlecruiser is in terran shop and AI pool")
	var yamato: Dictionary = stats.skills.yamato
	var rate: float = float(Catalog.rules().tick_rate)
	# 激光：关闭大和炮单测普通武器。对地/对空各用一套激光，按目标层切换。
	var lasers = bare()
	tune(lasers,"battlecruiser",{"speed":0,"skills":{"weapon_switch":stats.skills.weapon_switch}})
	tune(lasers,"dummy",{"speed":0,"damage":0,"hp":10000})
	var ship = lasers.spawn_unit(0,"battlecruiser",field(0,0))
	var walker = lasers.spawn_unit(1,"dummy",field(5,0))
	var ground_laser: Dictionary = lasers.definitions.battlecruiser.weapons.ats_laser.to_data()
	wait_until(lasers,func(): return walker.hp<10000,20)
	check(ship.get("weapon_index",0)==0 and walker.hp==10000-lasers.expected_damage(ground_laser,walker),"ground laser hits ground target")
	var shots := 0
	var window: int = 40
	for i in range(window):
		for event in lasers.step():
			if event.type=="attack" and event.team==0:shots+=1
	var cycle: int = ceili((float(ground_laser.attack_duration)+float(ground_laser.interval))*rate-0.0001)
	check(abs(shots-window/cycle)<=1,"ground laser repeats every attack cycle (%d shots in %d ticks)" % [shots,window])
	var air = bare()
	tune(air,"battlecruiser",{"speed":0,"skills":{"weapon_switch":stats.skills.weapon_switch}})
	tune(air,"viking",{"speed":0,"damage":0,"hp":10000})
	var hunter = air.spawn_unit(0,"battlecruiser",field(0,0))
	var viking = air.spawn_unit(1,"viking",field(5,0))
	wait_until(air,func(): return viking.hp<10000,20)
	check(hunter.weapon_index==1 and viking.hp==10000-air.expected_damage(air.definitions.battlecruiser.weapons.ata_laser.to_data(),viking),"air laser hits air target")
	# 大和炮：激光射程外、大和炮射程内第 1 步开始引导；引导期间原地不动、无普通攻击，结束当步命中。
	var cannon = bare()
	tune(cannon,"dummy",{"speed":0,"damage":0,"hp":10000})
	var bc = cannon.spawn_unit(0,"battlecruiser",field(0,0))
	var start: Vector2 = bc.pos
	var big = cannon.spawn_unit(1,"dummy",field(float(yamato.range)-1.0,0))
	var channel: int = ceili(float(yamato.channel_seconds)*rate)
	var charged := false
	var fired := 0
	var attacks := 0
	var still := true
	for i in range(channel+1):
		for event in cannon.step():
			charged = charged or event.type=="yamato_charge"
			fired += 1 if event.type=="yamato" else 0
			attacks += 1 if event.type=="attack" and event.team==0 else 0
		if i < channel and (bc.pos!=start or fired>0):still=false
	check(still,"battlecruiser holds still while channeling")
	check(charged and fired==1 and attacks==0 and big.hp==10000-float(yamato.damage),"yamato fires once after channel for its damage")
	check(int(bc.yamato_ready_tick)==cannon.tick+ceili(float(yamato.cooldown_seconds)*rate) and not bc.has("yamato_target"),"yamato cooldown starts on firing")
	ticks(cannon,200)
	check(big.hp<10000-float(yamato.damage) and bc.pos!=start and not bc.has("yamato_target"),"lasers and movement resume during cooldown")
	# 护盾：大和炮先减护盾护甲打护盾，溢出再减生命护甲。
	var shielded = bare()
	tune(shielded,"immortal",{"speed":0,"damage":0,"hp":1000,"skills":{}})
	shielded.spawn_unit(0,"battlecruiser",field(0,0))
	var immortal = shielded.spawn_unit(1,"immortal",field(float(yamato.range)-1.0,0))
	var im: Dictionary = shielded.catalog.immortal
	ticks(shielded,channel+1)
	var overflow: float = float(yamato.damage)-float(im.shield_armor)-float(im.shield)
	check(immortal.shield==0 and immortal.hp==1000-(overflow-float(im.armor)),"yamato drains shields then hits hp minus armor")
	# 目标在引导中死亡：取消，不耗冷却。
	var cancel = bare()
	var caster = cancel.spawn_unit(0,"battlecruiser",field(0,0))
	var doomed = cancel.spawn_unit(1,"dummy",field(float(yamato.range)-1.0,0))
	ticks(cancel,5)
	check(caster.has("yamato_target"),"channel started")
	cancel.units.erase(doomed)
	ticks(cancel,1)
	check(not caster.has("yamato_target") and int(caster.get("yamato_ready_tick",0))==0,"target death cancels channel without cooldown")
	# 低血目标即使过了候补等待时间也只会被激光攻击。
	var small = bare(42,{"races":["terran","zerg"]})
	var picky = small.spawn_unit(0,"battlecruiser",field(0,0))
	small.spawn_unit(1,"zergling",field(5,0))
	check(float(small.catalog.zergling.hp)<float(yamato.fallback_min_target_hp),"zergling is below the lower yamato threshold")
	ticks(small,ceili(float(yamato.fallback_delay_seconds)*rate)+1)
	check(not picky.has("yamato_target"),"yamato ignores targets below the lower threshold")
	# 选目标：优先单位而不是结构体，单位间取生命+护盾最高者。
	var choice = Sim.new(1)
	tune(choice,"dummy",{"speed":0,"damage":0,"hp":1000})
	var vault: Dictionary = choice.units.filter(func(u): return u.kind=="treasury" and u.team==1)[0]
	var picker = choice.spawn_unit(0,"battlecruiser",vault.pos-Vector2(7,0))
	var weak = choice.spawn_unit(1,"dummy",vault.pos-Vector2(2,1.5))
	var strong = choice.spawn_unit(1,"dummy",vault.pos-Vector2(2,-1.5))
	weak.hp = 500
	strong.hp = 900
	ticks(choice,1)
	check(int(picker.get("yamato_target",0))==strong.id and weak.id!=strong.id,"yamato prefers the toughest unit over structures")
	# 镜像对称。
	var mirror = bare()
	mirror.spawn_unit(0,"battlecruiser",field(-8,0))
	mirror.spawn_unit(1,"battlecruiser",field(8,0))
	ticks(mirror,600)
	var survivors: Array = [mirror.units.filter(func(u): return u.team==0),mirror.units.filter(func(u): return u.team==1)]
	var even: bool = survivors[0].size()==survivors[1].size() and (survivors[0].is_empty() or is_equal_approx(survivors[0][0].hp,survivors[1][0].hp))
	check(even and mirror.kills[0]==mirror.kills[1] and is_equal_approx(mirror.damage_done[0],mirror.damage_done[1]) and mirror.damage_done[0]>0,"battlecruiser duel is symmetric")

class YamatoSearchProbe extends Sim:
	var searches := 0

	func _nearby(pos: Vector2, radius: float) -> Array:
		searches += 1
		return super._nearby(pos,radius)

## 仅驱动技能组件，每次调用读取当下血盾；不让普通攻击、移动和回血改变边界条件。
func _yamato_fallback() -> void:
	var sim := YamatoSearchProbe.new(42,{"structures":false})
	var ship := sim.spawn_unit(0,"battlecruiser",field(0,0))
	var cannon = sim.skill_system.get_component(ship,"yamato")
	var config: Dictionary = cannon.config
	check(config.min_target_hp==300 and config.fallback_min_target_hp==150 and config.fallback_delay_seconds==0.5,"yamato uses both configured thresholds and the half-second wait")
	var delay := ceili(float(config.fallback_delay_seconds)*float(sim.rules.tick_rate))
	var channel := ceili(float(config.channel_seconds)*float(sim.rules.tick_rate))
	sim.spawn_unit(1,"hellbat_mech",field(8,0))
	sim.spawn_unit(1,"dummy",field(float(config.range)+1,0))
	sim._build_buckets()
	for i in range(delay+1):
		sim.tick+=1
		cannon.step(sim,ship,{})
	check(not cannon.state.has("yamato_target"),"ineligible and out-of-range enemies do not charge the cannon")
	sim.tick+=1
	var target := sim.spawn_unit(1,"dummy",field(8,2))
	target.hp=200
	sim._build_buckets()
	check(not cannon.step(sim,ship,{}),"a newly eligible target starts a fresh wait after idle time")
	sim.tick+=delay-1
	target.hp=149
	check(not cannon.step(sim,ship,{}),"losing the last eligible target cancels the pending wait")
	sim.tick+=1
	target.hp=100
	target.shield=50
	check(not cannon.step(sim,ship,{}),"exactly 150 combined health starts a new wait")
	sim.tick+=delay-1
	check(not cannon.step(sim,ship,{}),"the lower tier cannot cast one tick early")
	sim.tick+=1
	check(cannon.step(sim,ship,{}) and cannon.state.get("yamato_target")==target.id,"exactly 150 combined health qualifies at the deadline")
	check(cannon.state.get("yamato_fire_tick")==sim.tick+channel,"the waiting period is separate from the normal channel")
	sim.tick+=channel
	var hits := {}
	cannon.step(sim,ship,hits)
	check(hits.has(target.id),"the fallback shot resolves on its selected target")
	var searches_before := sim.searches
	sim.tick=int(cannon.state.yamato_ready_tick)-1
	check(not cannon.step(sim,ship,{}) and sim.searches==searches_before,"a cooling cannon does not search")
	sim.tick+=1
	check(not cannon.step(sim,ship,{}) and sim.searches==searches_before+1,"the delay starts fresh when cooldown finishes")
	var vault := sim.spawn_unit(1,"treasury",field(8,1))
	vault.hp=140
	vault.shield=0
	sim._build_buckets()
	sim.tick+=delay-1
	check(not cannon.step(sim,ship,{}),"a cooling cannon did not prepay any part of the next wait")
	sim.tick+=1
	vault.shield=120
	check(cannon.step(sim,ship,{}) and cannon.state.get("yamato_target")==vault.id,"fallback ranks units and structures by current health plus shields at the deadline")

	# 第二艘单独计时。在等待的第二步同时出现高血建筑和恰好 300 血盾的单位。
	var reinforcement := sim.spawn_unit(0,"battlecruiser",field(0,1))
	var second_cannon = sim.skill_system.get_component(reinforcement,"yamato")
	sim._build_buckets()
	check(not second_cannon.step(sim,reinforcement,{}),"a new ship starts its own lower-tier wait")
	sim.tick+=1
	target.hp=250
	vault.shield=260
	check(second_cannon.step(sim,reinforcement,{}) and second_cannon.state.get("yamato_target")==target.id,"the 300 tier interrupts the wait immediately and keeps its unit preference")

## 按 main.gd 的顺序驱动大和舰精灵动画：步前快照/观察 → step → 观察 → 事件 → 观察；画面时钟每步 0.05 秒。
## 历史恶火散开对照，以及当前小型单位碰撞配置和交战行为。
func _playtest_fixes() -> void:
	var legacy: Dictionary = Catalog.units().hellbat.duplicate(true)
	legacy.collision_radius = 0.6
	legacy.separate_when_stopped = false
	var spread: Dictionary = Catalog.units().hellbat.duplicate(true)
	spread.collision_radius = 0.75
	Catalog.extra_units = {"dummy":DUMMY, "post":PLAYTEST_POST, "artillery":PLAYTEST_ARTILLERY, "hellbat_legacy":legacy, "hellbat_spread_reference":spread}
	_hellion_data()
	_hellion_splash()
	_melee_engages_long_range_attacker()
	_melee_stays_with_army()
	_engage_respects_layers_and_radius()
	Catalog.extra_units = {"dummy":DUMMY}

## 静止、无伤害、极高生命的靶子，只用来吸引火力。
const PLAYTEST_POST := {"name":"测试靶","symbol":"?","race":"zerg","status":"ready","cost":100,"hp":1000000,"armor_type":"heavy","armor":0,"damage":0,"interval":1,"range":0,"speed":0,"splash":0,"color":"ffffff","role":"测试","counter":"测试","layer":"ground","target_layers":["ground"],"size":[1,1]}
## 固定测试炮沿用旧版双圈参数，以同一火力衡量两种恶火队形的重叠和生命损失。
const PLAYTEST_ARTILLERY := {"name":"测试远程炮","symbol":"?","race":"zerg","status":"ready","cost":100,"hp":1000000,"armor_type":"heavy","armor":0,"damage":15,"interval":1.5,"range":13,"speed":0,"splash":2.5,"splash_multiplier":0.3,"splash_inner_ratio":0.5,"splash_inner_multiplier":0.6,"color":"ffffff","role":"测试","counter":"测试","layer":"ground","target_layers":["ground"],"size":[1.6,1.6],"collision_radius":0.8}

func _hellion_data() -> void:
	var hellbat: Dictionary = Catalog.units().hellbat
	var expected := {"rifle":0.30,"hellbat":0.5625,"hellbat_mech":0.5,"zergling":0.28125,
		"baneling":0.375,"hydralisk":0.3375,"vanguard":0.3375,"adept":0.375}
	var catalog := Catalog.units()
	check(catalog.hellbat_mech["size"] == [1.125, 1.125] and catalog.hellbat_mech.hp == 135, "Hellbat size and health match the balance settings")
	check(catalog.zergling["size"] == [0.75, 0.75], "zergling model measures 0.75 cells on both axes")
	for kind in expected:
		check(is_equal_approx(float(catalog[kind].collision_radius), float(expected[kind])), "configured ground collision radius: "+kind)
	check(bool(hellbat.separate_when_stopped), "hellion spreads out during attack cooldown like marines")

## 六辆恶火从紧密方阵冲向一排靶子；身后的远程炮持续溅射。返回 {splash 暴露度, 恶火实际损失生命}。
func _hellion_run(kind: String) -> Dictionary:
	var sim = bare()
	var hellions: Array = []
	for i in range(6):
		hellions.append(sim.spawn_unit(0, kind, field(-38.0 + float(i % 2) * 1.2, -3.0 + float(i / 2) * 1.2)))
	for i in range(5):
		sim.spawn_unit(1, "post", field(-28.0, -5.0 + float(i) * 2.0))
	sim.spawn_unit(1, "artillery", field(-20.0, -1.0))
	ticks(sim, 200)
	var artillery: Dictionary = sim.definitions.artillery.primary_weapon_data
	var exposure := 0.0
	for a in hellions:
		for b in hellions:
			if a.id == b.id:
				continue
			var distance: float = a.pos.distance_to(b.pos)
			if distance <= float(artillery.splash):
				exposure += WeaponDefinition.splash_damage_multiplier(artillery, distance)
	var lost := 0.0
	for unit in hellions:
		lost += float(Catalog.units()[kind].hp) - maxf(0.0, float(unit.hp))
	return {"exposure":exposure / float(hellions.size()), "lost":lost}

func _hellion_splash() -> void:
	var before := _hellion_run("hellbat_legacy")
	var after := _hellion_run("hellbat_spread_reference")
	print("HELLION splash exposure per shot %.3f -> %.3f, hp lost %.1f -> %.1f" % [before.exposure, after.exposure, before.lost, after.lost])
	check(float(after.exposure) < float(before.exposure) * 0.75, "hellions settle with at least 25% less test artillery splash overlap")
	check(float(after.lost) < float(before.lost), "hellions take less real splash damage than with the old radius")

## 一只跳虫沿行军路线前进，路线侧方11格外有远程溅射炮开火：跳虫必须转向攻击炮，不能继续沿路线离开交战。
func _melee_engages_long_range_attacker() -> void:
	var sim = bare()
	var ling: Dictionary = sim.spawn_unit(0, "zergling", field(-38.0, 0.0))
	var gun: Dictionary = sim.spawn_unit(1, "artillery", field(-28.0, 11.0))
	var was_hit := false
	var closest := INF
	for i in range(200):
		sim.step()
		if float(ling.hp) < float(Catalog.units().zergling.hp):
			was_hit = true
		closest = minf(closest, ling.pos.distance_to(gun.pos))
	check(closest < 2.5, "zergling closes in on the long-range attacker (closest %.1f)" % closest)
	check(float(gun.hp) < float(PLAYTEST_ARTILLERY.hp), "zergling actually attacks the long-range attacker")
	check(ling.pos.x < field(-18.0, 0.0).x, "zergling does not run off along the march route (x %.1f)" % ling.pos.x)
	check(was_hit or float(gun.hp) < float(PLAYTEST_ARTILLERY.hp), "scenario exercises the long-range engagement")

## 狂热者与追猎者同行；敌方远程炮在追猎者射程外轰击：近战不能独自沿路线冲走，应和部队一起压向敌人。
func _melee_stays_with_army() -> void:
	var sim = bare()
	var zealot: Dictionary = sim.spawn_unit(0, "vanguard", field(-38.0, 0.0))
	var stalker: Dictionary = sim.spawn_unit(0, "stalker", field(-39.0, 0.0))
	var gun: Dictionary = sim.spawn_unit(1, "artillery", field(-34.0, 13.0))
	var spread := 0.0
	for i in range(120):
		sim.step()
		spread = maxf(spread, zealot.pos.distance_to(stalker.pos))
	check(zealot.pos.distance_to(gun.pos) < 3.0, "melee unit engages the attacker instead of marching past it")
	check(spread < 12.0, "melee unit stays within reach of its army (max gap %.1f)" % spread)

func _engage_respects_layers_and_radius() -> void:
	var sim = bare()
	var ling: Dictionary = sim.spawn_unit(0, "zergling", field(-38.0, 0.0))
	sim.spawn_unit(1, "viking", field(-36.0, 7.0))
	sim.spawn_unit(1, "post", field(-38.0, float(sim.rules.engage_radius) + 6.0))
	ticks(sim, 40)
	check(ling.pos.x > field(-33.0, 0.0).x and absf(ling.pos.y - field(0, 0).y) < 2.0, "ground melee ignores air and out-of-radius enemies and keeps marching")

## 哨兵：500 矿一组 2 名；防御护盾不叠开；回盾优先于攻击，并在前线消失后后撤。
func _sentry() -> void:
	_sentry_pack()
	_sentry_shield_not_doubled()
	_sentry_shield_opens_after_cover_ends()
	_sentry_restore_rules()
	_sentry_attack_and_retreat()

func _sentry_quiet():
	var sim = bare()
	tune(sim, "sentry", {"speed":0, "energy_regen":0, "shield_regen":0})
	tune(sim, "vanguard", {"speed":0, "shield_regen":0, "skills":{}})
	tune(sim, "dummy", {"speed":0, "damage":0, "hp":100000})
	return sim

func _sentry_pack() -> void:
	var stats: Dictionary = Catalog.units().sentry
	check(int(stats.cost)==500 and int(stats.spawn_count)==2 and int(stats.gas_cost)==0 and int(stats.core_cost)==0, "sentry pack is 500 minerals for 2")
	check(is_equal_approx(float(stats.attack_modes[0].damage), 4.5) and is_equal_approx(float(stats.attack_modes[0].shield_bonus), 4.0), "sentry damage is half of 9; shield bonus stays 4")
	check(is_equal_approx(float(stats.skills.aura.energy_cost), 100.0) and is_equal_approx(float(stats.skills.aura.radius), 4.5) and is_equal_approx(float(stats.skills.aura.duration), 12.86), "guardian shield keeps radius 4.5 and duration 12.86, costs 100")
	check(int(stats.energy)==200 and is_equal_approx(float(stats.initial_energy), 50.0), "sentry energy pool stays 200 / 50")
	var restore: Dictionary = stats.skills.shield_restore
	check(int(restore.max_targets)==2 and is_equal_approx(float(restore.shield_per_pulse), 5.0) and is_equal_approx(float(restore.energy_per_pulse), 2.0) and is_equal_approx(float(restore.pulse_seconds), 0.5), "restore is +5 shield and -2 energy per 0.5s")
	var sim = bare(42, {"races":["protoss","protoss"], "start_minerals":500})
	check(sim.formation_cost([{"kind":"sentry","cell":0}])==500, "one sentry slot costs the pack price")
	check(sim.buy(0, "sentry", 4)=="" and sim.minerals[0]==0, "buying one sentry pack spends 500")
	check(sim.refund_value(0, 4)==500 and sim.sell(0, 4)=="" and sim.minerals[0]==500, "undeployed sentry pack refunds 500")
	check(sim.buy(0, "sentry", 4)=="", "rebuy sentry pack")
	sim.tick=sim.next_wave_tick-1
	sim.step()
	var born := 0
	for unit in sim.units:
		if unit.team==0 and unit.kind=="sentry":born+=1
	check(born==2, "one pack spawns two sentries")
	var held: int = sim.minerals[0]
	check(sim.refund_value(0, 4)==0 and sim.sell(0, 4)=="" and sim.minerals[0]==held, "deployed sentry pack refunds nothing")
	var ai = AI.new(2, "protoss")
	check(not ai._affordable("sentry", 499, 0, 0) and ai._affordable("sentry", 500, 0, 0), "AI prices a sentry pack at 500")
	var poor: Array = ai.buy_list([], [], 499)
	check(poor.size()>0 and not poor.any(func(slot): return slot.kind=="sentry"), "AI does not buy a sentry pack below 500")

func _sentry_shield_not_doubled() -> void:
	var sim = _sentry_quiet()
	var radius: float = float(sim.catalog.sentry.skills.aura.radius)
	var reduction: float = float(sim.catalog.sentry.skills.aura.ranged_damage_reduction)
	var opener = sim.spawn_unit(0, "sentry", field(0, 0))
	opener.energy=100
	var ally = sim.spawn_unit(0, "vanguard", field(1, 0))
	sim.spawn_unit(1, "dummy", field(4, 0))
	sim.step()
	check(is_equal_approx(float(opener.energy), 0.0) and sim.tick<int(opener.aura_until_tick), "sentry spends 100 energy to open guardian shield")
	var inside = sim.spawn_unit(0, "sentry", field(2, 0))
	inside.energy=200
	var outside = sim.spawn_unit(0, "sentry", field(radius+2.5, 0))
	outside.energy=200
	sim.step()
	check(is_equal_approx(float(inside.energy), 200.0) and int(inside.get("aura_until_tick", 0))==0, "sentry inside an open shield does not open its own")
	check(is_equal_approx(float(outside.energy), 100.0) and sim.tick<int(outside.aura_until_tick), "sentry outside that shield still opens its own")
	check(is_equal_approx(float(sim.aura_modifiers[ally.id].reduction), reduction) and reduction<reduction*2.0, "overlapping sentries do not double the shield reduction")

func _sentry_shield_opens_after_cover_ends() -> void:
	var sim = _sentry_quiet()
	var skills: Dictionary = sim.catalog.sentry.skills.duplicate(true)
	skills.aura.duration=0.5
	skills.aura.cooldown=0.5
	tune(sim, "sentry", {"speed":0, "energy_regen":0, "shield_regen":0, "skills":skills})
	var opener = sim.spawn_unit(0, "sentry", field(0, 0))
	opener.energy=100
	var covered = sim.spawn_unit(0, "sentry", field(2, 0))
	covered.energy=200
	sim.spawn_unit(1, "dummy", field(4, 0))
	sim.step()
	var until: int = int(opener.aura_until_tick)
	check(is_equal_approx(float(covered.energy), 200.0) and sim.tick<until, "covered sentry waits while the first shield is up")
	while sim.tick<until:
		sim.step()
	check(is_equal_approx(float(covered.energy), 100.0) and sim.tick<int(covered.aura_until_tick), "covered sentry opens its shield once the other shield disappears")

func _sentry_restore_rules() -> void:
	var sim = _sentry_quiet()
	var pulse: int = ceili(float(sim.catalog.sentry.skills.shield_restore.pulse_seconds)*float(sim.rules.tick_rate))
	var sentry = sim.spawn_unit(0, "sentry", field(0, 0))
	sentry.energy=40
	var shields: Array = [10.0, 20.0, 30.0]
	var allies: Array = []
	for i in range(3):
		var ally = sim.spawn_unit(0, "vanguard", field(-2.0-float(i), 0))
		ally.shield=shields[i]
		allies.append(ally)
	var enemy = sim.spawn_unit(1, "dummy", field(4, 0))
	var enemy_hp: float = enemy.hp
	ticks(sim, pulse-1)
	check(is_equal_approx(float(allies[0].shield), shields[0]) and is_equal_approx(float(sentry.energy), 40.0) and is_equal_approx(enemy.hp, enemy_hp), "restore waits until the 0.5s settlement")
	sim.step()
	check(is_equal_approx(float(allies[0].shield), shields[0]+5.0) and is_equal_approx(float(allies[1].shield), shields[1]+5.0) and is_equal_approx(float(allies[2].shield), shields[2]), "one sentry restores its two lowest shields and leaves the third")
	check(is_equal_approx(float(sentry.energy), 38.0), "two restores still spend 2 energy per 0.5s")
	check(is_equal_approx(enemy.hp, enemy_hp), "restore takes priority over attacking")
	var other = _sentry_quiet()
	var first = other.spawn_unit(0, "sentry", field(0, 0))
	var second = other.spawn_unit(0, "sentry", field(0.4, 0))
	first.energy=40
	second.energy=40
	var shared = other.spawn_unit(0, "vanguard", field(-1.5, 0))
	shared.shield=25
	other.spawn_unit(1, "dummy", field(4, 0))
	ticks(other, pulse)
	check(is_equal_approx(float(shared.shield), 30.0), "two sentries do not restore the same unit")
	check(is_equal_approx(float(first.energy), 38.0) and is_equal_approx(float(second.energy), 40.0), "only the sentry that locked the target spends energy")

func _sentry_attack_and_retreat() -> void:
	var sim = _sentry_quiet()
	var pulse: int = ceili(float(sim.catalog.sentry.skills.shield_restore.pulse_seconds)*float(sim.rules.tick_rate))
	var sentry = sim.spawn_unit(0, "sentry", field(0, 0))
	sentry.energy=0
	var ally = sim.spawn_unit(0, "vanguard", field(-3, 0))
	var enemy = sim.spawn_unit(1, "dummy", field(4, 0))
	var before: float = enemy.hp
	ticks(sim, pulse-1)
	check(is_equal_approx(enemy.hp, before), "sentry beam waits a full 0.5s")
	sim.step()
	check(is_equal_approx(before-enemy.hp, 4.5), "full nearby shields let the sentry attack for half its old damage")
	var moving = bare()
	tune(moving, "vanguard", {"speed":0, "shield_regen":0, "skills":{}})
	tune(moving, "dummy", {"speed":0, "damage":0, "hp":100000})
	var runner = moving.spawn_unit(0, "sentry", field(0, 0))
	runner.energy=0
	var foe = moving.spawn_unit(1, "dummy", field(4, 0))
	var x0: float = runner.pos.x
	ticks(moving, 20)
	check(runner.pos.x<x0 and is_equal_approx(foe.hp, float(moving.catalog.dummy.hp)), "lone sentry retreats and does not push into the enemy")
	var wave = moving.spawn_unit(0, "vanguard", field(-30, 0))
	var gap: float = runner.pos.distance_to(wave.pos)
	var x1: float = runner.pos.x
	ticks(moving, 30)
	check(runner.pos.x<x1 and runner.pos.distance_to(wave.pos)<gap and is_equal_approx(foe.hp, float(moving.catalog.dummy.hp)), "sentry follows the next wave instead of the enemy")
	var falling = bare()
	tune(falling, "vanguard", {"speed":0, "shield_regen":0, "skills":{}})
	tune(falling, "dummy", {"speed":0, "damage":0, "hp":100000})
	var fighter = falling.spawn_unit(0, "sentry", field(0, 0))
	fighter.energy=0
	var front = falling.spawn_unit(0, "vanguard", field(-3, 0))
	var target = falling.spawn_unit(1, "dummy", field(4, 0))
	ticks(falling, pulse)
	check(target.hp<100000.0, "sentry attacks while a nearby attacker still has a full shield")
	var left: float = target.hp
	var x2: float = fighter.pos.x
	front.hp=0
	ticks(falling, 20)
	check(fighter.pos.x<x2-0.5 and is_equal_approx(target.hp, left), "sentry retreats once nearby attackers are dead and stops shooting")

## 新增待运行回归：编队限速只进入普通行军入口，不改变原始移动/闪现接口。
func _formation_pace() -> void:
	for team in range(2):
		for kind in ["archon","stalker","hydralisk"]:
			var sim=bare()
			var unit=sim.spawn_unit(team,kind,field(0,0))
			var base: float=float(sim.definitions[kind].speed)
			var radius: float=float(sim.catalog[kind].skills.formation_pace.radius)
			var same=sim.spawn_unit(team,kind,field(1,0))
			var enemy=sim.spawn_unit(1-team,"medic",field(2,0))
			sim._build_buckets()
			check(is_equal_approx(sim._march_speed(unit),base),"same kind and enemy do not cap %s/%d" % [kind,team])
			var friend=sim.spawn_unit(team,"medic",field(3,0))
			sim._build_buckets()
			var pace: float=float(sim.definitions.medic.speed)
			check(is_equal_approx(sim._march_speed(unit),pace),"other-kind mobile support sets march pace %s/%d" % [kind,team])
			check(is_equal_approx(sim._movement_speed(unit),base),"ordinary movement mechanics and idle drift keep original speed")
			friend.root_until_tick=sim.tick+100
			friend.slow_until_tick=sim.tick+100
			friend.slow_multiplier=0.1
			check(is_equal_approx(sim._march_speed(unit),pace),"companion temporary locks/slows never freeze or recursively slow march")
			unit.slow_until_tick=sim.tick+100
			unit.slow_multiplier=0.5
			check(is_equal_approx(sim._march_speed(unit),pace*0.5),"own slow still multiplies capped march speed")
			unit.root_until_tick=sim.tick+100
			check(sim._march_speed(unit)==0,"own root still prevents movement")
			unit.root_until_tick=0
			unit.slow_until_tick=0
			unit.attack_blocked_this_frame=true
			check(sim._march_speed(unit)==0,"own attack lock still prevents movement")
			unit.attack_blocked_this_frame=false
			friend.pos=field(radius,0)
			sim._build_buckets()
			check(is_equal_approx(sim._march_speed(unit),pace),"radius boundary included")
			friend.pos=field(radius+0.01,0)
			sim._build_buckets()
			check(is_equal_approx(sim._march_speed(unit),base),"outside radius restores own march speed")
			friend.pos=field(3,0)
			friend.hp=0
			sim._build_buckets()
			check(is_equal_approx(sim._march_speed(unit),base),"dead friend does not cap")
			var flyer=sim.spawn_unit(team,"void_ray",field(3,0))
			sim._build_buckets()
			var air_pace: float=minf(base,float(sim.definitions.void_ray.speed))
			check(is_equal_approx(sim._march_speed(unit),air_pace),"ordinary air allies count")
			var before: float=sim._march_speed(unit)
			sim.units.reverse()
			sim._build_buckets()
			check(is_equal_approx(sim._march_speed(unit),before),"unit iteration order does not alter reference pace")
	var mixed=bare()
	var archon=mixed.spawn_unit(0,"archon",field(0,0))
	var stalker=mixed.spawn_unit(0,"stalker",field(2,0))
	mixed._build_buckets()
	var archon_base: float=float(mixed.definitions.archon.speed)
	check(is_equal_approx(mixed._march_speed(archon),archon_base) and is_equal_approx(mixed._march_speed(stalker),archon_base),"archon and stalker are different categories without mutual recursive cap")
	var slow=mixed.spawn_unit(0,"medic",field(-2,0))
	mixed._build_buckets()
	check(is_equal_approx(mixed._march_speed(archon),float(mixed.definitions.medic.speed)),"slowest nearby type sets reference")
	tune(mixed,"medic",{"speed":0})
	mixed._build_buckets()
	check(is_equal_approx(mixed._march_speed(archon),archon_base),"zero base speed does not freeze march")
	var isolated=bare()
	var solo=isolated.spawn_unit(0,"stalker",field(0,0))
	isolated.spawn_unit(0,"locust",field(1,0))
	isolated.spawn_unit(0,"tower",field(2,0))
	isolated._build_buckets()
	check(is_equal_approx(isolated._march_speed(solo),float(isolated.definitions.stalker.speed)),"summons and structures do not set march pace")
	check(not isolated.catalog.zergling.skills.has("formation_pace"),"zergling combat mobility unchanged")

	var blink=preload("res://scripts/skills/blink.gd").new()
	blink.configure("blink",stalker,mixed.catalog.stalker.skills.blink)
	stalker.shield=0
	stalker.last_hit_tick=mixed.tick
	var moves: Dictionary={}
	var threat=mixed.spawn_unit(1,"dummy",stalker.pos+Vector2(3,0))
	var origin: Vector2=stalker.pos
	check(blink.step(mixed,stalker,threat,1.0/float(mixed.rules.tick_rate),moves),"mixed army retains damage-triggered stalker blink")
	check(moves.has(stalker.id) and is_equal_approx(origin.distance_to(moves[stalker.id]),float(mixed.catalog.stalker.skills.blink.distance)),"blink distance is not limited by formation pace")

## 经过正常攻击结算区分主目标与溅射，避免仅凭受伤时间错误触发后撤。
func _adepts() -> void:
	for scenario in ["ground", "air", "splash", "full_shield"]:
		var sim = bare()
		tune(sim, "adept", {"speed":0, "damage":0, "shield_regen":0})
		var attacker_layer := "air" if scenario == "air" else "ground"
		tune(sim, "rifle", {"layer":attacker_layer, "speed":0, "skills":{}, "splash":3 if scenario=="splash" else 0})
		var adept: Dictionary = sim.spawn_unit(0, "adept", field(0,0))
		if scenario != "full_shield":
			adept.shield = 10.0
		if scenario == "splash":
			tune(sim, "dummy", {"speed":0, "damage":0})
			sim.spawn_unit(0, "dummy", field(2,0))
		sim.spawn_unit(1, "rifle", field(4,0))
		var initial_shield: float = adept.shield
		check(wait_until(sim,func(): return adept.shield < initial_shield,30)>0, "adept actually takes a hit: "+scenario)
		sim.step()
		check(adept.has("shade_position") == (scenario=="ground"), "only a direct ground hit against low shields starts retreat: "+scenario)
		if scenario=="ground":
			var retreat_origin: Vector2 = adept.pos
			var retreat: Dictionary = sim.catalog.adept.skills.psionic_transfer
			check(wait_until(sim,func(): return sim.teleports.has(adept.id),60)>0, "retreat shade resolves")
			check(adept.pos.is_equal_approx(retreat_origin - Vector2.RIGHT * float(retreat.retreat_distance)), "retreat teleports away from the attacker")

	var waves = bare(42,{"races":["protoss","terran"], "start_minerals":280, "first_wave_seconds":0.05})
	var rate := int(waves.rules.tick_rate)
	check(waves.buy(0,"adept",0)=="" and waves.minerals[0]==0, "one 280-mineral adept pack")
	waves.step()
	var first_wave: Array = waves.units.duplicate()
	check(first_wave.size()==2 and first_wave.all(func(u):return u.adept_tactic=="retreat"), "two adepts spawn with the default tactic")
	check(waves.set_adept_tactic(0,"support")=="" and first_wave.all(func(u):return u.adept_tactic=="retreat"), "tactic change preserves existing adepts")
	waves.next_wave_tick=waves.tick+1
	waves.step()
	var next_wave: Array = waves.units.filter(func(u):return u.born==waves.tick)
	check(next_wave.size()==2 and next_wave.all(func(u):return u.adept_tactic=="support"), "next wave takes the new tactic")
	if next_wave.size()!=2:return
	var advancing: Dictionary = next_wave[0]
	var origin: Vector2 = advancing.pos
	var forward := origin.direction_to(waves.base_pos(1))
	tune(waves, "dummy", {"speed":0, "damage":0, "hp":10000})
	waves.spawn_unit(1,"dummy",origin+forward*15)
	check(wait_until(waves,func():return advancing.has("shade_position"),rate)>0, "support sends a shade before reaching the enemy")
	check(wait_until(waves,func():return waves.teleports.has(advancing.id),rate*5)>0, "support shade teleports its owner near the enemy")
	check((advancing.pos-origin).dot(forward)>0, "support teleports forward")
	for i in range(rate*3):
		waves.step()
		if advancing.has("shade_position") or waves.teleports.has(advancing.id):
			check(false, "support transfer launched again for the same adept")
			break

func _viking_assault() -> void:
	var shop = bare(42, {"start_minerals":1980, "first_wave_seconds":0.05})
	var terran_roster := Catalog.race_units(shop.catalog, "terran")
	check(terran_roster.has("viking_assault") and AI.new(1,"terran").pool.has("viking_assault"), "Viking assault mech is available in the Terran shop and AI pool")
	check(not Catalog.race_units(shop.catalog, "protoss").has("viking_assault"), "Viking assault mech is exclusive to Terrans")
	var saved := [{"kind":"viking","cell":0}]
	check(shop.submit_formation(0, saved).is_empty(), "a saved Viking fighter group still loads by its original ID")
	check(shop.buy(0, "viking_assault", 1).is_empty() and shop.minerals[0] == 0, "990 minerals buy a separate group of Viking assault mechs")
	shop.step()
	var fighters: Array = shop.units.filter(func(unit): return unit.kind == "viking")
	var mechs: Array = shop.units.filter(func(unit): return unit.kind == "viking_assault")
	check(fighters.size() == 2 and mechs.size() == 3, "one fighter group and one assault group deploy two aircraft and three ground mechs")
	check(shop.catalog.viking.layer == "air" and shop.catalog.viking_assault.layer == "ground", "the two Viking forms occupy different target layers")

	for tag in ["mechanical", "biological"]:
		var duel = bare()
		tune(duel, "dummy", {"tags":[tag], "armor":2, "speed":0, "damage":0})
		tune(duel, "viking", {"speed":0})
		duel.spawn_unit(0, "viking_assault", field(0,0))
		var aircraft: Dictionary = duel.spawn_unit(1, "viking", field(0,2))
		var ground: Dictionary = duel.spawn_unit(1, "dummy", field(3,0))
		var initial_hp := float(ground.hp)
		wait_until(duel, func(): return ground.hp < initial_hp, 40)
		var damage := 30 if tag == "mechanical" else 16
		check(ground.hp == initial_hp - damage and aircraft.hp == duel.catalog.viking.hp, "assault cannon ignores air and applies mechanical bonus before armor: " + tag)

## 两个购买项在战场上保持自己的形态、行军速度和攻击方式。
func _hellbat_mechs() -> void:
	var shop = bare(42, {"start_minerals":840, "first_wave_seconds":0.05})
	check(shop.buy(0,"hellbat",0)=="" and shop.minerals[0]==380, "460 minerals buy a pair of Hellions")
	check(shop.buy(0,"hellbat_mech",1)=="" and shop.minerals[0]==0, "380 minerals buy one Hellbat")
	shop.step()
	check(shop.units.filter(func(u): return u.kind=="hellbat").size()==2 and shop.units.filter(func(u): return u.kind=="hellbat_mech").size()==1, "one pack of each deploys two vehicles and one mech")

	for team in range(2):
		var raid = bare()
		tune(raid, "dummy", {"speed":0, "damage":0})
		var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var car: Dictionary = raid.spawn_unit(team, "hellbat", field(0,0))
		var escort: Dictionary = raid.spawn_unit(team, "hellbat_mech", car.pos - forward * 5)
		var start: Vector2 = car.pos
		var escort_start: Vector2 = escort.pos
		var rate := int(raid.rules.tick_rate)
		ticks(raid, rate)
		var distance := start.distance_to(car.pos)
		check(absf(distance - float(raid.catalog.hellbat.speed)) < 0.01 and distance > escort_start.distance_to(escort.pos), "the Hellion scouts at full vehicle speed ahead of its slower wave")
		var front: Dictionary = raid.spawn_unit(1-team, "dummy", car.pos + forward * 3.0)
		var rear: Dictionary = raid.spawn_unit(1-team, "dummy", car.pos + forward * 4.9)
		var side: Dictionary = raid.spawn_unit(1-team, "dummy", rear.pos + Vector2.UP * 1.5)
		var weapon: Dictionary = raid.definitions.hellbat.primary_weapon_data
		ticks(raid, 2 * rate + 1)
		check(car.kind == "hellbat" and not car.has("morph_start_tick"), "a Hellion stays in vehicle form throughout ground combat")
		check(front.hp == DUMMY.hp - weapon.damage and rear.hp == front.hp and side.hp == DUMMY.hp, "vehicle flame pierces the front and rear targets in one narrow line")

	for team in range(2):
		var sim = bare()
		tune(sim,"hellbat_mech",{"speed":0, "separate_when_stopped":false})
		tune(sim,"dummy",{"speed":0, "damage":0, "separate_when_stopped":false})
		var direction := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var mech: Dictionary = sim.spawn_unit(team,"hellbat_mech",field(0,0))
		var muzzle: Vector2 = mech.pos + direction * sim.body_radius(mech)
		# 0.5 格半径的假人，圆心距枪口 1.51 / 1.49 分别对应 1.01 / 0.99 格边缘间距。
		var primary: Dictionary = sim.spawn_unit(1-team,"dummy",muzzle + direction * 1.51)
		ticks(sim, int(sim.rules.tick_rate))
		check(primary.hp == DUMMY.hp and mech.attack_serial == 0, "Hellbat holds fire at a 1.01-grid edge gap")
		primary.pos = muzzle + direction * 1.49
		var hp := float(DUMMY.hp)
		check(wait_until(sim,func(): return primary.hp < hp, 20)>0, "Hellbat hits at a 0.99-grid edge gap")

		sim = bare()
		tune(sim,"hellbat_mech",{"speed":0, "separate_when_stopped":false})
		tune(sim,"dummy",{"speed":0, "damage":0, "separate_when_stopped":false})
		tune(sim,"rifle",{"speed":0, "damage":0, "skills":{}, "separate_when_stopped":false})
		tune(sim,"viking",{"speed":0, "skills":{}})
		mech = sim.spawn_unit(team,"hellbat_mech",field(0,0))
		muzzle = mech.pos + direction * sim.body_radius(mech)
		primary = sim.spawn_unit(1-team,"dummy",muzzle + direction * 0.55)
		var light: Dictionary = sim.spawn_unit(1-team,"rifle",muzzle + direction * 1.30 + Vector2.UP * 0.2)
		var edge: Dictionary = sim.spawn_unit(1-team,"dummy",muzzle + direction * 1.30 + Vector2.DOWN * 0.6)
		var old_rim: Dictionary = sim.spawn_unit(1-team,"rifle",muzzle + direction * 1.40 + Vector2.DOWN * 0.3)
		var side: Dictionary = sim.spawn_unit(1-team,"dummy",muzzle + direction * 1.1 + Vector2.UP * 1.25)
		var far_target: Dictionary = sim.spawn_unit(1-team,"dummy",muzzle + direction * 2.1)
		var aircraft: Dictionary = sim.spawn_unit(1-team,"viking",muzzle + direction * 1.6)
		var ally: Dictionary = sim.spawn_unit(team,"dummy",muzzle + direction * 1.7)
		check(wait_until(sim,func(): return primary.hp < hp, 20)>0, "hellbat fires at a ground target")
		check(sim.events.any(func(e): return e.type == "cone_attack" and is_equal_approx(e.length,1.0) and is_equal_approx(e.angle_degrees,45.0)), "Hellbat flame uses a 45-degree sector reaching 1.0 from its muzzle")
		check(is_equal_approx(float(primary.hp),hp-24.0) and is_equal_approx(float(edge.hp),hp-24.0), "one hit on the primary and a ground unit whose body touches the cone")
		var light_damage := 49.0 - float(sim.catalog.rifle.armor)
		check(is_equal_approx(float(light.hp),float(sim.catalog.rifle.hp)-light_damage), "light splash target takes 24 + 25 before armor")
		check(is_equal_approx(float(old_rim.hp), float(sim.catalog.rifle.hp)), "targets in the old 1.5-grid sector but beyond the new 1.0-grid sector stay unharmed")
		check(side.hp==hp and far_target.hp==hp and ally.hp==hp and aircraft.hp==sim.catalog.viking.hp, "side, range, team and layer limit the flame cone")

## 变形组件可单独挂载，生产配置中的恶火不使用这个技能。
func _enable_test_morph(sim) -> void:
	var skills: Dictionary = sim.catalog.hellbat.skills.duplicate(true)
	skills.proximity_morph = {"target_kind":"hellbat_mech", "duration":2.0, "escort_speed":2.25}
	tune(sim, "hellbat", {"skills":skills})

func _proximity_morph() -> void:
	var solo = bare()
	_enable_test_morph(solo)
	var car: Dictionary = solo.spawn_unit(0,"hellbat",field(0,0))
	var original_id: int = car.id
	var full_speed := float(solo.catalog.hellbat.speed)
	var tick_rate := int(solo.rules.tick_rate)
	tune(solo,"viking",{"speed":0,"skills":{}})
	solo.spawn_unit(1,"viking",field(2,0))
	var start: Vector2 = car.pos
	solo.step()
	var solo_speed: float = start.distance_to(car.pos) * tick_rate
	check(solo_speed > 0.0 and solo_speed < full_speed and not car.has("morph_start_tick"), "solo Hellion advances at escort pace and ignores an aircraft in its own discovery range")
	car.hp = float(solo.catalog.hellbat.hp) * 0.5
	tune(solo,"dummy",{"speed":0,"damage":0})
	var own_discovery := float(solo.catalog.hellbat.range) * 1.5
	var enemy: Dictionary = solo.spawn_unit(1,"dummy",car.pos + Vector2.RIGHT * (own_discovery - 0.02))
	start = car.pos
	solo.step()
	check(car.has("morph_start_tick") and car.pos==start, "a ground enemy inside personal discovery range starts a stationary morph")
	var morph_ticks := ceili(float(solo.catalog.hellbat.skills.proximity_morph.duration) * tick_rate)
	enemy.pos += Vector2.RIGHT * 24.0
	ticks(solo,morph_ticks-2)
	check(car.kind=="hellbat" and car.pos==start, "vehicle stays stationary in its original form until the morph finishes")
	solo.step()
	check(car.kind=="hellbat_mech" and car.id==original_id and solo.by_id.get(original_id)==car, "transformation finishes on schedule with the same live unit")
	check(is_equal_approx(float(car.hp),float(solo.catalog.hellbat_mech.hp)*0.5), "morph preserves the health fraction even if the original contact leaves")
	solo.step()
	check(car.pos.distance_to(start)>0.0, "mech advances again after completing the morph")

	for ship in ["battlecruiser", "carrier"]:
		_hellion_supports_ship(ship)

	for team in range(2):
		_hellion_wave_contact(team, false)
		_hellion_wave_contact(team, true)

## 快速同伴也不能把随队速度抬至全速；前方舰艇的激光或拦截机交火属于真实支援目标。
func _hellion_supports_ship(kind: String) -> void:
	var sim = bare()
	_enable_test_morph(sim)
	tune(sim,"dummy",{"speed":8.0})
	tune(sim,"roach",{"speed":0, "damage":0, "skills":{}})
	var ship: Dictionary=sim.spawn_unit(0,kind,field(25,0))
	sim.wave+=1
	var vehicle: Dictionary=sim.spawn_unit(0,"hellbat",field(-25,0))
	sim.spawn_unit(0,"dummy",field(-29,3))
	var start: Vector2=vehicle.pos
	var rate := float(sim.rules.tick_rate)
	var escort := float(sim.catalog.hellbat.skills.proximity_morph.escort_speed)
	sim.step()
	check(absf(start.distance_to(vehicle.pos)*rate-escort)<0.01, "fast same-wave allies respect the escort speed cap")
	var target: Dictionary=sim.spawn_unit(1,"roach",ship.pos+Vector2.RIGHT*5.0)
	var hp := float(target.hp)
	check(wait_until(sim,func(): return target.hp<hp,80)>0, kind+" engages the enemy ahead of the new wave")
	start=vehicle.pos
	sim.step()
	check(absf(start.distance_to(vehicle.pos)*rate-float(sim.catalog.hellbat.speed))<0.01, kind+" fire draws full-speed reinforcements")
	ship.hp=0
	start=vehicle.pos
	sim.step()
	check(absf(start.distance_to(vehicle.pos)*rate-escort)<0.01, "losing the last fighting veteran restores escort pace")

## 先部署一名老兵，再部署有前哨和恶火的第二波。只有前方仍在战斗的老兵才让恶火独立侦察、全速增援。
func _hellion_wave_contact(team: int, veteran_ahead: bool) -> void:
	var sim = bare(42, {"start_minerals":600, "first_wave_seconds":0.05})
	_enable_test_morph(sim)
	tune(sim,"hellbat",{"spawn_count":1})
	tune(sim,"dummy",{"speed":1.8, "range":5, "damage":1})
	tune(sim,"roach",{"speed":0, "damage":0, "skills":{}})
	check(sim.buy(team,"dummy",0)=="", "first wave recruits a veteran")
	sim.step()
	var veteran: Dictionary = sim.units[0]
	check(sim.buy(team,"hellbat",1)=="", "next wave can add an advancing Hellion")
	sim.next_wave_tick=sim.tick+1
	sim.step()
	var scout: Dictionary = sim.units.filter(func(u): return u.kind=="dummy" and u.id!=veteran.id)[0]
	var vehicle: Dictionary = sim.units.filter(func(u): return u.kind=="hellbat")[0]
	var forward := Vector2.RIGHT if team==0 else Vector2.LEFT
	var rate := float(sim.rules.tick_rate)
	vehicle.pos=field(0,0)
	scout.pos=vehicle.pos+forward*8.0
	veteran.pos=vehicle.pos+forward*(35.0 if veteran_ahead else -35.0)
	var start: Vector2=vehicle.pos
	sim.step()
	check(absf(start.distance_to(vehicle.pos)*rate - float(sim.catalog.dummy.speed))<0.01, "an idle survivor leaves the new Hellion at its current wave's pace")
	var opponent: Dictionary = sim.spawn_unit(1-team,"roach",veteran.pos+forward*2.0)
	var initial_hp: float = opponent.hp
	check(wait_until(sim, func(): return opponent.hp<initial_hp, 30)>0, "old wave has actually exchanged fire")
	start=vehicle.pos
	sim.step()
	var expected_speed: float = sim.catalog.hellbat.speed if veteran_ahead else sim.catalog.dummy.speed
	check(absf(start.distance_to(vehicle.pos)*rate-expected_speed)<0.01, "only a fighting survivor ahead prompts full-speed reinforcement")
	var contact: Dictionary = sim.spawn_unit(1-team,"roach",scout.pos+forward*5.5)
	sim.step()
	if veteran_ahead:
		check(not vehicle.has("morph_start_tick"), "reinforcing Hellion ignores contact reported only by a new-wave scout")
		contact.pos=vehicle.pos+forward*4.0
		sim.step()
		check(vehicle.has("morph_start_tick"), "reinforcing Hellion starts morphing on its own contact")
	else:
		check(vehicle.has("morph_start_tick"), "in escort mode a ground sighting from the same wave triggers morphing beyond the Hellion's own discovery radius")

## 医疗运输机的自动双束、持续能耗及多机治疗占用。
func _medivacs() -> void:
	var shop=bare()
	check(not Catalog.race_units(shop.catalog,"terran",true).has("medic"),"retired medic hidden even in legacy shop")
	check(Catalog.race_units(shop.catalog,"terran").has("medivac"),"medivac playable")
	check(shop.kind_error(0,"medic")!="" and shop.validate_formation(formation("medic",1),9999)!="","retired medic rejected on purchase and restore")
	shop.formations[0]=[]
	shop.minerals[0]=850
	check(shop.buy(0,"medivac",0)=="" and shop.minerals[0]==0,"medivac group costs 850 minerals")
	check(int(shop.catalog.medivac.spawn_count)==2,"medivac group spawns two")
	check(shop.sell(0,0)=="" and shop.minerals[0]==850,"undeployed medivac group refunds 850")
	var weapon: Dictionary = shop.definitions.medivac.primary_weapon_data
	var config: Dictionary = shop.catalog.medivac.skills.medivac_healing
	check(is_equal_approx(weapon.delivery.tick_interval, 0.111 / 1.4) and weapon.healing == 1, "Medivac uses Faster real-time campaign healing")
	check(is_equal_approx(config.energy_cost, 0.33) and is_equal_approx(shop.catalog.medivac.energy_regen, 1.575), "Medivac energy drain and regeneration use the same clock")
	for team in range(2):
		var sim = bare()
		tune(sim, "medivac", {"speed":0, "energy_regen":0})
		tune(sim, "rifle", {"speed":0, "damage":0, "skills":{}})
		tune(sim, "hellbat", {"speed":0, "damage":0, "skills":{}})
		var craft: Dictionary = sim.spawn_unit(team, "medivac", field(0,0))
		var primary: Dictionary = sim.spawn_unit(team, "rifle", field(1,0))
		var secondary: Dictionary = sim.spawn_unit(team, "rifle", field(0,1))
		var reserve: Dictionary = sim.spawn_unit(team, "rifle", field(-1,0))
		var machine: Dictionary = sim.spawn_unit(team, "hellbat", field(0,-1))
		primary.hp = 10
		secondary.hp = 20
		reserve.hp = 40
		machine.hp = 1
		craft.hp = 50
		ticks(sim, 2 * int(sim.rules.tick_rate))
		var first_ticks := int(primary.hp) - 10
		var second_ticks := int(secondary.hp) - 20
		check(first_ticks >= 24 and first_ticks <= 25, "single beam averages 12.6 HP/s without rounding each pulse to a frame")
		check(second_ticks >= 23 and second_ticks <= first_ticks and reserve.hp == 40, "secondary beam runs its own clock after its first scan")
		check(machine.hp == 1 and craft.hp == 50, "only biological patients are eligible")
		check(is_equal_approx(craft.energy, 200.0 - 0.33 * (first_ticks + second_ticks)), "each applied pulse spends energy from its own craft")
		check(sim.active_beams.size() == 2 and sim.combat_units(team) == 0, "the two visible healing beams count as support")
		craft.energy = 0
		var hp_before: float = primary.hp
		ticks(sim, 4)
		check(primary.hp == hp_before and sim.active_beams.is_empty(), "empty Medivac stops channeling")
		tune(sim, "rifle", {"layer":"air"})
		craft.energy = 1.99
		ticks(sim, 4)
		check(primary.hp == hp_before, "restarting requires two energy even for the previous patient")
		craft.energy = 2
		ticks(sim, 8)
		check(primary.hp > hp_before and craft.energy < 1.99, "air biological patients can be healed after recharging")
		_medivac_shared_patient(team)
		_medivac_switch_cooldown(team)
	_medivac_patient_priority()
	var flee=bare()
	var craft=flee.spawn_unit(0,"medivac",field(0,0))
	flee.spawn_unit(1,"rifle",field(2,0))
	var before: float=craft.pos.x
	flee.step()
	check(craft.pos.x<before,"medivac retreats from anti-air threat")


func _medivac_shared_patient(team: int) -> void:
	var sim = bare()
	tune(sim, "medivac", {"speed":0, "energy_regen":0})
	tune(sim, "rifle", {"speed":0, "damage":0, "skills":{}})
	var first: Dictionary = sim.spawn_unit(team, "medivac", field(0,0))
	var second: Dictionary = sim.spawn_unit(team, "medivac", field(0,1))
	var patient: Dictionary = sim.spawn_unit(team, "rifle", field(1,0))
	patient.hp = 5
	ticks(sim, int(sim.rules.tick_rate))
	check(sim.active_beams.size() == 1 and patient.hp >= 16 and patient.hp <= 17, "overlapping Medivacs cannot stack healing on one patient")
	if sim.active_beams.size() != 1:
		return
	var owner_id: int = sim.active_beams[0].source_id
	var current: Dictionary = first if first.id == owner_id else second
	var standby: Dictionary = second if first.id == owner_id else first
	check(standby.energy == 200, "another craft's occupied patient costs the waiting Medivac no energy")
	current.energy = 0
	var before: float = patient.hp
	ticks(sim, 6)
	check(patient.hp > before and sim.active_beams.size() == 1 and sim.active_beams[0].source_id == standby.id, "ending a channel releases the patient to the other Medivac")
	patient.pos = field(7,0)
	before = patient.hp
	ticks(sim, 4)
	check(patient.hp == before and sim.active_beams.is_empty(), "discovery range alone cannot keep an out-of-range beam active")
	patient.pos = field(1,0)
	ticks(sim, 4)
	check(patient.hp > before, "returning to healing range starts a fresh channel")
	patient.hp = sim.catalog.rifle.hp
	ticks(sim, 2)
	check(sim.active_beams.is_empty(), "full patients release the healing channel")


# 固定 20 Hz 模拟步。治疗与副束扫描仍用各自的分步时间。
func _medivac_switch_cooldown(team: int) -> void:
	for dual in [true, false]:
		var sim = bare()
		tune(sim, "medivac", {"speed":0, "energy_regen":0})
		tune(sim, "rifle", {"speed":0, "damage":0, "skills":{}, "separate_when_stopped":false})
		sim.spawn_unit(team, "medivac", field(0,0))
		var primary: Dictionary = sim.spawn_unit(team, "rifle", field(1,0))
		var partner: Dictionary = sim.spawn_unit(team, "rifle", field(0,2))
		var next_patient: Dictionary = sim.spawn_unit(team, "rifle", field(-2,0))
		var full := float(sim.catalog.rifle.hp)
		primary.hp = 10
		partner.hp = 20 if dual else full
		sim.step()
		check(sim.active_beams.size() == (2 if dual else 1), "unused beams connect without a cooldown")
		primary.hp = full - 1
		sim.step()
		check(primary.hp == full and sim.active_beams.size() == (1 if dual else 0), "first pulse at 0.0793 fills the patient and releases its beam")
		next_patient.hp = full - 10
		var partner_before := float(partner.hp)
		ticks(sim, 2)
		# 双束的 0.17857 秒扫描早于 0.17929 秒解锁；单束空闲也不能借未用过的槽位。
		check(sim.active_beams.size() == (1 if dual else 0) and next_patient.hp == full - 10, "no replacement attaches early after a beam ends")
		if dual:
			check(partner.hp == partner_before + 1 and sim.active_beams.any(func(b): return b.target_id == partner.id), "unreleased beam keeps its original pulse schedule")
		sim.step()
		check(sim.active_beams.any(func(b): return b.target_id == next_patient.id) and next_patient.hp == full - 10, "replacement attaches after the cooldown without immediate healing")
		sim.step()
		if dual:
			check(next_patient.hp == full - 10, "replacement secondary pulse is not rounded earlier")
			sim.step()
		check(next_patient.hp == full - 9, "replacement first heals one normal pulse period after connecting")


func _medivac_patient_priority() -> void:
	var sim = bare()
	tune(sim, "medivac", {"speed":0, "energy_regen":0})
	tune(sim, "hellbat_mech", {"speed":0, "damage":0, "skills":{}})
	tune(sim, "rifle", {"speed":0, "damage":0, "skills":{}})
	sim.spawn_unit(0, "medivac", field(0,0))
	var primary: Dictionary = sim.spawn_unit(0, "hellbat_mech", field(2,0))
	var other_hellbat: Dictionary = sim.spawn_unit(0, "hellbat_mech", field(-2,0))
	var rifle: Dictionary = sim.spawn_unit(0, "rifle", field(0,2))
	primary.hp = 33
	other_hellbat.hp = 45
	rifle.hp = 20
	ticks(sim, 4)
	check(primary.hp > 33 and rifle.hp > 20 and other_hellbat.hp == 45, "primary prefers lowest life fraction, secondary prefers lowest current life and biological-mechanical units qualify")


## 爆虫从射程外自行接敌，最后一步应停在目标边缘，途中遇到友军仍要绕行。
func _baneling_approach() -> void:
	var start := field(0,0)
	for team in range(2):
		var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
		for blocked in [false, true]:
			var sim = bare()
			tune(sim, "dummy", {"speed":0, "damage":0})
			var bomb: Dictionary = sim.spawn_unit(team, "baneling", start)
			var heading := forward if blocked else (forward + Vector2.DOWN * 0.75).normalized()
			var enemy: Dictionary = sim.spawn_unit(1-team, "dummy", start + heading * 1.43)
			var blocker: Dictionary = {}
			if blocked:
				blocker = sim.spawn_unit(team, "dummy", start + forward * 0.5 + Vector2.DOWN * (float(sim.catalog.baneling.collision_radius) + float(DUMMY.collision_radius) - 0.1))
			var detonated := wait_until(sim, func(): return not sim.units.has(bomb), 24)
			var label := " (team %s, blocked %s)" % [team, blocked]
			check(detonated > 0 and enemy.hp == DUMMY.hp - 52, "approaching Baneling reaches its target and explodes once" + label)
			var touch: float = sim.body_radius(bomb) + sim.body_radius(enemy)
			check(absf(bomb.pos.distance_to(enemy.pos) - touch) < 0.001, "Baneling detonates at the collision boundary" + label)
			if blocked:
				check(blocker.hp == DUMMY.hp and bomb.pos.distance_to(blocker.pos) >= touch - 0.001,
					"Baneling goes around the friendly blocker without clipping or damaging it" + label)

	# 大目标已贴边，小目标圆心更近但尚在触发圈外。必须在本步接触时引爆。
	var mixed = bare()
	tune(mixed, "dummy", {"collision_radius":1.25, "speed":0, "damage":0})
	tune(mixed, "rifle", {"speed":0, "damage":0, "skills":{}})
	var bomb: Dictionary = mixed.spawn_unit(0, "baneling", start)
	var large: Dictionary = mixed.spawn_unit(1, "dummy", start + Vector2.RIGHT * (float(mixed.catalog.baneling.collision_radius) + float(mixed.catalog.dummy.collision_radius)))
	var small: Dictionary = mixed.spawn_unit(1, "rifle", start + Vector2.UP * 1.45)
	mixed.step()
	check(not mixed.units.has(bomb) and large.hp == DUMMY.hp - 52, "touching a larger enemy detonates immediately despite a closer enemy center")
	check(small.hp == mixed.catalog.rifle.hp, "the smaller enemy outside the blast remains unharmed")

## 同样基于碰撞半径的三类命中：贴身、圆形爆炸、带次目标倍率的正面顺劈。
func _zerg_contact_and_splash() -> void:
	_baneling_approach()
	var center := field(0,0)
	var hp := float(DUMMY.hp)
	for kind in ["zergling","broodling"]:
		var melee = bare()
		tune(melee,kind,{"speed":0,"separate_when_stopped":false})
		tune(melee,"dummy",{"speed":0,"damage":0})
		var attacker: Dictionary = melee.spawn_unit(0,kind,center)
		var victim: Dictionary = melee.spawn_unit(1,"dummy",center)
		var touch: float = melee.body_radius(attacker) + melee.body_radius(victim)
		victim.pos = center + Vector2(touch+0.05,0)
		ticks(melee,12)
		check(victim.hp==hp,"no melee damage before touching: "+kind)
		victim.pos = center + Vector2(touch,0)
		check(wait_until(melee,func(): return victim.hp<hp,20)>0,"melee hits when the collision circles touch: "+kind)

	for killed in [false,true]:
		var blast = bare()
		# 死亡引爆使用不同的碰撞半径，验证爆炸随虫体尺寸变化。
		var bomb_radius: float = 0.75 if killed else blast.catalog.baneling.collision_radius
		tune(blast,"baneling",{"speed":0,"separate_when_stopped":false,"collision_radius":bomb_radius})
		tune(blast,"dummy",{"speed":0,"damage":0})
		tune(blast,"viking",{"speed":0,"damage":0,"skills":{}})
		var bomb: Dictionary = blast.spawn_unit(0,"baneling",center)
		var contact := bomb_radius + float(DUMMY.collision_radius)
		var rim := contact + (0.875 * 4.0 / 3.0 - 0.375)
		var direct: Dictionary = blast.spawn_unit(1,"dummy",center + Vector2.RIGHT*(contact+0.05))
		var clips_rim: Dictionary = blast.spawn_unit(1,"dummy",center + Vector2.UP*(rim-0.01))
		var outside: Dictionary = blast.spawn_unit(1,"dummy",center + Vector2.DOWN*(rim+0.05))
		var ally: Dictionary = blast.spawn_unit(0,"dummy",center + Vector2(0,0.4))
		var airborne: Dictionary = blast.spawn_unit(1,"viking",center)
		ticks(blast,12)
		check(direct.hp==hp and bomb.hp>0,"baneling does not detonate with an edge gap")
		if killed:bomb.hp=0
		else:direct.pos = center + Vector2.RIGHT*contact
		check(wait_until(blast,func(): return direct.hp<hp,20)>0,"baneling damages at contact or when killed")
		ticks(blast,3)
		check(direct.hp==hp-52.0 and clips_rim.hp==hp-52.0,"blast hits overlapping disks exactly once")
		check(outside.hp==hp and ally.hp==hp and airborne.hp==blast.catalog.viking.hp,"blast excludes outside, ally and aircraft")

	for team in range(2):
		var cone = bare()
		tune(cone,"ultralisk",{"speed":0,"separate_when_stopped":false})
		var armor := 0.0 if team==0 else 3.0
		tune(cone,"dummy",{"speed":0,"damage":0,"armor":armor})
		tune(cone,"viking",{"speed":0,"damage":0,"skills":{}})
		var forward := Vector2.RIGHT if team==0 else Vector2.LEFT
		var ultra: Dictionary = cone.spawn_unit(team,"ultralisk",center)
		var muzzle: Vector2 = center + forward*1.25
		var direct: Dictionary = cone.spawn_unit(1-team,"dummy",muzzle + forward*1.5)
		ultra.locked_target_id = direct.id
		var side: Dictionary = cone.spawn_unit(1-team,"dummy",muzzle + forward*0.65 + Vector2.UP*1.04)
		var outside_angle: Dictionary = cone.spawn_unit(1-team,"dummy",muzzle + forward*0.21 + Vector2.DOWN*1.06)
		var beyond_tip: Dictionary = cone.spawn_unit(1-team,"dummy",muzzle + forward*1.55)
		var behind: Dictionary = cone.spawn_unit(1-team,"dummy",center - forward*3.0)
		var ally: Dictionary = cone.spawn_unit(team,"dummy",muzzle + forward)
		var air: Dictionary = cone.spawn_unit(1-team,"viking",muzzle + forward)
		check(is_equal_approx(cone.attack_reach(ultra,direct,cone._weapon_stats(ultra)),2.75),"ultralisk center to foe edge is radius plus one")
		check(wait_until(cone,func(): return direct.hp<hp,24)>0,"ultralisk reaches target at the outer edge")
		check(is_equal_approx(direct.hp,hp-(44.0-armor)) and is_equal_approx(side.hp,hp-(13.2-armor)),"ultralisk cone queues 100 and 30 percent before armor")
		check(outside_angle.hp==hp and beyond_tip.hp==hp,"ultralisk cleave stops at its 45-degree half-angle and one-grid length")
		check(behind.hp==hp and ally.hp==hp and air.hp==cone.catalog.viking.hp,"ultralisk cone excludes rear, friendly and airborne units")

## 原先两架医疗机会飞到同一跟随点，满血的后一架会盖住受击者。
func _air_contact() -> void:
	var origin := field(0, 0)
	for team in range(2):
		var sim = bare()
		var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var first: Dictionary = sim.spawn_unit(team, "medivac", origin + Vector2.UP * 0.8)
		var second: Dictionary = sim.spawn_unit(team, "medivac", origin + Vector2.DOWN * 0.8)
		var diameter: float = 2.0 * sim.body_radius(first)
		var follow: float = sim.catalog.medivac.skills.medivac_healing.follow_distance
		sim.spawn_unit(team, "mortar", origin + forward * follow)
		ticks(sim, int(sim.rules.tick_rate) * 2)
		check(first.pos.distance_to(second.pos) >= diameter - 0.001, "Medivacs keep separate space behind one tank")
		check((first.pos - origin).dot(forward) > 1.0 and (second.pos - origin).dot(forward) > 1.0,
			"avoiding a wingmate still allows both Medivacs to advance")

	var sim = bare()
	var dt := 1.0 / float(sim.rules.tick_rate)
	var a: Dictionary = sim.spawn_unit(0, "tempest", origin)
	var b: Dictionary = sim.spawn_unit(0, "tempest", origin)
	var moves := {}
	AirContact.resolve(sim, [a, b], moves, dt)
	check(moves.get(a.id, origin).y < origin.y and moves.get(b.id, origin).y > origin.y,
		"stationary overlapping aircraft separate in stable directions")
	for unit in [a, b]:
		check(origin.distance_to(moves.get(unit.id, origin)) <= sim._movement_speed(unit) * dt + 0.0001,
			"separation cannot teleport an aircraft")

	for kind in ["liberator", "overseer", "battlecruiser", "point_defense_drone"]:
		var fixed: Dictionary = sim.spawn_unit(0, kind, origin)
		match kind:
			"liberator": fixed.siege_state = "deploying"
			"overseer": fixed.watch_state = "deployed"
			"battlecruiser": fixed.yamato_target = a.id
		moves.clear()
		AirContact.resolve(sim, [a, fixed], moves, dt)
		check(moves.get(fixed.id, origin) == origin and moves.get(a.id, origin) != origin,
			kind + " occupies airspace without being pushed")

	var drone: Dictionary = sim.spawn_unit(0, "interceptor", origin)
	var cloaked: Dictionary = sim.spawn_unit(1, "observer", origin)
	check(not AirContact.can_collide(sim, a, drone), "interceptors can fly through larger aircraft")
	check(not AirContact.can_collide(sim, a, cloaked), "unseen enemies do not affect flight")
	cloaked.revealed_until_tick = sim.tick + 1
	check(AirContact.can_collide(sim, a, cloaked), "revealed enemies occupy airspace")
	sim.teleports[b.id] = true
	moves = {b.id:origin + Vector2.RIGHT * 0.5}
	AirContact.resolve(sim, [a, b], moves, dt)
	check(moves[b.id] == origin + Vector2.RIGHT * 0.5, "forced movement preserves its endpoint")

## 固定位置较容易隔离占位逻辑；另走正常 step 验证开火不会因位移被直接取消。
func _massive_traffic() -> void:
	for team in range(2):
		var axis := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var sim = bare()
		var origin := field(0,0)
		var walker: Dictionary = sim.spawn_unit(team,"rifle",origin)
		var rifle_diameter: float = 2.0 * sim.body_radius(walker)
		var blocker: Dictionary = sim.spawn_unit(team,"rifle",origin + axis * rifle_diameter)
		sim._build_buckets()
		var moves: Dictionary = {walker.id:origin + axis * 0.12}
		GroundContact.new().resolve(sim,moves)
		check(not moves.has(blocker.id) and absf(moves[walker.id].y - origin.y) > 0.05, "ordinary traffic routes around a stopped unit without pushing it")

		sim = bare()
		var heavy: Dictionary = sim.spawn_unit(team,"ultralisk",origin)
		var heavy_rifle_touch: float = sim.body_radius(heavy) + rifle_diameter * 0.5
		var shooter: Dictionary = sim.spawn_unit(team,"rifle",origin + axis * heavy_rifle_touch)
		var adjacent: Dictionary = sim.spawn_unit(team,"rifle",shooter.pos + Vector2.DOWN * rifle_diameter)
		sim._build_buckets()
		moves = {heavy.id:origin + axis * 0.12}
		GroundContact.new().resolve(sim,moves)
		var moved_shooter: Vector2 = moves.get(shooter.id,shooter.pos)
		var moved_adjacent: Vector2 = moves.get(adjacent.id,adjacent.pos)
		check(moves[heavy.id].is_equal_approx(origin + axis * 0.12), "massive moves forward through the lighter formation")
		check(moved_shooter.distance_to(moves[heavy.id]) >= heavy_rifle_touch - 0.0001 and moved_shooter.y > shooter.pos.y, "shove opens the moving unit's complete body circle")
		check(moved_adjacent.y > adjacent.pos.y and moved_adjacent.distance_to(moved_shooter) >= rifle_diameter - 0.0001, "shove propagates along the light-unit chain")

		sim = bare()
		heavy = sim.spawn_unit(team,"ultralisk",origin)
		var other_heavy: Dictionary = sim.spawn_unit(team,"ultralisk",origin + axis * 2.5)
		sim._build_buckets()
		moves = {heavy.id:origin + axis * 0.12}
		GroundContact.new().resolve(sim,moves)
		check(not moves.has(other_heavy.id) and Vector2(moves[heavy.id]).distance_to(other_heavy.pos) >= 2.4999, "massive cannot displace another massive")

		for giant_moves in [true,false]:
			sim = bare()
			var walker_kind := "colossus" if giant_moves else "rifle"
			var other_kind := "rifle" if giant_moves else "colossus"
			walker = sim.spawn_unit(team,walker_kind,origin)
			var gap: float = sim.body_radius(walker) + float(sim.catalog[other_kind].collision_radius)
			blocker = sim.spawn_unit(team,other_kind,origin + axis * gap)
			sim._build_buckets()
			moves = {walker.id:origin + axis * 0.12}
			GroundContact.new().resolve(sim,moves)
			check(not moves.has(blocker.id) and moves[walker.id].is_equal_approx(origin + axis * 0.12), "Colossus and lighter ground units share space in either direction")

		sim = bare()
		tune(sim,"rifle",{"skills":{}, "separate_when_stopped":false})
		tune(sim,"dummy",{"speed":0,"damage":0})
		heavy = sim.spawn_unit(team,"ultralisk",origin)
		shooter = sim.spawn_unit(team,"rifle",origin + axis * heavy_rifle_touch)
		var enemy: Dictionary = sim.spawn_unit(1-team,"dummy",origin + axis * 5)
		var start: Vector2 = shooter.pos
		var initial_hp := float(enemy.hp)
		sim.step()
		check(not shooter.pos.is_equal_approx(start) and shooter.attack_serial > 0, "a rifle can begin firing on the tick it is shoved")
		var fired_serial := int(shooter.attack_serial)
		check(wait_until(sim,func(): return enemy.hp < initial_hp,12)>0 and shooter.attack_serial == fired_serial, "the same firing sequence lands after being shoved")


		sim = bare()
		tune(sim,"rifle",{"speed":0,"skills":{},"separate_when_stopped":false})
		tune(sim,"colossus",{"speed":0})
		tune(sim,"dummy",{"speed":0,"damage":0})
		var giant: Dictionary = sim.spawn_unit(team,"colossus",origin)
		shooter = sim.spawn_unit(team,"rifle",origin)
		sim.spawn_unit(1-team,"dummy",origin + axis * 3)
		ticks(sim, 6)
		check(giant.pos == shooter.pos and giant.attack_serial > 0 and shooter.attack_serial > 0, "both overlapping actors can attack without being separated")

	var formation_members := [
		{"cell":0,"member":0,"kind":"colossus","position":Vector2(0,0),"radius":1.25,"layer":"ground","massive":true},
		{"cell":1,"member":0,"kind":"rifle","position":Vector2(4,0),"radius":0.30,"layer":"ground","massive":false},
		{"cell":2,"member":0,"kind":"ultralisk","position":Vector2(-4,0),"radius":1.25,"layer":"ground","massive":true}]
	var region := Rect2(-8,-8,16,16)
	check(FormationLayout.placement_error(formation_members,[{"cell":1,"member":0,"position":[0,0]}],region)=="", "deployment accepts a small unit directly under Colossus")
	check(FormationLayout.placement_error(formation_members,[{"cell":2,"member":0,"position":[0,0]}],region)!="", "deployment rejects two overlapping massive units")


## 两只巨型并排堵住中路；后排沿一侧持续移出，直到能重新接近原目标。
func _ground_detour() -> void:
	_ground_detour_combat_gate()
	for team in range(2):
		var sim = bare()
		var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var start := field(0,0)
		var walker: Dictionary = sim.spawn_unit(team,"rifle",start)
		var front: Vector2 = start + forward * 1.6
		var upper: Dictionary = sim.spawn_unit(team,"ultralisk",front + Vector2.UP * 1.25)
		var lower: Dictionary = sim.spawn_unit(team,"ultralisk",front + Vector2.DOWN * 1.25)
		var goal := start + forward * 6.0
		var goals := {walker.id:goal}
		var routes: Dictionary = {}
		var seen := false
		var released := false
		var side_sign := 0.0
		var blend := 0.0
		for i in range(150):
			sim._build_buckets()
			var before: Vector2 = walker.pos
			var desired := before.move_toward(goal,0.1125)
			var moves := {walker.id:desired}
			GroundContact.new().resolve(sim,moves,{}, {}, goals,routes)
			walker.pos = moves[walker.id]
			if routes.has(walker.id):
				seen = true
				var side: Vector2 = routes[walker.id].side
				if side_sign == 0.0: side_sign = signf(side.y)
				blend += (Vector2(walker.pos).y - before.y) * side_sign
			elif seen:
				released = true
			check(not moves.has(upper.id) and not moves.has(lower.id), "detour does not displace blockers")
			check(before.distance_to(walker.pos)<=0.113, "flanking stays within the original movement budget")
			var touch: float = sim.body_radius(walker) + sim.body_radius(upper)
			check(Vector2(walker.pos).distance_to(upper.pos)>=touch-0.0002 and Vector2(walker.pos).distance_to(lower.pos)>=touch-0.0002,
				"all detour segments respect body collisions")
			if Vector2(walker.pos).distance_to(goal)<0.01: break
		check(seen and blend > 2.0 and released and Vector2(walker.pos).distance_to(goal)<0.01,
			"rear unit holds a side long enough to pass the blocking row and returns to the target")
		routes[walker.id] = {"side":Vector2.UP}
		GroundContact.new().resolve(sim,{}, {}, {}, {}, routes)
		check(routes.is_empty(),"ceasing to walk clears the remembered route")


## 同一个堵路位置：行军不记路线，接敌够不着时才侧绕，进入射程后回到正常攻击。
func _ground_detour_combat_gate() -> void:
	for team in range(2):
		var sim = bare()
		var start := field(0,0)
		var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
		tune(sim,"rifle",{"skills":{},"separate_when_stopped":false})
		tune(sim,"ultralisk",{"speed":0,"damage":0,"skills":{}})
		tune(sim,"dummy",{"speed":0,"damage":0})
		var rear: Dictionary = sim.spawn_unit(team,"rifle",start)
		var front: Dictionary = sim.spawn_unit(team,"ultralisk",start)
		var touch: float = sim.body_radius(rear) + sim.body_radius(front)
		var blocker_position := start + forward * (touch + 0.005)
		front.pos = blocker_position
		sim.step()
		check(sim.ground_detours.is_empty() and front.pos == blocker_position,
			"marching around a blocker without an enemy does not create sustained detours")

		rear.pos = start
		var enemy: Dictionary = sim.spawn_unit(1-team,"dummy",start + forward * 6.0)
		sim.step()
		check(sim.ground_detours.has(rear.id) and front.pos == blocker_position,
			"blocked rear unit with an attackable enemy outside its reach starts a flank")
		enemy.pos = Vector2(rear.pos) + forward * 3.0
		sim.step()
		check(not sim.ground_detours.has(rear.id) and rear.attack_serial > 0,
			"entering firing range discards the detour and starts a normal attack")


## 核对可购名册、出兵后的武器、可选目标及一次性保护。
func _expanded_roster() -> void:
	var missiles = preload("res://scripts/skills/services/projectile_service.gd")
	var accelerating := {"speed":2.0,"acceleration":4.0,"max_speed":6.0}
	# 0.5 秒时尚在加速；1 秒后走完 4 格，转入 6 格/秒的巡航段。
	check(is_equal_approx(missiles.flight_seconds(accelerating,1.5),0.5) and is_equal_approx(missiles.flight_distance(accelerating,0.5),1.5), "short flight uses the accelerating part of the mover")
	check(is_equal_approx(missiles.flight_seconds(accelerating,13.0),2.5) and is_equal_approx(missiles.flight_distance(accelerating,2.5),13.0), "long flight switches to cruising speed and arrives on the rendered path")
	check(is_equal_approx(missiles.flight_seconds({"speed":6.0},12.0),2.0), "legacy distance projectiles retain constant travel speed")
	var waves = bare(42, {"races":["terran","zerg"], "start_minerals":1000})
	var roster: Dictionary = {
		"terran":["cyclone","banshee","herc"],
		"protoss":["dark_templar","tempest","mothership","oracle"],
		"zerg":["scourge","corruptor","queen","viper"],
	}
	for race in roster:
		var shop: Array = Catalog.race_units(waves.catalog, race)
		for kind in roster[race]:
			check(shop.has(kind), "%s is available in its race shop" % kind)
	check(waves.buy(0,"cyclone",0)=="" and waves.minerals[0]==580, "a cyclone costs 420 minerals")
	check(waves.buy(0,"banshee",1)=="" and waves.minerals[0]==130, "a banshee costs 450 minerals")
	waves._spawn_wave()
	check(waves.units.size()==2, "one cyclone and one banshee purchase field two individual vehicles")
	var cyclone: Dictionary = waves.units.filter(func(unit): return unit.kind == "cyclone")[0]
	var ground: Dictionary = waves.spawn_unit(1,"roach",field(4,0))
	var air: Dictionary = waves.spawn_unit(1,"banshee",field(4,1))
	for target in [ground, air, ground]:
		waves.skill_system.on_target({"sim":waves,"unit":cyclone,"target":target,"armed":true})
		var expected := "typhoon_air" if target == air else "rapid_pod"
		check(waves._weapon_stats(cyclone).id == expected, "fielded cyclone automatically equips " + expected)

	var sim = bare()
	var banshee: Dictionary = sim.spawn_unit(1,"banshee",field(0,0))
	var cloak = sim.skill_system.get_component(banshee,"reactive_cloak")
	var update := {"sim":sim, "unit":banshee, "dt":0.05}
	sim.skill_system.survived(update)
	check(sim.is_visible_to(0,banshee), "undamaged banshee is visible")
	banshee.hp -= 1
	banshee.energy = float(cloak.config.minimum_energy) - 1
	sim.skill_system.survived(update)
	check(sim.is_visible_to(0,banshee), "injured banshee needs enough energy to cloak")
	banshee.energy = float(cloak.config.minimum_energy)
	sim.skill_system.survived(update)
	check(not sim.is_visible_to(0,banshee), "injury and energy threshold trigger reactive cloak")
	sim.reveal_unit(banshee,1)
	check(sim.is_visible_to(0,banshee), "revelation reveals a cloaked target")
	banshee.energy = 0
	sim.skill_system.survived(update)
	check(not sim.is_cloaked(banshee), "exhausted cloak ends")

	var herc: Dictionary = sim.spawn_unit(0,"herc",field(0,0))
	var hook = sim.skill_system.get_component(herc,"grapple")
	var rifle: Dictionary = sim.spawn_unit(1,"rifle",field(4,0))
	var marauder: Dictionary = sim.spawn_unit(1,"marauder",field(6,0))
	sim._build_buckets()
	var hook_action := {"sim":sim,"unit":herc,"target":rifle,"moves":{},"weapon":sim._weapon_stats(herc),"can_act":true,"handled":false}
	hook.before_action(hook_action)
	check(hook_action.handled and hook_action.moves.has(herc.id), "grapple finds a qualifying enemy despite a closer low-food soldier")
	if hook_action.moves.has(herc.id):
		var landing: Vector2 = hook_action.moves[herc.id]
		check(is_equal_approx(landing.distance_to(marauder.pos),sim.body_radius(herc)+sim.body_radius(marauder)), "grapple lands on the qualifying target's contact edge")
	var guard = sim.skill_system.get_component(herc,"fatal_guard")
	check(guard.prevent_fatal(sim,5,4)==4, "critical response ignores a survivable post-armor hit")
	check(guard.prevent_fatal(sim,5,5)==0 and guard.prevent_fatal(sim,1,99)==0, "fatal hit opens a single immunity window")
	herc.hp = 1.0
	sim.skill_system.survived({"sim":sim,"unit":herc,"dt":0.05})
	check(herc.hp>1, "critical response restores health during immunity")
	sim.tick = int(guard.state.protected_until)
	check(guard.prevent_fatal(sim,5,5)==5, "fatal protection is spent when the window expires")

	var swarm = bare()
	var scourge: Dictionary = swarm.spawn_unit(0,"scourge",field(0,0))
	var flyer: Dictionary = swarm.spawn_unit(1,"banshee",field(2,0))
	var marine: Dictionary = swarm.spawn_unit(1,"rifle",field(1,0))
	var arms: Dictionary = swarm._search_stats(scourge)
	check(swarm._can_hit_unit(scourge,flyer,arms) and not swarm._can_hit_unit(scourge,marine,arms), "scourge targets an aircraft and ignores a closer ground unit")

## 自动索敌、母舰撤退和飞蛇资源分配。
func _automatic_roster() -> void:
	var fleet = bare()
	var tempest: Dictionary = fleet.spawn_unit(0,"tempest",field(0,0))
	var mech: Dictionary = fleet.spawn_unit(1,"viking_assault",field(3,0))
	var banshee: Dictionary = fleet.spawn_unit(1,"banshee",field(5,0))
	var marine: Dictionary = fleet.spawn_unit(1,"rifle",field(7,0))
	fleet._build_buckets()
	tempest.locked_target_id = banshee.id
	check(fleet._target(tempest).get("id") == marine.id,"a marine takes priority over a locked banshee and a closer assault viking")
	marine.hp = 0
	check(fleet._target(tempest).get("id") == banshee.id,"an aircraft wins against harmless ground when neither can retaliate")
	for target in [mech,banshee]:
		fleet.skill_system.on_target({"sim":fleet,"unit":tempest,"target":target,"armed":true})
		check(fleet._weapon_stats(tempest).range == (14 if target == banshee else 12),"tempest range follows the target layer")

	var escort = bare()
	var ship: Dictionary = escort.spawn_unit(0,"mothership",field(0,0))
	var friend: Dictionary = escort.spawn_unit(0,"vanguard",field(-1,0))
	escort.spawn_unit(1,"dummy",field(8,0))
	var before: float = ship.pos.x
	escort.step()
	check(ship.pos.x < before and not escort.is_visible_to(1,friend),"escorted mothership cloaks allies and opens distance instead of closing to seven")
	var fallback = bare()
	var lone: Dictionary = fallback.spawn_unit(1,"mothership",field(0,0))
	fallback.spawn_unit(1,"protoss_photon_cannon",field(3,0))
	var home: Vector2 = fallback.base_pos(1)
	var initial_distance: float = lone.pos.distance_to(home)
	fallback.step()
	check(lone.pos.distance_to(home) < initial_distance,"a structure cannot keep an otherwise isolated mothership at the front")

	_viper_spells()
	_viper_consume()

func _viper_spells() -> void:
	var sim = bare()
	var viper: Dictionary = sim.spawn_unit(0,"viper",field(0,0))
	var donor: Dictionary = sim.spawn_unit(0,"ultralisk",field(-3,0))
	var pull: Dictionary = sim.spawn_unit(1,"cyclone",field(11,0))
	var aircraft: Dictionary = sim.spawn_unit(1,"banshee",field(5,0))
	for i in range(5):
		sim.spawn_unit(1,"marauder",field(6,i*0.25))
	viper.energy = 50
	sim.step()
	check(pull.get("abduct_until",0) > sim.tick and aircraft.get("bomb_until",0) == 0,"hungry viper refills for the first eligible spell and pulls before bombing")
	# 回能按实际上限计算，再扣除绑架消耗。同一步的被动恢复允许少量浮动。
	check(absf(donor.hp - (sim.catalog.ultralisk.hp - 100.0)) < 0.2 and absf(viper.energy - 150.0) < 0.2,"viper consumes only the health needed to refill to 250")
	sim.step()
	check(aircraft.get("bomb_until",0) > sim.tick and not sim.support_fields.any(func(effect): return effect.type=="cloud"),"parasitic bomb precedes blinding cloud while abduct cools down")
	sim.step()
	check(sim.support_fields.any(func(effect): return effect.type=="cloud"),"an eligible ground cluster receives the next ready spell")

	var idle = bare()
	var hungry: Dictionary = idle.spawn_unit(0,"viper",field(0,0))
	var spare: Dictionary = idle.spawn_unit(0,"ultralisk",field(-2,0))
	hungry.energy = 0
	idle.step()
	check(spare.hp == idle.catalog.ultralisk.hp,"missing energy alone never consumes a friendly unit")
	idle.spawn_unit(1,"cyclone",field(11,0))
	idle.skill_system.get_component(hungry,"abduct").state.ready_tick = idle.tick + 100
	idle.step()
	check(spare.hp == idle.catalog.ultralisk.hp,"an otherwise eligible target cannot trigger consumption for a cooling-down spell")

func _viper_consume() -> void:
	var sim = bare()
	var viper: Dictionary = sim.spawn_unit(0,"viper",field(0,0))
	var hurt: Dictionary = sim.spawn_unit(0,"zergling",field(2,1))
	var cheap: Dictionary = sim.spawn_unit(0,"zergling",field(2,0))
	var roach: Dictionary = sim.spawn_unit(0,"roach",field(5,0))
	var ultra: Dictionary = sim.spawn_unit(0,"ultralisk",field(-1,0))
	sim.spawn_unit(0,"rifle",field(0,1))
	sim._build_buckets()
	viper.energy = 50
	hurt.hp = 25
	var frame := {"sim":sim,"self_costs":{},"sacrifices":{}}
	var consume = sim.skill_system.get_component(viper,"consume")
	consume.refill(frame)
	check(frame.self_costs == {roach.id:100.0} and viper.energy == 250,"cheapest survivor at exactly five tiles beats an expensive survivor and a cheap lethal donor")
	viper.energy = 120
	roach.pos = field(5.01,0)
	ultra.pos = field(-6,0)
	sim._build_buckets()
	frame.self_costs.clear()
	consume.refill(frame)
	check(frame.self_costs == {cheap.id:50.0} and frame.sacrifices.has(cheap.id) and viper.energy == 220,"out of survivors, a full-health zergling wins the price tie and gives only its remaining life")
	var hydra: Dictionary = sim.spawn_unit(0,"hydralisk",field(-2,0))
	roach.pos = field(4,0)
	sim._build_buckets()
	viper.energy = 150
	consume.refill(frame)
	check(frame.self_costs.get(hydra.id) == 50.0,"cost per individual ranks a 540/3 hydralisk ahead of a 380/2 roach")

	var sacrifice = bare()
	var low: Dictionary = sacrifice.spawn_unit(0,"viper",field(0,0))
	var ling: Dictionary = sacrifice.spawn_unit(0,"zergling",field(-2,0))
	sacrifice.spawn_unit(1,"banshee",field(8,0))
	low.energy = 0
	sacrifice.step()
	check(not sacrifice.units.has(ling) and sacrifice.losses == [1,0] and sacrifice.kills == [0,0],"a consumed zergling counts as a friendly loss without granting an enemy kill")

## 通过队友的常规索敌验证侦测圈；揭隐标记则独立于施法者当前位置。
func _detector_roster() -> void:
	var catalog: Dictionary = Catalog.units()
	check(catalog.raven.cost == 600 and catalog.raven.spawn_count == 1 and catalog.raven.damage == 0,"one Raven purchase fields one unarmed aircraft for 600 minerals")
	check(catalog.raven.energy == 0 and catalog.raven.initial_energy == 0 and catalog.raven.energy_regen == 0,"ravens have no energy pool or regeneration")
	for missile in ["anti_armor_missile", "interference_matrix"]:
		check(catalog.raven.skills[missile].energy_cost == 0,missile+" requires no energy")
	for entry in [["protoss","observer"],["protoss","oracle"],["zerg","overseer"],["terran","raven"]]:
		check(Catalog.race_units(catalog,entry[0]).has(entry[1]),"%s is recruitable" % entry[1])
	for kind in ["observer","overseer","raven"]:
		var sim = bare()
		var rifle: Dictionary = sim.spawn_unit(0,"rifle",field(0,0))
		var ghost: Dictionary = sim.spawn_unit(1,"ghost",field(4,0))
		var detector: Dictionary = sim.spawn_unit(0,kind,field(-44,0))
		sim._build_buckets()
		check(sim._target(rifle).is_empty(),"%s has no global detection" % kind)
		var reach: float = sim.detectors[0][detector.id].radius
		detector.pos = ghost.pos + Vector2.UP * reach
		sim._build_buckets()
		check(sim._target(rifle).get("id") == ghost.id,"%s shares vision with an allied shooter" % kind)
		rifle.locked_target_id = ghost.id
		detector.pos = ghost.pos + Vector2.UP * (reach + sim.body_radius(ghost) + 1.0)
		sim._build_buckets()
		check(sim._target(rifle).is_empty() and rifle.locked_target_id == 0,"%s leaving the area breaks the allied lock" % kind)
	for kind in ["observer","overseer"]:
		var watch = bare()
		var scout: Dictionary = watch.spawn_unit(0,kind,field(0,0))
		watch.spawn_unit(0,"rifle",field(1,0))
		var enemy: Dictionary = watch.spawn_unit(1,"roach",field(9,0))
		check(watch.detectors[0][scout.id].radius == 20,kind+" has 20 mobile detection")
		check(wait_until(watch,func(): return watch.detectors[0][scout.id].radius == 30,40) > 0,kind+" can enter 30-range surveillance with the army")
		enemy.pos = field(45,0)
		check(wait_until(watch,func(): return watch.detectors[0][scout.id].radius == 20,40) > 0,kind+" reverts to mobile detection after contacts leave")

	var vision = bare()
	var oracle: Dictionary = vision.spawn_unit(0,"oracle",field(0,0))
	var hidden: Dictionary = vision.spawn_unit(1,"dark_templar",field(6,0))
	var shooter: Dictionary = vision.spawn_unit(0,"rifle",field(3,0))
	vision._build_buckets()
	check(vision.catalog.oracle.energy==250 and oracle.energy==150, "each new oracle starts with 150 of its 250 energy")
	check(vision._target(shooter).is_empty(), "an oracle needs to cast revelation to share contact")
	vision.step()
	var after_cast := 150.0 - float(vision.catalog.oracle.skills.revelation.energy_cost)
	check(vision._target(shooter).get("id") == hidden.id and absf(oracle.energy-after_cast)<0.1,"revelation spends energy on its first cast and makes the target attackable")
	oracle.pos = field(-42,0)
	vision.tick = int(hidden.get("revealed_until_tick",vision.tick)) - 1
	check(vision.is_visible_to(0,hidden),"revelation persists after the oracle leaves")
	vision.tick += 1
	check(not vision.is_visible_to(0,hidden),"revelation expires at its recorded end")
	oracle.pos = field(0,0)
	oracle.energy = 250
	vision.step()
	check(not vision.is_visible_to(0,hidden) and oracle.energy==250, "a veteran cannot cast revelation again after both reveal and cooldown expire")
	vision.spawn_unit(0,"oracle",field(0,-1))
	vision.step()
	check(vision.is_visible_to(0,hidden),"another oracle has its own revelation charge")

## 能量门槛、光束脉冲与退出战斗由同一架先知陆续触发。
func _oracle_beam() -> void:
	_oracle_beam_approach()
	var sim = bare()
	tune(sim, "oracle", {"energy_regen":0})
	tune(sim, "dummy", {"armor_type":"light", "hp":2000, "speed":0})
	tune(sim, "rifle", {"hp":2000, "speed":0, "skills":{}})
	var oracle: Dictionary = sim.spawn_unit(0, "oracle", field(0,0))
	var preferred: Dictionary = sim.spawn_unit(1, "rifle", field(3,0))
	var harmless: Dictionary = sim.spawn_unit(1, "dummy", field(1,0))
	var aircraft: Dictionary = sim.spawn_unit(1, "medivac", field(2,0))
	sim.step()
	oracle.energy = 150.0
	sim.step()
	check(oracle.energy == 150 and not oracle.get("void_ray_active",false), "an isolated oracle stays in reserve even with excess energy and ground contacts")
	var ally: Dictionary = sim.spawn_unit(0, "marauder", field(-1,1))
	sim.mark_engaged(ally)
	oracle.energy = 100.0
	sim.step()
	check(oracle.energy == 100 and not oracle.get("void_ray_active",false), "exactly 100 energy cannot start the ray")
	oracle.energy = 101.0
	var rate := int(sim.rules.tick_rate)
	var pulse_ticks: Array[int] = []
	for i in range(rate+1):
		for event in sim.step():
			if event.type == "attack_hit" and event.get("source_id") == oracle.id and event.get("mode") == "pulsar_beam":
				pulse_ticks.append(sim.tick)
				check(event.id == preferred.id and is_equal_approx(float(event.amount),21.0), "ray picks the anti-air light target ahead of the closer light ground attacker and deals 13+11 minus 3 armor")
	check(pulse_ticks.size()==2 and pulse_ticks[1]-pulse_ticks[0]==rate/2, "ray delivers one armor-adjusted pulse every half second")
	var is_oracle_beam := func(beam): return beam.source_id == oracle.id and beam.target_id == preferred.id
	check(sim.get_snapshot(0).active_beams.any(is_oracle_beam) and not sim.get_snapshot(1).active_beams.any(is_oracle_beam), "the oracle's beam is visible to its side without exposing a cloaked shooter to its target")
	check(oracle.get("void_ray_active",false) and absf((101.0 - oracle.energy) - 27.5) <= 2.5/rate + 0.001, "ray pays for one activation and drains 2.5 energy per second")
	oracle.energy = 0.01
	sim.step()
	check(not oracle.get("void_ray_active",false) and oracle.energy < 0.011, "exhaustion turns off the ray")
	var reserve_pos: Vector2 = oracle.pos
	sim.step()
	check(oracle.pos.x < reserve_pos.x, "an exhausted oracle moves back behind its ally")
	oracle.energy = 200
	sim.mark_engaged(ally)
	sim.step()
	check(oracle.get("void_ray_active",false), "a recovered oracle can reactivate for allies in combat")
	var next_wave: Dictionary = sim.spawn_unit(1, "dummy", field(2,1))
	next_wave.wave_id = int(preferred.wave_id) + 1
	preferred.hp = 0
	harmless.hp = 0
	var before: float = oracle.energy
	ticks(sim, rate)
	check(oracle.get("void_ray_active",false) and is_equal_approx(before-oracle.energy,2.5), "a surviving aircraft keeps its wave active and the ray drawing power")
	check(not sim.active_beams.any(func(beam): return beam.source_id==oracle.id), "the ray never fires at the surviving aircraft or a unit from another wave")
	aircraft.hp = 0
	sim.step()
	check(not oracle.get("void_ray_active",false), "eliminating the engaged enemy wave closes the ray even with another wave nearby")

func _oracle_beam_approach() -> void:
	var sim = bare()
	tune(sim, "dummy", {"speed":0})
	var oracle: Dictionary = sim.spawn_unit(0, "oracle", field(0,0))
	var ally: Dictionary = sim.spawn_unit(0, "dummy", field(2,0))
	var contact: Dictionary = sim.spawn_unit(1, "dummy", field(8,0))
	var start_distance: float = oracle.pos.distance_to(contact.pos)
	var start_energy: float = oracle.energy
	var start_hp: float = contact.hp
	sim.mark_engaged(ally)
	ticks(sim, 4)
	var distance: float = oracle.pos.distance_to(contact.pos)
	check(distance < start_distance and distance > 4, "an oracle flies toward its ally's distant opponent before the ray is available")
	check(not oracle.void_ray_active and oracle.energy > start_energy and contact.hp == start_hp, "approach preserves regeneration and deals no damage outside ray range")
	contact.hp = 0
	start_energy = oracle.energy
	sim.step()
	check(not oracle.void_ray_active and oracle.energy > start_energy and oracle.pos.distance_to(contact.pos) > distance, "losing the contact before reaching it returns the oracle to escort without an activation charge")

	contact = sim.spawn_unit(1, "dummy", field(9,0))
	sim.mark_engaged(ally)
	sim.step()
	var alternate: Dictionary = sim.spawn_unit(1, "dummy", oracle.pos + Vector2.UP * 4.0)
	ally.locked_target_id = contact.id
	start_energy = oracle.energy
	var activations := 0
	var first_events: Array = sim.step()
	var rate := int(sim.rules.tick_rate)
	check(oracle.void_ray_active and absf(start_energy - oracle.energy - 25.0) <= 2.5 / rate + 0.001, "another enemy of the engaged wave at exactly four tiles immediately enables the ray for 25 energy")
	for frame in range(rate + 1):
		var events: Array = first_events if frame == 0 else sim.step()
		for event in events:
			if event.type == "skill_used" and event.get("skill") == "void_ray" and event.id == oracle.id:
				activations += 1
	check(activations == 1 and alternate.hp < start_hp and contact.hp == start_hp, "continuing fire on the in-range target only charges one activation")

func _raven_support() -> void:
	for team in [0,1]:
		var other = bare()
		var raven: Dictionary = other.spawn_unit(team,"raven",field(0,0))
		other.spawn_unit(team,other.tower_kind(team),field(3,6))
		check(other.skill_system.get_component(raven,"deploy_point_defense") == null,"ravens have no drone launcher")
		var home: Vector2 = other.base_pos(team)
		var start_distance: float = raven.pos.distance_to(home)
		other.step()
		check(raven.pos.distance_to(home) < start_distance,"a lone raven retreats even if its tower survives")
		var reinforcement: Dictionary = other.spawn_unit(team,"rifle",field(15 if team == 0 else -15,0))
		var rally: Vector2 = reinforcement.pos
		var rally_distance: float = raven.pos.distance_to(rally)
		other.step()
		check(raven.pos.distance_to(rally) < rally_distance,"a raven resumes escorting reinforcements on either team")
		check(other.point_defenses[team].is_empty(),"a raven never deploys a drone while retreating or escorting")
	_raven_charges()
	_point_defense_deployment()
	_point_defense_interception()

func _raven_charges() -> void:
	var sim = bare()
	tune(sim,"raven",{"speed":0})
	tune(sim,"thor",{"speed":0,"damage":0})
	tune(sim,"roach",{"speed":0,"damage":0})
	var raven: Dictionary = sim.spawn_unit(0,"raven",field(0,0))
	check(is_zero_approx(raven.energy),"a raven starts with no energy")
	var target: Dictionary = sim.spawn_unit(1,"thor",field(7,0))
	for i in range(6):
		sim.spawn_unit(1,"roach",field(6,i*0.25))
	var uses := {"anti_armor_missile":0,"interference_matrix":0}
	for i in range(ceili(5.0 * sim.rules.tick_rate)):
		for event in sim.step():
			if event.type == "skill_used" and event.get("id") == raven.id and uses.has(event.get("skill")):
				uses[event.skill] += 1
	check(uses == {"anti_armor_missile":1,"interference_matrix":1} and is_zero_approx(raven.energy),"a raven fires each missile exactly once without energy")
	check(int(target.get("interference_until_tick",0)) > sim.tick,"the matrix actually disables its target")
	var struck: Array = sim.units.filter(func(u): return u.kind == "roach" and int(u.get("armor_reduction_until_tick",0)) > sim.tick)
	check(not struck.is_empty(),"the bomb reaches the ground cluster")
	if not struck.is_empty():
		var raw := 10.0
		check(Shield.absorb(sim,struck[0],raw) == raw - float(sim.catalog.roach.armor) + 3.0,"anti-armor raises actual unshielded hit damage by three")
	var fresh: Dictionary = sim.spawn_unit(0,"raven",field(-1,0))
	for key in uses:
		check(sim.skill_system.get_component(raven,key).state.get("spent",false) and not sim.skill_system.get_component(fresh,key).state.get("spent",false),key+" charges belong to individual airframes")

## 只在测试模板上挂载通用标靶组件，独立检查选点、能量和冷却。
func _point_defense_deployment() -> void:
	var sim = bare()
	var launcher := {"kind":"point_defense_drone","energy_cost":75,"cooldown":3,"range":7,"lifetime":21}
	tune(sim,"medivac",{"speed":0,"energy_regen":0,"skills":{"deploy_point_defense":launcher}})
	tune(sim,"rifle",{"speed":0})
	var first: Dictionary = sim.spawn_unit(0,"medivac",field(0,0))
	var second: Dictionary = sim.spawn_unit(0,"medivac",field(0,1))
	var left: Dictionary = sim.spawn_unit(0,"rifle",field(-10,0))
	var right: Dictionary = sim.spawn_unit(0,"rifle",field(10,0))
	sim.spawn_unit(0,"rifle",field(-10,1))
	sim.spawn_unit(0,"rifle",field(10,1))
	first.energy = 74
	second.energy = 74
	sim.step()
	check(sim.point_defenses[0].is_empty(),"a launcher needs the full 75 energy to deploy a drone")
	first.energy = 75
	second.energy = 75
	sim.step()
	var drones: Array = sim.point_defenses[0].values()
	check(drones.size() == 2 and first.energy == 0 and second.energy == 0,"two launchers can deploy without enemies at exactly 75 energy each")
	for flank: Dictionary in [left,right]:
		check(drones.any(func(d): return d.owner.pos.distance_to(flank.pos) <= d.config.radius),"same-tick deployments cover both separated flanks")
	first.energy = 75
	second.energy = 75
	var exposed: Dictionary = sim.spawn_unit(0,"rifle",field(0,13))
	ticks(sim,ceili(3.0 * sim.rules.tick_rate) - 1)
	check(sim.point_defenses[0].size() == 2 and first.energy == 75 and second.energy == 75,"an uncovered ally cannot bypass the three-second cooldown")
	sim.step()
	drones = sim.point_defenses[0].values()
	check(drones.size() == 4 and first.energy + second.energy == 0,"each energized launcher deploys again when the three seconds elapse")
	check(drones.any(func(d): return d.owner.pos.distance_to(exposed.pos) <= d.config.radius),"drone placement prioritizes a newly exposed group")

## 使用实际弹体队列。始发点与终点均在保护圈外，穿过圆边时仍未到预计命中时刻。
func _point_defense_interception() -> void:
	var missiles = preload("res://scripts/skills/services/projectile_service.gd")
	var sim = bare()
	var drone: Dictionary = sim.spawn_unit(0,"point_defense_drone",field(0,0))
	var dt: float = 1.0 / sim.rules.tick_rate
	# team、单段伤害、飞行时间、弹道横向偏移、是否应被拦截。
	for example in [[1,29,2*dt,7.9,true],[1,30,2*dt,0,false],[1,31,2*dt,0,false],
			[1,9,0.0,0,false],[0,12,2*dt,0,false],[1,12,2*dt,8.1,false]]:
		var team: int = example[0]
		var damage: float = example[1]
		var flight: float = example[2]
		var intercepted: bool = example[4]
		var energy_before: float = drone.energy
		var foe := 1-team
		var weapon: Dictionary = sim.definitions.rifle.primary_weapon_data.duplicate(true)
		weapon.damage = damage
		weapon.delivery = {"type":"projectile","flight":"fixed","seconds":flight}
		var sequence := {"kind":"rifle","source_id":0,"team":team,"target_id":-1-foe,
				"weapon":weapon,"impact_skills":{},"damage_multiplier":1.0}
		var x := 14.0 if team == 1 else -14.0
		sim.tick += 1
		missiles.launch(sim,sequence,field(x,example[3]),field(-x,example[3]),0,0.0)
		var frame := {"dt":dt,"moves":{},"base_hits":[0.0,0.0]}
		missiles.advance(sim,frame)
		if flight > 0:
			check(sim.projectiles.is_empty() == intercepted and frame.base_hits[foe] == 0,"intercept decision occurs in flight: %s" % str(example))
		sim.tick += 1
		missiles.advance(sim,frame)
		var expected_damage := 0.0 if intercepted else damage
		var expected_cost := 10.0 if intercepted else 0.0
		check(frame.base_hits[foe] == expected_damage and drone.energy == energy_before - expected_cost,
				"only an intercepted enemy missile loses its damage and costs the drone energy: %s" % str(example))

## 刃虫离体才后撤。两侧镜像，空地目标都能重复切入，弹射不改变撤退点。
func _mutalisk_raids() -> void:
	for team in [0, 1]:
		for layer in ["ground", "air"]:
			var sim = bare()
			tune(sim, "dummy", {"layer":layer, "speed":0, "damage":0, "armor":0, "hp":1000})
			var start := field(0, 0)
			var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
			var flyer: Dictionary = sim.spawn_unit(team, "mutalisk", start)
			var targets := []
			for distance in [3, 5, 7]:
				targets.append(sim.spawn_unit(1-team, "dummy", start + forward * distance))
			var launches := 0
			var furthest := 0.0
			var rate := int(sim.rules.tick_rate)
			for frame in range(2 * rate):
				var before: Vector2 = flyer.pos
				for event in sim.step():
					if event.type == "attack" and event.source_id == flyer.id:
						launches += 1
				if launches == 0:
					check(flyer.pos.is_equal_approx(start), "no retreat during windup")
				if launches == 2:
					break
				check(before.distance_to(flyer.pos) <= float(sim.catalog.mutalisk.speed) / rate + 0.0001, "retreat respects flight speed")
				furthest = maxf(furthest, (start - flyer.pos).dot(forward))
			check(is_equal_approx(furthest, 3.0), "one shot retreats three cells toward the home base")
			check(launches == 2 and flyer.pos.distance_to(targets[0].pos) <= 3.0, "re-enter range after leaving discovery")
			check(targets[0].hp == 988 and targets[1].hp == 996 and is_equal_approx(targets[2].hp, 1000.0 - 4.0/3.0), "the first projectile still reaches all three targets")

	var cancelled = bare()
	var flyer_before_launch: Dictionary = cancelled.spawn_unit(0, "mutalisk", field(0, 0))
	var victim: Dictionary = cancelled.spawn_unit(1, "dummy", field(2, 0))
	cancelled.step()
	check(flyer_before_launch.attack_phase == "firing", "shot is being prepared")
	cancelled.units.erase(victim)
	ticks(cancelled, 4)
	check(not flyer_before_launch.attack_emitted and flyer_before_launch.pos.x >= field(0, 0).x, "a lost target before launch does not start a retreat")

	var flank = bare()
	tune(flank, "dummy", {"speed":0, "damage":0})
	var raider: Dictionary = flank.spawn_unit(0, "mutalisk", field(0, 0))
	flank.spawn_unit(1, "dummy", field(-2, 0))
	check(wait_until(flank, func(): return raider.attack_emitted, 10) > 0, "fire on a flanking attacker")
	var origin: Vector2 = raider.pos
	raider.root_until_tick = flank.tick + 2
	flank.step()
	check(raider.pos == origin, "a root prevents retreat")
	flank.step()
	check(raider.pos.x > origin.x, "do not retreat into an enemy behind the flyer")
	flank.skill_system.interrupt(flank, raider)
	check(flank.skill_system.get_component(raider,"hit_and_run").state.is_empty(), "interruption clears the old flight path")

## 按发射事件的精确时间（毫秒）核对节奏，排除飞行耗时与落地巢虫的撕咬。
func _brood_launches_until(sim, lord: Dictionary, seconds: float) -> Array[int]:
	var launches: Array[int] = []
	var end_tick := roundi(seconds * float(sim.rules.tick_rate))
	for _step in range(sim.tick, end_tick):
		for event in sim.step():
			if event.type == "attack" and event.source_id == lord.id:
				launches.append(roundi(float(event.time) * 1000.0))
	return launches

func _brood_reserve() -> void:
	var sim = bare()
	tune(sim, "brood_lord", {"speed":0})
	tune(sim, "dummy", {"hp":10000, "speed":0, "damage":0})
	var lord: Dictionary = sim.spawn_unit(0, "brood_lord", field(0,0))
	var target: Dictionary = sim.spawn_unit(1, "dummy", field(8,0))
	check(lord.ammo_count == 2, "Brood Lord spawns with two reserves")
	check(_brood_launches_until(sim, lord, 0.2) == [150] and lord.ammo_count == 1, "only the first launch spends a reserve")
	check(_brood_launches_until(sim, lord, 0.4) == [300] and lord.ammo_count == 0, "opening pair empties the reserve in 0.3s")
	check(not sim.units.any(func(u): return u.kind == "broodling"), "broodlings do not land before projectile impact")
	check(_brood_launches_until(sim, lord, 0.8).is_empty()
		and sim.units.filter(func(u): return u.kind == "broodling" and u.owner_id == lord.id).size() == 2,
		"each hit still spawns one independent broodling")
	check(_brood_launches_until(sim, lord, 3.6) == [1800, 3300], "each new broodling fires immediately after 1.5s")

	# 4.8 秒孵好第一只，5.3 秒再接敌。用掉它时，下一只已孵化了 0.5 秒。
	target.pos = field(32,0)
	check(_brood_launches_until(sim, lord, 5.3).is_empty() and lord.ammo_count == 1, "one reserve grows out of combat")
	target.pos = field(8,0)
	check(_brood_launches_until(sim, lord, 6.6) == [5300, 6300], "a single reserve fires without restarting the next hatch")
	target.pos = field(32,0)
	check(_brood_launches_until(sim, lord, 11.0).is_empty() and lord.ammo_count == 2, "idle reserves stop at two")
	target.pos = field(8,0)
	check(_brood_launches_until(sim, lord, 13.0) == [11150, 11300, 12800], "a full reserve restores the opening pair without banking extra time")

	var interrupted = bare()
	var source: Dictionary = interrupted.spawn_unit(0, "brood_lord", field(0,0))
	var victim: Dictionary = interrupted.spawn_unit(1, "dummy", field(8,0))
	_brood_launches_until(interrupted, source, 0.2)
	interrupted.units.erase(victim)
	check(_brood_launches_until(interrupted, source, 0.8).is_empty() and source.ammo_count == 1,
		"lost target cancels the unlaunched second shot and preserves exactly one reserve")

## 单格兵营也能按成员进化。原购买组决定人数，单只进化费独立于目标的历史售价。
func _swarm_pack_evolution(base: String, evolved: String, fee: int) -> void:
	var settings := {"races":["zerg","terran"], "columns":1, "rows":1, "start_minerals":5000}
	var sim = bare(42, settings)
	var shop := Catalog.recruitable_units(sim.catalog, "zerg")
	check(shop.has(base) and not shop.has(evolved) and Catalog.race_units(sim.catalog,"zerg").has(evolved),
		"%s is available only through evolution" % evolved)
	check(not sim.buy(0,evolved,0).is_empty() and not sim.recruit(0,evolved,0).is_empty()
		and not sim.submit_formation(0,formation(evolved,1)).is_empty()
		and sim.formations[0].is_empty() and sim.minerals[0]==5000, "%s cannot be bought directly" % evolved)
	var count := int(sim.catalog[base].spawn_count)
	var total := int(sim.catalog[base].cost) + fee
	check(sim.evolution_cost(base)=={"minerals":fee,"gas":0,"cores":0}, "%s per-member fee" % base)
	sim.minerals[0] = total - 1
	check(sim.recruit(0,base,0)=="", "recruit %s pack" % base)
	var before: Array = sim.deployment_members(0)
	check(not sim.evolve_recruit(0,0,count-1).is_empty() and sim.minerals[0]==fee-1
		and sim.deployment_members(0)==before, "%s failed evolution preserves formation and wallet" % base)
	sim.minerals[0] += 1
	check(sim.evolve_recruit(0,0,count-1)=="" and sim.minerals[0]==0 and sim.formations[0].size()==1,
		"%s last member evolves in a full barracks" % base)
	var slot: Dictionary = sim.formations[0][0]
	var members: Array = sim.deployment_members(0)
	check(slot.kind==base and members.size()==count and Catalog.member_kind(slot,count-1)==evolved
		and members.back().kind==evolved and members.slice(0,count-1)==before.slice(0,count-1),
		"%s evolves only the selected individual" % base)
	var point: Vector2 = members.back().position
	var changed := [{"cell":0,"member":count-1,"position":[point.x,point.y]}]
	check(FormationLayout.placement_error(members,changed,sim.deployment_bounds(),true,false)=="",
		"%s fits the formation after evolution" % evolved)
	if count==1:
		check(members[0].position==before[0].position, "unobstructed brood lord keeps its original position")
	check(sim.formation_cost(sim.formations[0])==total and sim.refund_value(0,0)==total,
		"%s pack value includes exactly one evolution" % base)
	var preset := [{"cell":0,"kind":base,"member_kinds":slot.member_kinds.duplicate()}]
	check(sim.sell(0,0)=="" and sim.minerals[0]==total, "%s full refund before deployment" % base)
	sim.minerals[0] -= 1
	check(not sim.submit_formation(0,preset).is_empty() and sim.formations[0].is_empty() and sim.minerals[0]==total-1,
		"%s preset includes the evolution fee before purchase" % base)
	sim.minerals[0] += 1
	check(sim.submit_formation(0,preset)=="" and sim.minerals[0]==0, "load mixed %s preset at exact cost" % base)
	var ai = AI.new(42, "zerg")
	ai.config = {}
	ai.pool = [evolved]
	var pack_price := int(sim.catalog[base].cost) + count * fee
	var public: Dictionary = ai.intel.analyze(preset)
	check(public.counts[evolved]==1 and public.combat_value==total, "public mixed pack reflects the actual %s count and cost" % evolved)
	check(ai.buy_list([],[],pack_price-1).is_empty(), "save for the full %s evolution order" % evolved)
	var orders: Array = ai.buy_list([],[],pack_price)
	check(orders.size()==1 and orders[0].kind==base and Catalog.evolved_count(orders[0])==count
		and sim.formation_cost(orders)==pack_price, "AI budgets for the original pack and every %s" % evolved)
	sim._spawn_wave()
	check(sim.units.size()==count and sim.units.filter(func(u):return u.kind==evolved).size()==1
		and sim.units.filter(func(u):return u.kind==base).size()==count-1 and sim.refund_value(0,0)==0,
		"%s preset deploys the mixed pack and consumes its refund" % base)

## 多次进化按单只累计。重放只修改兵营，保留场上的前一波。
func _swarm_evolution() -> void:
	_swarm_pack_evolution("zergling","baneling",50)
	_swarm_pack_evolution("roach","ravager",180)
	_swarm_pack_evolution("hydralisk","piercer",650)
	_swarm_pack_evolution("corruptor","brood_lord",850)

	var settings := {"races":["zerg","terran"], "start_minerals":800}
	var sim = bare(42,settings)
	var invalid := [{"kind":"zergling","cell":63,"member_kinds":["zergling","zergling","zergling","brood_lord"]}]
	check(not sim.submit_formation(0,invalid).is_empty() and sim.formations[0].is_empty() and sim.minerals[0]==800,
		"a preset cannot evolve a zergling along another species' path")
	check(sim.buy(0,"zergling",63)=="" and sim.buy(0,"zergling",64)=="", "buy two packs")
	sim._spawn_wave()
	var selected := [{"cell":63,"member":1},{"cell":63,"member":3},{"cell":64,"member":2}]
	var actions_before: int = sim.journal.actions.size()
	sim.minerals[0] = 149
	check(not sim.evolve_members(0,selected).is_empty() and sim.minerals[0]==149
		and sim.deployment_members(0).all(func(m):return m.kind=="zergling"), "short budget rejects the whole batch")
	sim.minerals[0] = 200
	check(not sim.evolve_members(0,[selected[0],selected[0]]).is_empty()
		and not sim.evolve_members(0,[selected[0],{"cell":63,"member":4}]).is_empty()
		and sim.minerals[0]==200 and sim.journal.actions.size()==actions_before, "invalid members never partially evolve")
	check(sim.evolve_members(0,selected)=="" and sim.minerals[0]==50
		and sim.pending_evolution_fee(0,63,1)==50 and sim.pending_evolution_fee(0,63,3)==50
		and sim.pending_evolution_fee(0,64,2)==50 and sim.refund_value(0,63)==0, "batch cost and cancellable fee are per member, not a deployed-group refund")
	check(not sim.evolve_recruit(0,63,1).is_empty() and sim.minerals[0]==50, "cannot pay twice for an evolved member")
	check(sim.evolve_recruit(0,63)=="" and sim.minerals[0]==0 and sim.pending_evolution_fee(0,63,0)==50,
		"second evolution accumulates only the pending fees")
	check(sim.units.size()==8 and sim.units.all(func(u):return u.kind=="zergling")
		and sim.last_formations[0].all(func(slot):return Catalog.evolved_count(slot)==0),
		"previous wave and public snapshot stay unchanged")
	var replay = bare(42,settings)
	for index in range(sim.journal.actions.size()):
		if index==actions_before:replay._spawn_wave()
		check(replay.apply_action(sim.journal.actions[index])=="", "replay evolution action %d" % index)
	check(replay.deployment_members(0)==sim.deployment_members(0) and replay.wallet(0)==sim.wallet(0),
		"replay preserves the selected individuals and resolved positions")
	replay._spawn_wave()
	check(replay.units.size()==16 and replay.units.filter(func(u):return u.kind=="baneling").size()==4
		and Catalog.evolved_count(replay.last_formations[0][0])==3 and Catalog.evolved_count(replay.last_formations[0][1])==1
		and replay.refund_value(0,63)==0 and replay.refund_value(0,64)==0, "next wave fields four banelings and clears both refunds")
	check(sim.cancel_evolution(0,[selected[0]])=="" and sim.minerals[0]==50
		and sim.pending_evolution_fee(0,63,3)==50 and sim.refund_value(0,63)==0,
		"undo returns only the selected evolution fee")
	check(sim.sell(0,63)=="" and sim.minerals[0]==50, "removing a fielded pack does not refund pending changes")
	_evolution_refund_policy()

	var fight=bare()
	tune(fight,"rifle",{"hp":500,"speed":0,"damage":0,"food":2,"armor":0,"health_regen":0,"skills":{}})
	var source: Dictionary=fight.spawn_unit(0,"corruptor",field(0,0))
	var victim: Dictionary=fight.spawn_unit(1,"rifle",field(3,0))
	var control: Dictionary=fight.spawn_unit(1,"rifle",field(15,0))
	for unit in [victim,control]:
		unit.dots=[{"rate":200,"until_tick":4,"team":0,"kind":"test_dot"}]
	fight.step()
	check(victim.get("corruption_until_tick",0)>fight.tick and not control.has("corruption_until_tick"),"corruption selects an eligible ground target even without an air opponent")
	var damage: float=200.0/float(fight.rules.tick_rate)
	check(is_equal_approx(victim.hp,500-damage*1.2) and is_equal_approx(control.hp,500-damage),"corruption increases damage taken by twenty percent")
	var sc: Dictionary=fight.spawn_unit(1,"scourge",field(4,0))
	var flier: Dictionary=fight.spawn_unit(1,"mutalisk",field(1,0))
	fight._build_buckets()
	check(fight._target(source).get("id",0)==sc.id,"fresh anti-air targeting prefers high-threat scourge")
	source.locked_target_id=flier.id
	check(fight._target(source).get("id",0)==flier.id,"scourge cannot steal an already locked target")

	var impact=bare()
	tune(impact,"mutalisk",{"hp":500,"armor":0,"speed":0,"damage":0,"health_regen":0,"skills":{}})
	var bomber: Dictionary=impact.spawn_unit(0,"scourge",field(0,0))
	var first: Dictionary=impact.spawn_unit(1,"mutalisk",field(0.6,0))
	var neighbor: Dictionary=impact.spawn_unit(1,"mutalisk",field(0.9,0))
	impact.step()
	check(not impact.units.has(bomber) and first.hp==310 and neighbor.hp==500,"ordinary scourge pays its life for a single air hit, with no splash to the second aircraft")


func _evolution_refund_policy() -> void:
	var settings := {"races":["zerg","terran"], "start_minerals":1000}
	var pair := [{"cell":0,"member":1},{"cell":0,"member":2}]
	var first := [{"cell":0,"member":1}]
	for undo in [false,true]:
		var sim = bare(42,settings)
		check(sim.recruit(0,"zergling",0)=="" and sim.evolve_members(0,pair)=="" and sim.refund_value(0,0)==400,
			"mixed fresh pack refund includes two paid evolutions")
		if undo:
			check(sim.cancel_evolution(0,first)=="" and sim.minerals[0]==650 and sim.refund_value(0,0)==350,
				"undo one returns 50 and remaining pack refund is 350")
		check(sim.sell(0,0)=="" and sim.minerals[0]==1000 and sim.formations[0].is_empty(),
			"refund removes all group members without double paying")
		var replay = bare(42,settings)
		for action in sim.journal.actions:
			check(replay.apply_action(action)=="","replay cancel/refund action")
		check(replay.wallet(0)==sim.wallet(0) and replay.formations[0].is_empty(),"replay preserves wallet and roster")
	var sim = bare(42,settings)
	check(sim.recruit(0,"zergling",0)=="" and sim.evolve_recruit(0,0,0)=="","buy with one initial Baneling")
	sim._spawn_wave()
	check(sim.evolve_members(0,pair)=="" and sim.refund_value(0,0)==0,"fielded group remains nonrefundable with pending evolutions")
	var balance: Dictionary = sim.wallet(0)
	check(not sim.cancel_evolution(0,[first[0],{"cell":0,"member":0}]).is_empty() and sim.wallet(0)==balance,
		"mixed old and new evolutions cannot be cancelled partially")
	check(sim.cancel_evolution(0,first)=="" and sim.minerals[0]==balance.minerals+50
		and sim.pending_evolution_fee(0,0,2)==50,"only the chosen currently pending member can be restored")
	check(sim.units.size()==4 and sim.units.filter(func(u):return u.kind=="baneling").size()==1,
		"past wave units never change")
	sim._spawn_wave()
	balance=sim.wallet(0)
	check(not sim.cancel_evolution(0,[pair[1]]).is_empty() and sim.wallet(0)==balance,
		"wave spawn expires pending undo with no wallet changes")
	check(sim.sell(0,0)=="" and sim.wallet(0)==balance and sim.units.size()==8,
		"removal keeps all fielded members and returns nothing")
	var old = bare(42,settings)
	old.recruit(0,"zergling",0)
	old._spawn_wave()
	old.evolve_recruit(0,0,1)
	var old_wallet: int = old.minerals[0]
	check(old.apply_action({"type":"sell","team":0,"cell":0},true)=="" and old.minerals[0]==old_wallet+50,
		"old journals replay the previous deployed sale refund explicitly")
