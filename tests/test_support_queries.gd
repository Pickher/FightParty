# 医疗/回盾共享前排查询：对照原逐个扫描，并验证缓存不改变治疗与回盾结果。
# godot --headless --path . --script res://tests/test_support_queries.gd
extends SceneTree
const SupportFronts = preload("res://scripts/skills/services/support_fronts.gd")
const ShieldRestore = preload("res://scripts/skills/shield_restore.gd")
const Sim = preload("res://scripts/battle_sim.gd")
var failures := 0
var checks := 0

class QuerySim:
	extends RefCounted
	var tick := 1
	var units: Array = []
	var support_fronts = SupportFronts.new()
	var structure_checks := 0
	var threats: Array = []
	var threat_queries := 0
	var rules := {"layout":{"spawn_x":10.0}}
	var catalog := {
		"fighter":{"layer":"ground","damage":5.0},
		"default_ground":{"damage":3.0},
		"passive":{"layer":"ground","damage":0.0},
		"medic":{"layer":"ground","damage":0.0,"skills":{"healing":{}}},
		"armed_medic":{"layer":"ground","damage":5.0,"skills":{"healing":{}}},
		"air":{"layer":"air","damage":10.0},
		"tower":{"layer":"ground","damage":10.0,"structure":true}
	}
	func is_structure(unit: Dictionary) -> bool:
		structure_checks+=1
		return bool(catalog[unit.kind].get("structure",false))
	func mirror_x(team: int, value: float) -> float:
		return value if team==0 else 200.0-value
	func visible_enemies_near(_pos: Vector2, _radius: float, _team: int) -> Array:
		threat_queries+=1
		return threats

class UncachedSim:
	extends "res://scripts/battle_sim.gd"
	func _build_buckets() -> void:
		super._build_buckets()
		get("support_fronts").invalidate()

