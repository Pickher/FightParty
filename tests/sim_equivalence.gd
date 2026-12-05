# 中文导读：性能重构前后运行同一脚本，比较每场的 SHA-256；不是固定版本的金样测试。
# godot --headless --path . --script res://tests/sim_equivalence.gd
# 可用 -- --scenario=support_siege --ticks=300；默认六场、各 300 tick。
# 摘要逐 tick 包含战斗状态、事件、公开 skill_states 与真实组件 state，字典键先稳定排序。
# 不包含派生空间索引、缓存或脚本对象，不读取/改写玩家存档。
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
const Catalog = preload("res://scripts/catalog.gd")
const CASES := ["all_roster", "terran_zerg", "protoss_blight", "support_siege", "corpse_splash", "capital_ships"]
var failures := 0
var coverage: Dictionary = {}
var ticks_per_case := 300

func _initialize() -> void:
	var selected := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario="):selected=arg.trim_prefix("--scenario=")
		elif arg.begins_with("--ticks="):ticks_per_case=int(arg.trim_prefix("--ticks="))
	if ticks_per_case<=0 or (not selected.is_empty() and not CASES.has(selected)):
		printerr("FAIL: invalid scenario or tick count")
		quit(1)
		return
	for name in CASES:
		if selected.is_empty() or selected==name:run_case(name)
	print("EQUIVALENCE COVERAGE ",JSON.stringify(coverage))
	if selected.is_empty() and ticks_per_case>=300:
		for feature in ["healing", "shield_restore", "yamato", "deployment", "corpse_raise", "area_impact"]:
			if int(coverage.get(feature,0))==0:fail("missing exercised feature: "+feature)
	print("EQUIVALENCE ","PASS" if failures==0 else "FAIL",": ",failures," failures; compare scenario hashes between revisions")
	quit(1 if failures else 0)

func fail(message: String) -> void:
	failures+=1
	printerr("FAIL: "+message)

func roster(sim, race: String = "") -> Array:
	var kinds: Array = []
	for kind in sim.catalog:
		var stats: Dictionary = sim.catalog[kind]
		if Catalog.is_ready(stats) and (race.is_empty() or stats.race==race):kinds.append(kind)
	kinds.sort()
	return kinds

func spawn(sim, team: int, kind: String, local_point: Vector2, injured: bool = false) -> Dictionary:
	var unit: Dictionary = sim.spawn_unit(team,kind,sim.mirror_point(team,local_point))
	if injured:
		unit.hp=float(unit.hp)*0.6
		unit.shield=float(unit.shield)*0.2
	return unit

func lines(sim, left: Array, right: Array, injured: bool = false) -> void:
	for team in range(2):
		var kinds: Array = left if team==0 else right
		var rows := mini(10,kinds.size())
		for i in range(kinds.size()):
			spawn(sim,team,str(kinds[i]),Vector2(94.0-float(i/rows)*1.8,59.0+(float(i%rows)-float(rows-1)*0.5)*1.6),injured)

func setup(name: String):
	var sim = Sim.new(271828,{"structures":false,"first_wave_seconds":1000000.0})
	match name:
		"all_roster":
			var kinds := roster(sim)
			# 主表的全部可购买兵种，以及直接生成的三类召唤物。
			for kind in sim.catalog:
				if sim.catalog[kind].get("status","")=="summoned":kinds.append(kind)
			lines(sim,kinds,kinds)
		"terran_zerg":lines(sim,roster(sim,"terran"),roster(sim,"zerg"))
		"protoss_blight":lines(sim,roster(sim,"protoss"),roster(sim,"blight"))
		"support_siege":
			for team in range(2):
				spawn(sim,team,"medic",Vector2(92,56))
				spawn(sim,team,"sentry",Vector2(92,60))
				spawn(sim,team,"sentry",Vector2(91,61))
				for i in range(4):spawn(sim,team,"marauder",Vector2(94,55+i),true)
				for i in range(4):spawn(sim,team,"immortal",Vector2(94,59+i),true)
				spawn(sim,team,"mortar",Vector2(90,58))
				spawn(sim,team,"piercer",Vector2(91,60))
		"corpse_splash":
			for team in range(2):
				spawn(sim,team,"gravedigger",Vector2(94,58))
				spawn(sim,team,"gravedigger",Vector2(94,60))
				spawn(sim,team,"mortar",Vector2(89,59))
				for i in range(12):spawn(sim,team,"rotling",Vector2(96-float(i/6)*0.8,56.5+float(i%6)),true)
				for i in range(3):spawn(sim,team,"baneling",Vector2(95,57+i*2))
		"capital_ships":
			for team in range(2):
				spawn(sim,team,"battlecruiser",Vector2(94,56))
				spawn(sim,team,"battlecruiser",Vector2(94,62))
				spawn(sim,team,"abomination",Vector2(95,59))
				spawn(sim,team,"thor",Vector2(93,59))
				spawn(sim,team,"medic",Vector2(92,58))
	return sim

