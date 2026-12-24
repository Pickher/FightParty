extends SceneTree
## Headless presentation checks using hand-authored unit snapshots.
const Layer = preload("res://scripts/visuals/summon_models.gd")

class Picture:
	var sim := {"rules":{"tick_rate":20},"tick":0,"by_id":{},"projectiles":[],"finished":false,
			"catalog":JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units}
	var area := Rect2(0,0,32,32)
	var hidden := 0
	func _camera_rect() -> Rect2: return area
	func _hidden_team(_team: int) -> bool: return false
	func _unit_visible(unit: Dictionary) -> bool: return unit.id != hidden
	func pixels(d: float) -> float: return 20.*d
	func point(p: Vector2) -> Vector2: return p*20.

var view := Picture.new()
var layer := Layer.new()
var problems := 0

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: ",message)
		problems += 1

func _frame(tick: int, events := [], dt := .05, previous: Dictionary = {}) -> void:
	view.sim.tick = tick
	var units: Array = view.sim.by_id.values()
	var before := view.sim.duplicate(true)
	var original := events.duplicate(true)
	layer.observe(events,view,previous)
	layer.sync(units,view,view,dt,1.)
	_check(view.sim == before and units == before.by_id.values() and events == original,
			"Rendering must preserve the simulation and its input snapshots")

func _attack(source: int, target: int, mode: String, time: float, id := 0, strike := 0) -> Dictionary:
	var unit: Dictionary = view.sim.by_id[source]
	return {"type":"attack","time":time,"mode":mode,"kind":unit.kind,"team":unit.team,
			"source_id":source,"target_id":target,"from":unit.pos,"to":view.sim.by_id[target].pos,
			"projectile":mode!="infested_gauss_rifle","projectile_id":id if id else 100+source,
			"strike":strike,"splash":0.}

func _flight(event: Dictionary, impact: float) -> Dictionary:
	var projectile := {"id":event.projectile_id,"source_id":event.source_id,"target_id":event.target_id,
			"kind":event.kind,"team":event.team,"strike":event.strike,"launch_time":event.time,
			"impact_time":impact,"origin":event.from,"pos":event.from,"goal":event.to}
	view.sim.projectiles.append(projectile)
	return projectile

func _impact(event: Dictionary, time: float) -> Dictionary:
	return {"type":"attack_hit","source_id":event.source_id,"id":event.target_id,
			"kind":event.kind,"mode":event.mode,"team":event.team,"strike":event.strike,"time":time}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	layer.scene = Node3D.new()
	root.add_child(layer.scene)
	_poses()
	_limits()
	layer.reset()
	_ordnance()
	layer.reset()
	await process_frame
	print("Summon model checks: ",problems," problems")
	quit(0 if problems == 0 else 1)

func _ordnance() -> void:
	var units: Dictionary = view.sim.by_id
	units.clear()
	units[1] = {"id":1,"kind":"interceptor","team":1,"born":1,"pos":Vector2(14,8),
			"prev":Vector2(14,8),"strafe_heading":Vector2.LEFT}
	units[2] = {"id":2,"kind":"infested_terran","team":0,"born":1,"pos":Vector2(8,8),
			"prev":Vector2(8,8),"attack_target_id":1,"weapon_index":1,"expires_tick":421}
	_frame(10)
	var ground_shot := _attack(2,1,"infested_acid_spines",.55,201)
	var native := _flight(ground_shot,.75)
	_frame(11,[ground_shot])
	_check(not layer.owns_effect(ground_shot) and not layer.owns_projectile(native),
			"Non-interceptors retain their existing attack renderer")
	view.sim.projectiles.clear()
	var blocked := _attack(1,2,"pulse_cannons",2.45,202)
	native = _flight(blocked,2.75)
	_frame(49,[blocked])
	_check(layer.owns_effect(blocked) and layer.owns_projectile(native) and not layer.shots[202].hit,
			"A pulse replaces the generic shot without an early impact")
	view.sim.projectiles.clear()
	_frame(50,[{"type":"point_defense_intercept","projectile_id":202,"projectile_kind":blocked.kind}])
	_check(not layer.shots.has(202),"Intercepted pulse leaves no impact at its former target")
	var lost := _attack(1,2,"pulse_cannons",5.4,204)
	_flight(lost,5.7)
	_frame(108,[lost])
	_check(layer.shots.has(204),"Visible target at launch")
	view.hidden = 2
	_frame(109)
	_check(not layer.shots.has(204),"No tracking FX disclose a hidden target")
	view.hidden = 0
	view.sim.projectiles.clear()

	# Two distinct launch positions and strike indices during one moving pass.
	units[1].pos = Vector2(10,8)
	units[1].prev = Vector2(10.525,8)
	var left := _attack(1,2,"pulse_cannons",5.7,205)
	_flight(left,5.8)
	_frame(114,[left])
	_check(layer.shots.has(205) and layer.shots[205].index == 0,"First pulse on the pass")
	units[1].pos = Vector2(8.95,8)
	units[1].prev = Vector2(9.475,8)
	var right := _attack(1,2,"pulse_cannons",5.8,206,1)
	view.sim.projectiles.clear()
	_flight(right,5.8475)
	_frame(116,[right,_impact(left,5.8)])
	_check(layer.shots.has(205) and layer.shots[205].hit and layer.shots.has(206) and
			layer.shots[206].index == 1 and not layer.shots[206].hit and
			not layer.shots[205].origin.is_equal_approx(layer.shots[206].origin),
			"Second cannon fires independently while the first pulse impacts")
	view.sim.projectiles.clear()
	var previous := units.duplicate(true)
	units.erase(1)
	_frame(117,[_impact(right,5.8475),{"type":"death","id":1,"team":1,"pos":previous[1].pos}],.05,previous)
	_check(layer._remains.has(1) and not layer.has_model(1),"Falling interceptor leaves the live batch")
	_frame(128)
	_check(not layer._remains.has(1),"Wreck clears after half a second")
	layer.reset()
	_check(layer._remains.is_empty() and layer.shots.is_empty() and not layer.active(),"Reset clears summon FX")

