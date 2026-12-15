## Presentation only. Feed hand-authored snapshots and events to the tower layer.
extends SceneTree

const Layer = preload("res://scripts/visuals/zerg_tower_layer.gd")
const KIND := "zerg_tower_cluster"
const SITE := Vector2(10, 10)
const SPINE := "spine_battery"
const SPORE := "spore_battery"


class Display:
	var sim := {
		"tick":0, "rules":{"tick_rate":20}, "revealed":false, "finished":false,
		"by_id":{}, "projectiles":[], "units":[],
		"catalog":{KIND:{"size":[2.5, 2.5], "attack_modes":[
			{"id":SPINE, "delivery":{"speed":20}}, {"id":SPORE, "delivery":{"speed":20}}]},
			"walker":{"layer":"ground"}, "flyer":{"layer":"air"}}
	}
	func _hidden_team(team: int) -> bool:
		return team != 0 and not sim.revealed
	func _unit_visible(unit: Dictionary, require_revealed: bool = true) -> bool:
		return not require_revealed or not _hidden_team(unit.team)
	func _camera_rect() -> Rect2:
		return Rect2(0, 0, 40, 24)
	func point(p: Vector2) -> Vector2:
		return p*20.0
	func pixels(distance: float) -> float:
		return distance*20.0


var layer := Layer.new()
var display := Display.new()
var tower := {"id":1, "kind":KIND, "team":0, "pos":SITE, "prev":SITE, "hp":2400, "tower_level":1,
		"skill_states":{"independent_weapons":{"mounts":[]}}}
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> bool:
	if not ok:
		printerr("FAIL: ", label)
		failures += 1
	return ok


func _frame(events: Array = [], before: Dictionary = {}) -> void:
	display.sim.tick += 1
	layer.observe(events, before, display)
	layer.sync(display.sim.units, display, display, 0.05, 1.0)


func _single_launch() -> void:
	# Three spines share a lock, but only the right one starts a new attack.
	var mounts: Array = tower.skill_states.independent_weapons.mounts
	for i in [0, 2, 3]:
		mounts[i].locked_target_id = 3
		mounts[i].attack_target_id = 3
	var before := {1:tower.duplicate(true)}
	mounts[3].attack_serial += 1
	var start := float(display.sim.tick)/20.0
	var goal: Vector2 = display.sim.by_id[3].pos
	var event := {"type":"attack", "kind":KIND, "mode":SPINE, "team":0, "source_id":1,
			"target_id":3, "time":start+0.04, "projectile":true, "projectile_id":99,
			"from":SITE, "to":goal}
	display.sim.tick += 1
	layer.observe([event], before, display)
	layer.sync(display.sim.units, display, display, 0.025, 0.5)
	_check(layer.shots[99].slot == 3 and layer.shots[99].bolt == null, "Wait for the right spine's launch time")
	layer.sync(display.sim.units, display, display, 0.025, 1.0)
	var bolt = layer.shots[99].bolt
	_check(is_equal_approx(bolt.age, 0.01), "Flight uses the interpolated clock exactly once")
	for _i in 8:
		_frame()
	_check(not layer.shots.has(99) and not bolt.visible, "No impact without a hit event")


