# Compare rifle event dispatch with the previous full-scan behavior.
# Battlecruiser/medivac use the separate shared 3D layer and are outside this test.
# CPU-only, small deterministic cases; no main scene, player settings, or battle journal.
extends SceneTree
const RifleVisual = preload("res://scripts/rifle_visual.gd")
var failures := 0
var checks := 0

class ScanRifle:
	extends "res://scripts/rifle_visual.gd"
	func event(event_data: Dictionary, before: Dictionary, _units: Array, revealed: bool) -> void:
		if event_data.type == "attack":
			for victim in before.values():
				var impact_radius: float = maxf(float(victim.get("body_radius",0.4)),float(event_data.get("splash",0)))
				if victim.team != event_data.team and victim.pos.distance_to(event_data.to) <= impact_radius and poses.has(victim.id):
					poses[victim.id]["impact"] = (event_data.to-event_data.from).normalized()
		if event_data.type == "death" and before.has(event_data.id):
			var unit: Dictionary = before[event_data.id]
			if unit.team != 0 and not revealed:
				return
			var pose: Dictionary = poses.get(unit.id,{})
			var facing := int(pose.get("direction",0 if unit.team == 0 else 4))
			var impulse: Vector2 = pose.get("impact",-Vector2.from_angle(facing*PI/4.0))
			corpses.append({"pos":event_data.pos,"direction":poses.get(unit.id,{}).get("direction",0 if unit.team == 0 else 4),"at":clock,"impulse":impulse})
		if event_data.type == "attack" and event_data.kind == "rifle":
			# 分段弹道带source_id，兼容旧事件的位置匹配。
			for unit in before.values():
				var matches_source: bool = int(event_data.source_id)==int(unit.id) if event_data.has("source_id") else unit.pos.is_equal_approx(event_data.from)
				if unit.kind == "rifle" and unit.team == event_data.team and matches_source and poses.has(unit.id):
					var pose: Dictionary = poses[unit.id]
					pose.direction = direction(event_data.to - event_data.from)
					pose.fire_at = clock
					if pose.state != "fire":
						pose.since = clock
					pose.state = "fire"
					break