func _limits() -> void:
	var units: Dictionary = view.sim.by_id
	for kind in Layer.LIMIT:
		units.clear()
		var limit: int = Layer.LIMIT[kind]
		for id in range(1,limit+2):
			units[id] = {"id":id,"kind":kind,"team":0,"born":1,
					"pos":Vector2(8,8),"prev":Vector2(8,8)}
		_frame(50)
		_check(layer.entries.size() == limit and not layer.has_model(limit+1),
				"Leave excess units to the fallback renderer")
		units.erase(1)
		_frame(51)
		_check(layer.has_model(limit+1),"Reuse a freed instance slot")
		units.clear()
		_frame(52)
		_check(not layer.active(),"Hide the batch when all units are gone")

func _poses() -> void:
	var units: Dictionary = view.sim.by_id
	units[1] = {"id":1,"kind":"interceptor","team":1,"born":1,"pos":Vector2(10,10),
			"prev":Vector2(10,9.5),"strafe_heading":Vector2.RIGHT}
	units[2] = {"id":2,"kind":"infested_terran","team":0,"born":1,"pos":Vector2(10,8),
			"prev":Vector2(10,8),"attack_target_id":1}
	_frame(40)
	_check(layer.active() and layer.has_model(1) and layer.has_model(2),"Both summons visible")
	if problems: return
	_check(is_zero_approx(layer.entries[1].heading),"Strafe heading overrides motion and team")
	_check(is_equal_approx(layer.entries[2].heading,PI/2.),"Stationary trooper faces its target")
	view.hidden = 1
	_frame(41)
	_check(not layer.has_model(1) and layer.has_model(2),"Hide only the unseen unit")
	view.hidden = 0
	view.area.position = Vector2(100,100)
	_frame(42)
	_check(not layer.active(),"Cull both summons outside the camera")
	view.area.position = Vector2.ZERO
	_frame(43)
	_check(layer.has_model(1) and layer.has_model(2),"Both summons return on camera re-entry")
	_frame(44,[_attack(1,2,"pulse_cannons",2.16),_attack(2,1,"infested_acid_spines",2.19)])
	if not layer.entries.has(1) or not layer.entries.has(2):
		_check(false,"Missing entries after the attack")
		return
	_check(layer.entries[1].fire == 2.16 and layer.entries[2].fire == 2.19,
			"Both attack poses use their individual event times")
	var frozen := layer.entries.duplicate(true)
	_frame(44,[],0.)
	_check(layer.entries == frozen,"Paused frame preserves both poses")
	_check(layer.entries[2].acid,"Anti-air fire lights the spines")
	units[3] = {"id":3,"kind":"infested_terran","team":1,"born":1,
			"pos":Vector2(10,12),"prev":Vector2(10,12)}
	_frame(45,[_attack(2,3,"infested_gauss_rifle",2.24,103)])
	_check(not layer.entries[2].acid and layer.entries[2].fire == 2.24,
			"Ground fire switches from spines to rifle recoil")
	units.erase(1)
	units.erase(3)
	_frame(46)
	_check(not layer.has_model(1) and layer.has_model(2),"Remove a dead interceptor")
	layer.reset()
	_check(not layer.active() and layer.entries.is_empty(),"Reset clears models and state")
	units[2] = {"id":2,"kind":"interceptor","team":0,"born":1,"pos":Vector2(8,8),
			"prev":Vector2(8,8),"strafe_heading":Vector2.RIGHT}
	_frame(1)
	_check(layer.has_model(2) and layer.entries[2].fire == -INF and is_zero_approx(layer.entries[2].heading),
			"Reused ID inherits neither the last attack nor the previous heading")
