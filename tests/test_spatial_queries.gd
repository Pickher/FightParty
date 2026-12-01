## 空间优化对照：保留旧分离算式/候选顺序，关闭新粗桶排除作为索敌参考。
## godot --headless --path . --script res://tests/test_spatial_queries.gd
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
var failures := 0
var checks := 0

class ErrorCounter extends Logger:
	var count := 0
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:count+=1
	func _log_message(_message: String, _error: bool) -> void:pass

class ReferenceSim:
	extends "res://scripts/battle_sim.gd"
	var old_fine: Dictionary = {}
	func _build_buckets() -> void:
		super._build_buckets()
		old_fine.clear()
		for unit in units:
			var key := Vector2i(floori(unit.pos.x/FINE),floori(unit.pos.y/FINE))
			if not old_fine.has(key):old_fine[key]=[]
			old_fine[key].append(unit)
	func _team_query_is_empty(_pos: Vector2, _radius: float, _team: int) -> bool:
		return false
	func _old_neighbors(pos: Vector2, radius: float) -> Array:
		var found: Array = []
		var fx := floori(pos.x/FINE)
		var fy := floori(pos.y/FINE)
		var cells := ceili(radius/FINE)
		for x in range(fx-cells,fx+cells+1):
			for y in range(fy-cells,fy+cells+1):
				var bucket = old_fine.get(Vector2i(x,y))
				if bucket==null:continue
				for unit in bucket:
					if pos.distance_squared_to(unit.pos)<=radius*radius:found.append(unit)
		return found
	# a497333 的混层细桶分离实现。保持原运算顺序，不能用近似比较掩盖舍入变化。
	func _separation(unit: Dictionary) -> Vector2:
		var separation := Vector2.ZERO
		for other in _old_neighbors(unit.pos,body_radius(unit)+max_body_radius):
			if other.id==unit.id or catalog[other.kind].get("layer","ground")!=catalog[unit.kind].get("layer","ground"):continue
			if str(catalog[unit.kind].get("layer","ground"))=="ground":
				var massive := has_tag(unit,"massive")
				var other_massive := has_tag(other,"massive")
				var other_fixed := is_structure(other)
				if GroundContact.passes_under(unit.kind,massive,is_structure(unit),other.kind,other_massive,other_fixed):continue
				if massive and not other_massive and not other_fixed and unit.kind!="colossus":continue
			var offset: Vector2=unit.pos-other.pos
			var contact: float=body_radius(unit)+body_radius(other)
			var distance: float=offset.length()
			if distance>=contact:continue
			var direction := Vector2(0,1 if int(unit.id)>int(other.id) else -1) if distance<0.00001 else offset/distance
			separation+=direction*(contact-distance)/contact
		return separation

class CountedSim:
	extends "res://scripts/battle_sim.gd"
	var ring_queries := 0
	func _ring_cells(area: Dictionary, ring: int) -> Array:
		ring_queries+=1
		return super._ring_cells(area,ring)