func check(ok: bool, message: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL: "+message)

func _initialize() -> void:
	_ties_and_filters()
	_empty_and_self()
	_refresh_and_fallback()
	_lazy_decision_window()
	_randomized_scan_equivalence()
	_following_and_threats()
	_simulation_equivalence()
	print("Support queries checks: ",checks,", failures: ",failures)
	quit(0 if failures==0 else 1)

func soldier(id: int, team: int, x: float, kind := "fighter", hp := 100.0) -> Dictionary:
	return {"id":id,"team":team,"pos":Vector2(x,float(id%7)),"kind":kind,"hp":hp}

func _id(front: Dictionary) -> int:
	return int(front.get("id",-1))

# Behavior oracles copied from the original global scans, including strict ties and hp rules.
func _healing_scan(sim, team: int) -> Dictionary:
	var forward := 1.0 if team==0 else -1.0
	var front: Dictionary = {}
	for ally in sim.units:
		if ally.team!=team or sim.is_structure(ally) or sim.catalog[ally.kind].get("skills",{}).has("healing") or sim.catalog[ally.kind].get("layer","ground")!="ground":continue
		if front.is_empty() or float(ally.pos.x)*forward>float(front.pos.x)*forward:front=ally
	return front

func _shield_scan(sim, unit: Dictionary) -> Dictionary:
	var forward := 1.0 if int(unit.team)==0 else -1.0
	var front: Dictionary = {}
	for ally in sim.units:
		if int(ally.team)!=int(unit.team) or int(ally.id)==int(unit.id) or ally.hp<=0 or sim.is_structure(ally):continue
		var stats: Dictionary = sim.catalog[ally.kind]
		if str(stats.get("layer","ground"))!="ground" or float(stats.get("damage",0))<=0.0:continue
		if front.is_empty() or float(ally.pos.x)*forward>float(front.pos.x)*forward:front=ally
	return front

func _compare(sim, label: String) -> void:
	for team in range(2):
		check(_id(SupportFronts.healer_front(sim,team))==_id(_healing_scan(sim,team)),label+" healer team %d"%team)
	for unit in sim.units:
		check(_id(SupportFronts.shield_front(sim,unit))==_id(_shield_scan(sim,unit)),label+" shield id %d"%unit.id)

func _ties_and_filters() -> void:
	var sim=QuerySim.new()
	for team in range(2):
		var offset:=team*100
		var forward:=1.0 if team==0 else -1.0
		# Larger ID deliberately precedes smaller ID at the same x.
		for item in [soldier(30+offset,team,100),soldier(10+offset,team,100),
				soldier(50+offset,team,100+30*forward,"medic"),
				soldier(60+offset,team,100+40*forward,"air"),
				soldier(70+offset,team,100+50*forward,"tower"),
				soldier(80+offset,team,100+10*forward,"passive"),
				soldier(90+offset,team,100+20*forward,"fighter",0.0)]:
			sim.units.append(item)
	sim.support_fronts.prepare(sim)
	_compare(sim,"strict ties and filters")
	for team in range(2):
		var offset:=team*100
		check(_id(sim.support_fronts.front_for_healer(team))==90+offset,"healer preserves hp<=0 eligibility")
		check(_id(sim.support_fronts.front_for_shield({"id":30+offset,"team":team}))==10+offset,"first-place sentry excludes itself and uses second")
		check(_id(sim.support_fronts.front_for_shield({"id":10+offset,"team":team}))==30+offset,"equal x uses original units order, not lowest ID")
	var scans: int = sim.structure_checks
	for _i in range(100):
		for team in range(2):
			SupportFronts.healer_front(sim,team)
			SupportFronts.shield_front(sim,{"id":30+team*100,"team":team})
	check(sim.structure_checks==scans,"prepared repeated support queries do not rescan units")
	# An armed healer is a valid sentry front, but remains excluded by healing's rule.
	sim.units=[soldier(1,0,10,"fighter"),soldier(2,0,20,"armed_medic")]
	sim.support_fronts.prepare(sim)
	check(_id(SupportFronts.healer_front(sim,0))==1,"healer filters only the healing skill")
	check(_id(SupportFronts.shield_front(sim,{"id":99,"team":0}))==2,"sentry accepts an armed ground healer")
	# No damage requirement belongs to the medic front selector.
	sim.units[1].kind="passive"
	sim.support_fronts.prepare(sim)
	check(_id(SupportFronts.healer_front(sim,0))==2,"passive ground ally remains a medic front")

func _empty_and_self() -> void:
	var sim=QuerySim.new()
	sim.support_fronts.prepare(sim)
	check(SupportFronts.healer_front(sim,0).is_empty(),"empty healer front")
	check(SupportFronts.shield_front(sim,{"id":1,"team":1}).is_empty(),"empty sentry front")
	sim.units=[soldier(1,0,100),soldier(2,1,100,"medic"),soldier(3,1,20,"air"),soldier(4,1,10,"tower")]
	sim.support_fronts.prepare(sim)
	_compare(sim,"single front and absent opposing ground")
	check(SupportFronts.shield_front(sim,sim.units[0]).is_empty(),"lone sentry cannot follow itself")
	check(SupportFronts.healer_front(sim,1).is_empty(),"medic/air/structure alone do not form a medic front")

func _refresh_and_fallback() -> void:
	var sim=QuerySim.new()
	sim.units=[soldier(1,0,20),soldier(2,0,10),soldier(3,1,70)]
	_compare(sim,"unprepared standalone fallback")
	sim.support_fronts.prepare(sim)
	for change in range(6):
		match change:
			0:sim.units[0].hp=0.0
			1:sim.units.remove_at(0)
			2:sim.units.append(soldier(4,0,80,"default_ground"))
			3:sim.units[-1].kind="air"
			4:sim.units[-1].kind="fighter";sim.units[-1].team=1
			5:sim.units[-1].pos.x=5.0
		# Explicit rebuild must refresh even if several mutations share a tick.
		sim.support_fronts.prepare(sim)
		_compare(sim,"refresh death/removal/birth/morph/team/motion %d"%change)
	sim.tick+=1
	sim.units.append(soldier(5,0,150))
	_compare(sim,"new tick without preparation falls back")
	sim.support_fronts.prepare(sim)
	sim.support_fronts.invalidate()
	sim.units[-1].kind="air"
	_compare(sim,"invalidated same-tick fallback")
	check(sim.support_fronts.front_for_healer(0).is_empty(),"invalidate releases cached unit references")
	var other=QuerySim.new()
	other.tick=sim.tick
	other.units=[soldier(6,0,1)]
	sim.support_fronts.prepare(sim)
	other.support_fronts=sim.support_fronts
	_compare(other,"different simulation cannot reuse same-tick cache")
	other.support_fronts=null
	_compare(other,"standalone sim with no cache")

func _randomized_scan_equivalence() -> void:
	var sim=QuerySim.new()
	var rng:=RandomNumberGenerator.new()
	rng.seed=6217
	var kinds: Array = sim.catalog.keys()
	for sample in range(24):
		sim.units=[]
		for i in range(64):
			# Integer x deliberately produces many strict-order ties.
			sim.units.append(soldier(1000-i,rng.randi_range(0,1),float(rng.randi_range(-5,5)),kinds[rng.randi_range(0,kinds.size()-1)],[0.0,1.0,100.0][i%3]))
		sim.support_fronts.prepare(sim)
		_compare(sim,"randomized original-scan oracle %d"%sample)

func _lazy_decision_window() -> void:
	var sim=QuerySim.new()
	for i in range(1,65):sim.units.append(soldier(i,0,float(i)))
	# A pure fighting force opens/closes windows but never requests a support front.
	for _i in range(20):
		sim.support_fronts.begin_step(sim)
		check(sim.support_fronts.is_current_step(sim) and not sim.support_fronts.is_prepared_for(sim),"decision window begins without building rankings")
		sim.support_fronts.invalidate()
		sim.tick+=1
	check(sim.structure_checks==0,"no support query means zero front-selection scans")
	sim.support_fronts.begin_step(sim)
	check(_id(SupportFronts.healer_front(sim,0))==64,"first lazy healer query returns the front")
	check(sim.structure_checks==sim.units.size() and sim.support_fronts.is_prepared_for(sim),"first lazy query builds both rankings in one scan")
	var checks_after_first: int = sim.structure_checks
	for _i in range(100):
		SupportFronts.healer_front(sim,0)
		check(_id(SupportFronts.shield_front(sim,sim.units[-1]))==63,"lazy sentry query excludes itself from shared ranking")
	check(sim.structure_checks==checks_after_first,"repeated healer and sentry queries share the first scan")
	sim.support_fronts.invalidate()
	sim.units[-1].pos.x=-1.0
	check(_id(SupportFronts.healer_front(sim,0))==63,"invalidated standalone query reads the changed positions")
	check(sim.structure_checks==checks_after_first+sim.units.size(),"invalidated standalone query uses original scan")
	check(not sim.support_fronts.is_current_step(sim) and not sim.support_fronts.is_prepared_for(sim),"fallback does not silently reopen the decision window")
	sim.support_fronts.ensure_prepared(sim)
	check(sim.structure_checks==checks_after_first+sim.units.size(),"ensure cannot build outside the valid decision window")
	# A fresh window also supports sentry-first access and discards the previous ranking.
	sim.support_fronts.begin_step(sim)
	check(_id(SupportFronts.shield_front(sim,sim.units[0]))==63,"sentry-first lazy rebuild uses current positions")
	check(sim.structure_checks==checks_after_first+2*sim.units.size(),"sentry-first access performs exactly one new scan")

func _following_and_threats() -> void:
	for team in range(2):
		var sim=QuerySim.new()
		var forward:=1.0 if team==0 else -1.0
		var sentry:=soldier(1,team,100)
		sim.units=[sentry,soldier(2,team,100-2*forward),soldier(3,team,100-6*forward)]
		var component=ShieldRestore.new()
		component.configure("shield_restore",sentry,{"follow_distance":3.0,"nearby_radius":12.0,"danger_distance":4.0})
		var front: Dictionary = _shield_scan(sim,sentry)
		var goal:=Vector2(float(front.pos.x)-3.0*forward,front.pos.y)
		sim.support_fronts.prepare(sim)
		check(component._follow_goal(sim,sentry)==goal,"sentry follow goal unchanged team %d"%team)
		sim.threats=[soldier(10,1-team,100-3*forward)]
		var safe: float = minf(float(front.pos.x)*forward-3.0,float(sim.threats[0].pos.x)*forward-4.0)
		check(component._safe_x(sim,sentry)==safe and sim.threat_queries==1,"enemy threat query is still applied locally team %d"%team)

func _fill_support_battle(sim) -> void:
	for team in range(2):
		for item in [["medic",Vector2(92,57)],["medic",Vector2(91,60)],["sentry",Vector2(92,60)],
				["sentry",Vector2(91,61)],["marauder",Vector2(95,56)],["vanguard",Vector2(95,59)],
				["vanguard",Vector2(94,62)],["viking",Vector2(95,64)]]:
			var ally: Dictionary=sim.spawn_unit(team,item[0],sim.mirror_point(team,item[1]))
			ally.hp*=0.65
			ally.shield*=0.25

func _simulation_equivalence() -> void:
	var settings: Dictionary = {"structures":false,"first_wave_seconds":1000000.0}
	var cached=Sim.new(42,settings)
	var scanned=UncachedSim.new(42,settings)
	_fill_support_battle(cached)
	_fill_support_battle(scanned)
	var cache=cached.get("support_fronts")
	check(cache!=null,"simulation owns its support query cache")
	if cache==null:return
	cached._build_buckets()
	check(cache.is_current_step(cached) and not cache.is_prepared_for(cached),"building spatial buckets only opens the lazy support window")
	SupportFronts.healer_front(cached,0)
	check(cache.is_prepared_for(cached),"first support query in the simulation prepares the cache")
	# External same-tick spawning must not leave a valid stale ranking.
	var spawned: Dictionary=cached.spawn_unit(0,"rifle",Vector2(96,67))
	scanned.spawn_unit(0,"rifle",Vector2(96,67))
	check(not cache.is_prepared_for(cached),"external spawn invalidates cached fronts")
	check(_id(SupportFronts.healer_front(cached,0))==int(spawned.id),"standalone query sees newly spawned front")
	for step_index in range(32):
		var actual: Array=cached.step()
		var expected: Array=scanned.step()
		check(actual==expected,"cached support events match old scans at step %d"%step_index)
		check(cached.units==scanned.units,"cached healing/shields/movement/skill state match old scans at step %d"%step_index)
		check(cached.active_beams==scanned.active_beams,"cached support beams match old scans at step %d"%step_index)
		check(not cache.is_prepared_for(cached),"settlement invalidates support snapshots at step %d"%step_index)