func check(ok: bool, message: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		printerr(message)

func unit(id: int, kind: String, team: int, pos: Vector2, radius := 0.4, weapon := 0) -> Dictionary:
	return {"id":id,"kind":kind,"team":team,"pos":pos,"prev":pos,"body_radius":radius,"weapon_index":weapon}

func snapshots(units: Array) -> Dictionary:
	var result: Dictionary = {}
	for item in units:result[item.id]=item.duplicate()
	return result

func same_event(current, reference, event_data: Dictionary, before: Dictionary, live: Array, message: String, revealed := true) -> Dictionary:
	var actual: Dictionary = event_data.duplicate(true)
	var expected: Dictionary = event_data.duplicate(true)
	current.event(actual,before,live,revealed)
	reference.event(expected,before,live,revealed)
	check(current.poses==reference.poses,message+": poses")
	check(current.corpses==reference.corpses,message+": corpses")
	check(actual==expected,message+": event")
	return actual

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	test_rifle_sources()
	test_rifle_impacts()
	test_rifle_lifecycle()
	test_expedition_squad()
	print("Visual event checks: ",checks,", failures: ",failures)
	quit(0 if failures==0 else 1)

func test_rifle_sources() -> void:
	var current=RifleVisual.new()
	var reference=ScanRifle.new()
	# Deliberately insert IDs out of order; colocated wrong-team units come first.
	var live: Array = [unit(30,"rifle",1,Vector2(2,2)),unit(20,"rifle",0,Vector2(2,2)),unit(10,"rifle",0,Vector2(2,2))]
	var before:=snapshots(live)
	current.observe(live)
	reference.observe(live)
	current.clock=2.0
	reference.clock=2.0
	current.prepare_events(before,live)
	var shot: Dictionary = {"type":"attack","kind":"rifle","team":0,"from":Vector2(2,2),"to":Vector2(5,5),"source_id":10}
	same_event(current,reference,shot,before,live,"rifle source ID")
	check(current.poses[10].state=="fire" and current.poses[20].state=="idle","ID selects only the matching source")
	shot.source_id=999
	same_event(current,reference,shot,before,live,"rifle missing ID does not use position")
	check(current.poses[20].state=="idle","Missing source ID must not fall back to colocated unit")
	shot.source_id=30
	same_event(current,reference,shot,before,live,"rifle wrong-team source")
	shot.source_id="10"
	same_event(current,reference,shot,before,live,"rifle numeric-string ID")
	shot.erase("source_id")
	shot.from=Vector2(2.000001,2)
	same_event(current,reference,shot,before,live,"rifle legacy approximate position and insertion order")
	check(current.poses[20].state=="fire","Legacy source is first matching insertion, not lowest ID")
	current.poses.erase(20)
	reference.poses.erase(20)
	same_event(current,reference,shot,before,live,"rifle legacy skips missing pose")
	current.reset()
	reference.reset()
	current.observe(live)
	reference.observe(live)
	# No prepare after reset: the old standalone event API must still work.
	shot.source_id=20
	same_event(current,reference,shot,before,live,"rifle reset and unprepared caller")
	var other_before: Dictionary = before.duplicate(true)
	other_before[30].pos=Vector2(5,5)
	same_event(current,reference,shot,other_before,live,"rifle unprepared new snapshot")

func test_rifle_impacts() -> void:
	var current=RifleVisual.new()
	var reference=ScanRifle.new()
	var live: Array = []
	# These occupy different cells and include exact radius equality, negative cells,
	# mixed body radii, same-team exclusion, and a victim without a visual pose.
	live.append(unit(1,"rifle",1,Vector2(-4,0),1.0))
	live.append(unit(2,"rifle",1,Vector2(-4.0001,0),1.0))
	live.append(unit(3,"rifle",1,Vector2(4,0),1.0))
	live.append(unit(4,"rifle",0,Vector2(-4,0),1.0))
	live.append(unit(5,"rifle",1,Vector2(-3,0),0.0))
	live.append(unit(6,"rifle",1,Vector2(-3,0),4.0))
	var rng:=RandomNumberGenerator.new()
	rng.seed=88421
	for i in range(7,167):
		live.append(unit(i,"rifle",i%2,Vector2(rng.randf_range(-24,24),rng.randf_range(-24,24)),[0.2,0.4,0.8,1.5][i%4]))
	var before:=snapshots(live)
	before[5].erase("body_radius") # Preserve the original default radius of 0.4.
	var original_before: Dictionary = before.duplicate(true)
	var original_live: Array = live.duplicate(true)
	current.observe(live)
	reference.observe(live)
	current.poses.erase(6)
	reference.poses.erase(6)
	current.prepare_events(before,live)
	var shot: Dictionary = {"type":"attack","kind":"marauder","team":0,"from":Vector2(-9,1),"to":Vector2(-3,0),"splash":0.0}
	same_event(current,reference,shot,before,live,"rifle exact body-radius edge across cell boundary")
	check(current.poses[1].has("impact") and not current.poses[2].has("impact"),"Exact boundary included; just outside excluded")
	check(not current.poses[4].has("impact") and not current.poses.has(6),"No allied impact and no synthesized missing pose")
	shot.to=Vector2(3,0)
	same_event(current,reference,shot,before,live,"rifle positive cell boundary")
	for i in range(160):
		shot.team=i%2
		shot.from=Vector2(rng.randf_range(-30,30),rng.randf_range(-30,30))
		shot.to=Vector2(rng.randf_range(-24,24),rng.randf_range(-24,24))
		shot.splash=[0.0,0.4,1.0,3.0,7.0][i%5]
		same_event(current,reference,shot,before,live,"rifle randomized impact %d" % i)
	shot.to=Vector2(-3,0)
	shot.from=shot.to
	shot.splash=1000.0
	same_event(current,reference,shot,before,live,"rifle huge splash fallback and zero-length impulse")
	check(before==original_before and live==original_live,"Visual indexing/events must not mutate simulation snapshots or live units")

func test_rifle_lifecycle() -> void:
	var current=RifleVisual.new()
	var reference=ScanRifle.new()
	var initial: Array = [unit(1,"rifle",0,Vector2(0,0)),unit(2,"rifle",1,Vector2(4,0))]
	var before:=snapshots(initial)
	current.observe(initial)
	reference.observe(initial)
	# ID 2 dies in this step; ID 3 is born and attacks in the same step.
	var newborn: Dictionary = unit(3,"rifle",0,Vector2(3,1))
	var live: Array = [initial[0],newborn]
	current.observe(live,false)
	reference.observe(live,false)
	before[3]=newborn.duplicate()
	current.prepare_events(before,live)
	var attack: Dictionary = {"type":"attack","kind":"rifle","source_id":3,"team":0,"from":Vector2(3,1),"to":Vector2(4,0)}
	same_event(current,reference,attack,before,live,"rifle newborn fires before dead pose pruning")
	same_event(current,reference,{"type":"death","id":2,"pos":Vector2(4,0),"team":1},before,live,"rifle death follows impact")
	check(current.corpses.size()==1 and current.corpses[0].impulse==Vector2(1,-1).normalized(),"Death uses most recent impact direction")
	attack.from=Vector2(4,-1)
	same_event(current,reference,attack,before,live,"rifle later impact preserves previously created corpse")
	check(current.corpses[0].impulse==Vector2(1,-1).normalized(),"Later attack must not rewrite an earlier corpse")
	same_event(current,reference,{"type":"death","id":2,"pos":Vector2(4,0),"team":1},before,live,"hidden enemy death",false)
	check(current.corpses.size()==1,"Unrevealed enemy death stays hidden")
	current.observe(live)
	reference.observe(live)
	check(current.poses==reference.poses and not current.poses.has(2),"Final observe prunes dead pose after events")
	var next_before:=snapshots(live)
	current.prepare_events(next_before,live)
	same_event(current,reference,attack,next_before,live,"rifle next-step index replaces old snapshot")

func test_expedition_squad() -> void:
	var visual := RifleVisual.new()
	var legacy := unit(1,"rifle",0,Vector2.ZERO)
	var shooter := unit(2,RifleVisual.ASSAULT,0,Vector2.ZERO)
	shooter.merge({"attack_target_id":5,"locked_target_id":5,"attack_interval":0.54,"attack_rate":0.5})
	var runner := unit(3,RifleVisual.ASSAULT,0,Vector2(0.1125,1))
	runner.prev = Vector2(0,1)
	runner.attack_frame_dt = 0.1
	var guard := unit(4,RifleVisual.ASSAULT,0,Vector2(0,-1))
	var enemy := unit(5,RifleVisual.ASSAULT,1,Vector2(3,3))
	var live := [legacy,shooter,runner,guard,enemy]
	var before := snapshots(live)
	visual.observe(live)
	visual.prepare_events(before,live)
	var shot := {"type":"attack","kind":RifleVisual.ASSAULT,"team":0,"source_id":1,"from":shooter.pos,"to":enemy.pos}
	visual.event(shot,before,live,true)
	check(visual.poses[1].state=="idle", "A matching ID cannot cross weapon owners")
	shot.source_id = shooter.id
	visual.event(shot,before,live,true)
	visual.observe(live)
	check(visual.poses[2].state=="fire" and visual.poses[2].direction==1, "Only the shooter aims southeast")
	check(visual.poses[3].state=="move" and visual.poses[4].state=="idle", "Squad members animate independently")
	check(is_equal_approx(visual.poses[3].rate,0.5), "March cadence follows distance")
	visual.update(0.8)
	visual.observe(live)
	check(visual.poses[2].state=="fire" and visual.poses[2].rate==0.5, "Injured shooter keeps aiming between bursts")
	shot.erase("source_id")
	visual.event(shot,before,live,true)
	check(visual.poses[1].state=="idle" and visual.poses[2].fire_at==visual.clock, "Legacy positional event respects unit kind")
	var death := {"type":"death","id":enemy.id,"pos":enemy.pos,"team":1}
	visual.event(death,before,live,false)
	check(visual.corpses.is_empty(), "Unrevealed assault stays hidden")
	visual.event(death,before,live,true)
	check(visual.corpses.size()==1 and visual.corpses[0].kind==RifleVisual.ASSAULT and visual.corpses[0].impulse==enemy.pos.normalized(), "Assault death keeps its own atlas and impact")
	check(snapshots(live)==before, "Presentation leaves squad data intact")
	visual.update(1.5)
	check(visual.corpses.is_empty(), "Assault death expires")