func check(ok: bool, message: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL: "+message)

func _initialize() -> void:
	var errors=ErrorCounter.new()
	OS.add_logger(errors)
	_dense_separation()
	_query_edges_and_order()
	_engage_cache_timing()
	_empty_regions()
	_tick_equivalence()
	failures+=errors.count
	print("Spatial queries %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)

func pair() -> Array:
	var options := {"structures":false,"first_wave_seconds":1000000.0}
	return [Sim.new(77,options),ReferenceSim.new(77,options)]

func add(sims: Array, team: int, kind: String, position: Vector2) -> void:
	for sim in sims:sim.spawn_unit(team,kind,position)

func build(sims: Array) -> void:
	for sim in sims:sim._build_buckets()

func _dense_separation() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed=63719
	var kinds := ["rifle","viking","colossus","ultralisk","carrier","treasury","thor","ghost","mortar","baneling"]
	for trial in range(6):
		var sims := pair()
		for i in range(80):
			var point := Vector2(rng.randf_range(-4,4),rng.randf_range(-4,4))
			if i%9==0:point=Vector2.ZERO
			elif i%9==1:point=Vector2(2.0+0.000001*(1 if i%2 else -1),-2.0)
			add(sims,i%2,kinds[i%kinds.size()],point)
			for sim in sims:
				if i%11==0:sim.units[-1].hp=0.0
		if trial%2==1:
			for sim in sims:sim.units.reverse()
		build(sims)
		for i in range(sims[0].units.size()):
			var actual: Vector2=sims[0]._separation(sims[0].units[i])
			var expected: Vector2=sims[1]._separation(sims[1].units[i])
			check(var_to_bytes(actual)==var_to_bytes(expected),"dense separation stays bit-exact, trial %d unit %d" % [trial,i])
	# 接触边界、完全重叠及零向量分支两侧；混入空军和巨像/建筑组合。
	for gap in [0.0,0.000009,0.000011,0.999999,1.0,1.000001,2.0]:
		var sims := pair()
		for kind in kinds:
			add(sims,0,kind,Vector2(2,2))
			add(sims,1,kind,Vector2(2+gap,2))
		build(sims)
		for i in range(sims[0].units.size()):
			check(var_to_bytes(sims[0]._separation(sims[0].units[i]))==var_to_bytes(sims[1]._separation(sims[1].units[i])),"contact boundary separation stays bit-exact at gap %s" % gap)

func _compare_queries(sims: Array, label: String) -> void:
	for i in range(sims[0].units.size()):
		var unit: Dictionary=sims[0].units[i]
		var reference: Dictionary=sims[1].units[i]
		unit.locked_target_id=0
		reference.locked_target_id=0
		check(sims[0]._target(unit).get("id",0)==sims[1]._target(reference).get("id",0),label+": target")
		unit.erase("engage_id")
		reference.erase("engage_id")
		check(sims[0].engage_target(unit).get("id",0)==sims[1].engage_target(reference).get("id",0),label+": engage")
		for radius in [0.0,4.0,30.0,40.0]:
			check(sims[0].nearest_ground_enemy(unit,radius).get("id",0)==sims[1].nearest_ground_enemy(reference,radius).get("id",0),label+": ground")
			var actual: Array=sims[0].nearby_team(unit.pos,radius,1-int(unit.team),int(unit.team)).map(func(u):return u.id)
			var expected: Array=sims[1].nearby_team(reference.pos,radius,1-int(reference.team),int(reference.team)).map(func(u):return u.id)
			check(actual==expected,label+": neighborhood insertion order")

func _query_edges_and_order() -> void:
	var sims := pair()
	var kinds := ["rifle","viking","colossus","ghost","liberator","thor","baneling","battlecruiser"]
	var points := [Vector2(-4,-4),Vector2(0,0),Vector2(4,4),Vector2(4.000001,0),Vector2(95.99999,59),Vector2(96,59),Vector2(98,59),Vector2(100,59),Vector2(100.00001,59),Vector2(126,59),Vector2(180,100)]
	for i in range(64):
		add(sims,i%2,kinds[i%kinds.size()],points[i%points.size()])
		for sim in sims:
			var unit: Dictionary=sim.units[-1]
			if i%13==0:unit.hp=0.0
			if i%11==0:unit.revealed_until_tick=1
			var defense=sim.skill_system.get_component(unit,"defender_zone")
			if defense!=null:
				defense.state.siege_state="deployed"
				sim.skill_system.publish(unit)
	# 低 ID 略远、跨桶等距及真同位目标均保留原环遍历 tie 行为。
	build(sims)
	_compare_queries(sims,"initial boundaries/priority/cloak")
	for sim in sims:
		sim.tick=1
		sim.units.reverse()
	build(sims)
	_compare_queries(sims,"reversed insertion/reveal expired")
	# 锁定目标先于空查询判断，保持原射程检查和锁失效清理。
	var locked_sims := pair()
	add(locked_sims,0,"rifle",Vector2(90,59))
	add(locked_sims,1,"rifle",Vector2(92,59))
	add(locked_sims,1,"rifle",Vector2(91,59))
	build(locked_sims)
	for sim in locked_sims:sim.units[0].locked_target_id=sim.units[1].id
	check(locked_sims[0]._target(locked_sims[0].units[0]).id==locked_sims[1]._target(locked_sims[1].units[0]).id,"valid locked target remains preferred over a closer candidate")
	for sim in locked_sims:sim.units[1].hp=0.0
	check(locked_sims[0]._target(locked_sims[0].units[0]).id==locked_sims[1]._target(locked_sims[1].units[0]).id,"dead lock invalidates before normal target query")

func _engage_cache_timing() -> void:
	var sims := pair()
	add(sims,0,"rifle",Vector2(90,59))
	add(sims,1,"rifle",Vector2(170,59))
	add(sims,1,"rifle",Vector2(175,59))
	for frame in [1,2,10,11,12,13,20,21]:
		for sim in sims:
			sim.tick=frame
			if frame==2:
				sim.units[1].pos=Vector2(95,59)
				sim.units[2].pos=Vector2(108,59)
			elif frame==11:sim.units[1].cloaked=true
			elif frame==12:sim.units[2].hp=0.0
			elif frame==13:sim.units[1].revealed_until_tick=21
		build(sims)
		var actual: int=sims[0].engage_target(sims[0].units[0]).get("id",0)
		var expected: int=sims[1].engage_target(sims[1].units[0]).get("id",0)
		check(actual==expected,"engage cache invalidation/timing unchanged at tick %d" % frame)
		var prescribed := 2 if frame==10 or frame==20 else (3 if frame==11 else 0)
		check(actual==prescribed,"empty cache waits for original ten-tick scan; dead/invisible cache invalidates immediately")

func _empty_regions() -> void:
	var sim=CountedSim.new(1,{"structures":false})
	var unit: Dictionary=sim.spawn_unit(0,"rifle",Vector2(2,2))
	var enemy: Dictionary=sim.spawn_unit(1,"rifle",Vector2(180,100))
	sim._build_buckets()
	unit.locked_target_id=999
	check(sim._target(unit).is_empty() and unit.locked_target_id==0,"distant empty target query still clears stale lock")
	check(sim.engage_target(unit).is_empty() and unit.engage_id==0,"distant empty engage query still caches absence")
	check(sim.nearest_ground_enemy(unit,40).is_empty() and sim.nearby_team(unit.pos,30,1).is_empty(),"distant occupied region cannot supply candidates")
	check(sim.ring_queries==0,"empty occupied-region queries avoid constructing any search rings")
	enemy.pos=Vector2(6,2)
	sim._build_buckets()
	check(sim.nearest_ground_enemy(unit,4).get("id",0)==enemy.id,"inclusive radius/coarse-cell boundary survives bounds rejection")
	check(sim.ring_queries>0,"intersecting occupied region still uses original ring search")
	sim.units.erase(enemy)
	sim._build_buckets()
	check(sim._team_query_is_empty(unit.pos,1000,1),"removing final enemy clears occupied region even when old bounds remain")

func _tick_equivalence() -> void:
	var sims := pair()
	var kinds := ["rifle","viking","colossus","ultralisk","thor","ghost","mortar","baneling","sentry","medic"]
	for team in range(2):
		for i in range(24):
			var point := Vector2(95-float(i/6)*0.8,56.5+float(i%6))
			for sim in sims:sim.spawn_unit(team,kinds[i%kinds.size()],sim.mirror_point(team,point))
	for frame in range(40):
		var actual_events: Array=sims[0].step()
		var reference_events: Array=sims[1].step()
		check(var_to_bytes(actual_events)==var_to_bytes(reference_events),"complete combat events remain bit-exact at tick %d" % frame)
		check(var_to_bytes(sims[0].units)==var_to_bytes(sims[1].units),"complete live unit/skill state remains bit-exact at tick %d" % frame)
		check(var_to_bytes(sims[0].get_snapshot())==var_to_bytes(sims[1].get_snapshot()),"public world snapshot remains bit-exact at tick %d" % frame)
		if failures>0:return