func run_case(name: String) -> void:
	var sim = setup(name)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	var known_kinds: Dictionary = {}
	for unit in sim.units:known_kinds[unit.id]=unit.kind
	for i in range(ticks_per_case):
		var events: Array = sim.step()
		var component_states: Dictionary = {}
		for unit in sim.units:
			var states: Dictionary = {}
			for component in sim.skill_system.components(unit):
				states[component.id]=component.snapshot()
				for key in component.view_fields:
					if component.state.has(key) and (not unit.has(key) or not exact_equal(unit[key],component.state[key])):
						fail("%s tick %d unit %d: stale public field %s" % [name,sim.tick,unit.id,key])
			if not exact_equal(unit.get("skill_states",{}),states):
				fail("%s tick %d unit %d: public skill_states differs from components" % [name,sim.tick,unit.id])
			component_states[unit.id]=states
			if unit.get("siege_state","")=="deployed":count_feature("deployment")
			if not known_kinds.has(unit.id):
				if bool(unit.get("summoned",false)):
					count_feature("summoned")
					if known_kinds.get(int(unit.get("owner_id",0)),"")=="gravedigger":count_feature("corpse_raise")
				known_kinds[unit.id]=unit.kind
		for event in events:
			if event.type in ["yamato", "area_impact", "death"]:count_feature(str(event.type))
		for beam in sim.active_beams:
			if bool(beam.get("healing",false)):count_feature("healing")
			if bool(beam.get("shield_restore",false)):count_feature("shield_restore")
		# 公共快照会隐藏未被侦测的敌人；等价检查仍需覆盖双方完整状态。
		var travelers: Array = sim.wave_march.travelers.keys()
		travelers.sort()
		var state := {
			"world":sim.get_snapshot(0),"all_units":sim.units,"events":events,"components":component_states,
			"minerals":sim.minerals,"kills":sim.kills,"damage_done":sim.damage_done,
			"next_id":sim.next_id,"revealed_tick":sim.revealed_tick,"final_wave_tick":sim.final_wave_tick,
			"spawn_queue":sim.spawn_queue,"pending_effects":sim.pending_effects,
			"aura_modifiers":sim.aura_modifiers,"teleports":sim.teleports,"self_destruct":sim.self_destruct,
			"ground_detours":sim.ground_detours,"wave_travelers":travelers,"unit_tactics":sim.unit_tactics,
			"nexus_recalls":sim.nexus_recalls,"support_fields":sim.support_fields,
			"tower_builds":sim.tower_builds,"built_tower_ids":sim._built_tower_ids,"tower_rebuild_at":sim._tower_rebuild_at,
			"formations":sim.formations,"last_formations":sim.last_formations,"journal":sim.journal,
			"economy":sim.economy.ledger(),"income_tick":sim.economy.last_income_tick,
			"scan_tick":sim.economy.last_scan_tick,"income_tier":sim.economy.last_tier
		}
		digest.update(var_to_bytes(canonical(state)))
		if failures>0 or sim.finished:break
	print("EQUIVALENCE %s ticks=%d units=%d winner=%d sha256=%s" % [name,sim.tick,sim.units.size(),sim.winner,digest.finish().hex_encode()])

func count_feature(name: String) -> void:
	coverage[name]=int(coverage.get(name,0))+1

func exact_equal(left: Variant, right: Variant) -> bool:
	return var_to_bytes(canonical(left))==var_to_bytes(canonical(right))

func canonical(value: Variant) -> Variant:
	if value is Dictionary:
		var entries: Array = []
		var keys: Array = value.keys()
		keys.sort_custom(func(a,b):return str(typeof(a))+":"+var_to_str(a)<str(typeof(b))+":"+var_to_str(b))
		for key in keys:entries.append([canonical(key),canonical(value[key])])
		return ["Dictionary",entries]
	if value is Array:
		var values: Array = []
		for item in value:values.append(canonical(item))
		return ["Array",values]
	if value is Object:
		fail("script object found in simulation state")
		return null
	return value