func _volley() -> void:
	var before := {1:tower.duplicate(true)}
	var events := []
	var start := float(display.sim.tick)/20.0
	for slot in 5:
		var air := slot == 1 or slot == 4
		var mode := SPORE if air else SPINE
		var target := 4 if air else 3
		var goal: Vector2 = display.sim.by_id[target].pos
		var mount: Dictionary = tower.skill_states.independent_weapons.mounts[slot]
		mount.merge({"attack_serial":mount.attack_serial+1, "locked_target_id":target, "attack_target_id":target}, true)
		events.append({"type":"attack", "kind":KIND, "mode":mode, "team":0, "source_id":1,
				"target_id":target, "time":start, "strike":0, "projectile":true, "projectile_id":100+slot,
				"from":SITE, "to":goal})
		display.sim.projectiles.append({"id":100+slot, "kind":KIND, "source_id":1, "team":0, "strike":0,
				"target_id":target, "origin":SITE, "goal":goal, "launch_time":start, "impact_time":start+0.3,
				"weapon":{"id":mode, "delivery":{"speed":20, "tracking":true}}})
	var original := events.duplicate(true)
	_frame(events, before)
	_check(events == original, "Reading events leaves the caller's data intact")
	if not _check(layer.shots.size() == 5, "Five simultaneous shots survive the same timestamp"):
		return
	for p in display.sim.projectiles:
		_check(layer.owns_projectile(p) and layer.shots[p.id].slot == p.id-100, "Correct slot for %d" % p.id)
	var bolt: Node3D = layer.shots[102].bolt
	var pose := bolt.global_transform
	layer.sync(display.sim.units, display, display, 0.0, 1.0)
	_check(bolt.global_transform.is_equal_approx(pose), "Pause freezes flight")
	display.sim.projectiles.remove_at(2)
	_frame([{"type":"point_defense_intercept", "team":1, "source_id":9, "projectile_kind":KIND,
			"projectile_id":102, "from":SITE+Vector2(1, -1), "to":SITE+Vector2(1, 0)}])
	_check(not bolt.visible and not layer.shots.has(102) and layer.shots.size() == 4, "Only one shot intercepted")
	display.sim.by_id.erase(1)
	display.sim.units.clear()
	_frame([{"type":"structure_destroyed", "id":1, "kind":KIND, "pos":SITE, "team":0}], {1:tower})
	_check(not layer.has_model(1) and layer.shots.size() == 4, "Wreck keeps shots but releases the live tower")
	_frame()
	_frame()
	events.clear()
	for p in display.sim.projectiles:
		events.append({"type":"attack_hit", "team":0, "kind":KIND, "source_id":1, "id":p.target_id,
				"mode":p.weapon.id, "time":p.impact_time, "strike":0, "amount":15})
	display.sim.projectiles.clear()
	_frame(events)
	for id in [100, 101, 103, 104]:
		_check(layer.shots.has(id) and layer.shots[id].hit, "One contact per surviving shot %d" % id)


func _run() -> void:
	layer.scene = Node3D.new()
	root.add_child(layer.scene)
	layer.load_model()
	var hidden := tower.duplicate(true)
	hidden.id = 2
	hidden.team = 1
	display.sim.units = [tower, hidden]
	display.sim.by_id = {1:tower, 2:hidden}
	var actor: Node3D
	for level in range(1, 5):
		tower.tower_level = level
		var slots: Array = tower.skill_states.independent_weapons.mounts
		while slots.size() < [0, 1, 2, 4, 5][level]:
			slots.append({"attack_serial":0, "locked_target_id":0, "attack_target_id":0,
					"group_index":1 if slots.size() in [1, 4] else 0})
		# Purchases change tower_level between ticks with no corresponding event.
		for _i in 20:
			_frame()
		if not _check(layer.has_model(1) and not layer.has_model(2), "Only revealed towers get a model"):
			break
		if level == 1:
			actor = layer.entries[1].actor
		_check(layer.entries[1].actor == actor and layer.entries[1].actor.level == level, "Upgrade reuses the tower")
	if failures == 0:
		display.sim.revealed = true
		display.sim.units = [tower]
		for id in [3, 4]:
			var pos := SITE + (Vector2(6, 0) if id == 3 else Vector2(0, -6))
			display.sim.by_id[id] = {"id":id, "team":1, "kind":"walker" if id == 3 else "flyer",
					"hp":500, "pos":pos, "prev":pos}
		_single_launch()
		_volley()
		for _i in 54:
			_frame()
		_check(layer.entries.is_empty() and layer.shots.is_empty(), "Wreck and projectile cleanup")
	layer.reset()
	layer.scene.free()
	print("Zerg tower layer failures: ", failures)
	quit(1 if failures else 0)
