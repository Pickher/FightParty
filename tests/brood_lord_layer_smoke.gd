extends SceneTree
## Presentation only. All positions, contact times and summons are supplied by hand.
const Layer = preload("res://scripts/visuals/brood_lord_layer.gd")
const ORIGIN := Vector2(7, 8)
const GOAL := Vector2(13, 8)
const MODE := "broodling_strike"
const WEAPON := {"id":MODE, "attack_duration":0.3, "hit_count":2, "windup":0.0,
		"delivery":{"type":"projectile", "flight":"distance", "speed":20.0, "tracking":true}}

class Display:
	var sim := {
		"tick":0, "rules":{"tick_rate":20}, "finished":false, "revealed":true,
		"units":[], "by_id":{}, "projectiles":[], "attack_sequences":[],
		"catalog":{"brood_lord":{"layer":"air", "size":[2.5, 2.5], "attack_modes":[WEAPON]},
				"broodling":{"layer":"ground", "size":[0.5, 0.5]}, "walker":{"layer":"ground"}}
	}
	var area := Rect2(0, 0, 40, 24)
	func _hidden_team(team: int) -> bool:
		return team != 0 and not sim.revealed
	func _unit_visible(unit: Dictionary, _require_revealed: bool = true) -> bool:
		return not _hidden_team(unit.team)
	func _camera_rect() -> Rect2:
		return area
	func point(p: Vector2) -> Vector2:
		return (p - area.position) * 20.0
	func pixels(distance: float) -> float:
		return distance * 20.0


var layer := Layer.new()
var display := Display.new()
var lord := {"id":1, "kind":"brood_lord", "team":0, "pos":ORIGIN, "prev":ORIGIN,
		"hp":225, "ammo_count":2, "attack_phase":"idle", "locked_target_id":2, "attack_target_id":2,
		"skill_states":{"ammo_reserve":{"ammo_count":2, "next_ammo_at":-1.0}}}
var target := {"id":2, "kind":"walker", "team":1, "pos":GOAL, "prev":GOAL, "hp":100}
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> bool:
	if not ok:
		printerr("FAIL: ", label)
		failures += 1
	return ok


func _frame(tick: int, events: Array = [], before: Dictionary = {}) -> void:
	var dt := minf(float(tick - display.sim.tick) / 20.0, 0.1)
	display.sim.tick = tick
	var clock := float(tick) / 20.0
	layer.observe(events, before, display, clock)
	layer.sync(display, display, dt, clock, 1.0)


func _launch(tick: int, id: int, strike: int, left: int) -> Dictionary:
	var before := {1:lord.duplicate(true)}
	var time := float(tick) / 20.0
	lord.ammo_count = left
	lord.skill_states.ammo_reserve = {"ammo_count":left, "next_ammo_at":time + 1.5}
	var native := {"id":id, "source_id":1, "kind":"brood_lord", "target_id":target.id, "team":0,
			"origin":ORIGIN, "pos":ORIGIN, "goal":GOAL, "launch_time":time, "impact_time":time + 0.3,
			"strike":strike, "weapon":WEAPON}
	display.sim.projectiles.append(native)
	var event := {"type":"attack", "source_id":1, "target_id":target.id, "kind":"brood_lord", "team":0,
			"mode":MODE, "strike":strike, "time":time, "from":ORIGIN, "to":GOAL,
			"projectile":true, "projectile_id":id}
	var original := event.duplicate(true)
	_frame(tick, [event], before)
	_check(event == original and layer.owns_projectile(native), "Claim the native projectile without editing the event")
	for shot in layer.shots.values():
		if shot.projectile_id == id:
			return shot
	return {}


func _volley() -> void:
	var actor = layer.entries[1].actor
	var pair: Array = actor._clutches.duplicate()
	var first := _launch(3, 10, 0, 1)
	var second := _launch(6, 11, 1, 0)
	if not _check(first.get("flight") != null and second.get("flight") != null, "Two launches by 0.30 s"):
		return
	_check(first.side != second.side and actor.reserve_count() == 0, "A volley spends opposite reserves")
	var insect = first.flight.larva
	_check(insect == pair[first.side] and second.flight.larva == pair[second.side], "Transfer each actual reserve")
	var pose: Transform3D = insect.global_transform
	layer.sync(display, display, 0.0, 0.3, 1.0)
	_check(insect.global_transform.is_equal_approx(pose), "Pause holds the airborne pose")
	display.sim.projectiles.pop_back()
	_frame(7, [{"type":"point_defense_intercept", "projectile_id":11, "projectile_kind":"brood_lord"}])
	_check(layer.shots.size() == 1 and first.flight.visible, "Only the intercepted flight is removed")

	# A new summon appears in units one snapshot before by_id contains it.
	var feet := GOAL + Vector2(0.7, 0)
	var child := {"id":3, "kind":"broodling", "team":0, "born":9, "owner_id":1, "summoned":true,
			"hp":20, "pos":feet, "prev":feet, "expires_tick":81, "locked_target_id":2}
	display.sim.projectiles.clear()
	display.sim.units.append(child)
	display.sim.units.erase(target)
	display.sim.by_id.erase(2)
	_frame(9, [{"type":"attack_hit", "kind":"brood_lord", "source_id":1, "team":0,
			"id":2, "mode":MODE, "strike":0, "time":0.45, "amount":26},
			{"type":"death", "kind":"walker", "id":2, "team":1, "pos":GOAL}], {2:target})
	display.sim.by_id[3] = child
	_frame(10)
	var landing: Vector3 = insect.position
	_check(first.flight.splash.position.is_equal_approx(Vector3(GOAL.x, 0, GOAL.y))
			and landing.x > GOAL.x and landing.x < feet.x, "Rebound from the victim toward the summon")
	layer.sync(display, display, 0.0, 0.5, 1.0)
	_check(insect.position.is_equal_approx(landing), "Holding the opening frame keeps one landing pose")
	_frame(13)
	_check(layer.has_model(3) and layer.ground.size() == 1, "Killing blow still hands off one summon")
	if _check(is_instance_valid(insect) and insect.is_visible_in_tree(), "Original insect survives target death"):
		var center: Vector3 = insect.global_position
		_check(Vector2(center.x, center.z).distance_to(display.point(feet)) < 0.1, "Follow the real summon position")
	display.sim.units.erase(child)
	display.sim.by_id.erase(3)
	_frame(14, [{"type":"death", "kind":"broodling", "id":3, "team":0, "pos":feet}], {3:child})
	# Drain queued frees while the flight's impact burst is still active.
	await process_frame
	_frame(15)
	_check(not layer.has_model(3) and layer.ground.is_empty(), "A lingering impact cannot resurrect a fallen summon")
	_check(layer.deaths.has(3) and layer.deaths[3].kind == Layer.Death.BURST
			and is_instance_valid(insect) and insect.get_parent() == layer.deaths[3].node,
			"The same insect passes from the volley to its final burst")


func _reenter() -> void:
	display.area.position = Vector2(100, 0)
	_frame(18)
	_check(not layer.has_model(1), "Cull offscreen lord")
	display.area.position = Vector2.ZERO
	_frame(21)
	var actor = layer.entries[1].actor
	_check(actor.reserve_count() == 0 and is_equal_approx(actor.hatch_progress(), 0.5),
			"Reentry restores an empty reserve halfway through one hatch")


func _single() -> void:
	target.id = 4
	display.sim.units.append(target)
	display.sim.by_id[4] = target
	lord.locked_target_id = 4
	lord.attack_target_id = 4
	var actor = layer.entries[1].actor
	_frame(35)
	_check(actor.reserve_count() == 0, "No early hatch after a skipped frame")
	var hatch = actor._clutches[actor.hatching_side()]
	var shot := _launch(36, 12, 0, 0)
	if not _check(shot.get("flight") != null, "Single release at 1.80 s"):
		return
	_check(shot.flight.larva == hatch and actor.reserve_count() == 0, "Release only the newborn")
	display.sim.units.erase(target)
	display.sim.by_id.erase(4)
	_frame(37, [{"type":"death", "kind":"walker", "id":4, "team":1, "pos":GOAL}], {4:target})
	_check(not shot.flight.visible and layer.owns_projectile(display.sim.projectiles.front()),
			"Hide the cancelled flight without exposing the native projectile")
	display.sim.projectiles.clear()
	_frame(55)
	_check(layer.shots.is_empty() and layer.ground.is_empty(), "A lost target leaves no summon")


func _detached() -> void:
	# The launcher can fall before its last projectile reaches the target.
	display.sim.units.append(target)
	display.sim.by_id[4] = target
	var shot := _launch(66, 13, 0, 0)
	display.sim.units.erase(lord)
	_frame(67, [{"type":"death", "id":1, "team":0, "pos":ORIGIN}], {1:lord})
	_check(not layer.has_model(1) and layer.entries[1].dead and shot.flight.visible,
			"A falling lord leaves the detached insect flying")
	display.sim.projectiles.clear()
	var child := {"id":5, "kind":"broodling", "team":0, "born":72, "owner_id":1,
			"pos":GOAL, "prev":GOAL, "expires_tick":144}
	display.sim.units.append(child)
	_frame(72, [{"type":"attack_hit", "kind":"brood_lord", "source_id":1,
			"team":0, "mode":MODE, "id":4, "time":3.6, "strike":0}])
	_frame(76)
	_frame(77, [{"type":"attack_hit", "kind":"ghost", "id":5, "team":1},
			{"type":"attack", "kind":"broodling", "source_id":5, "time":3.85}])
	_check(layer.has_model(5) and layer.ground[5].larva == shot.flight.larva
			and layer.ground[5].bite == 3.85 and layer.ground[5].hurt == 3.85,
			"The summon receives its own bite and damage events after the lord dies")


func _endings() -> void:
	layer.reset()
	display.sim.units.clear()
	display.sim.by_id.clear()
	for id in range(6, 10):
		var pos := GOAL + Vector2(0, id - 6)
		var child := {"kind":"broodling", "id":id, "team":0, "pos":pos, "prev":pos,
				"expires_tick":91 if id == 9 else 150}
		display.sim.units.append(child)
		display.sim.by_id[id] = child
	_frame(89)
	_frame(90, [{"type":"attack_hit", "kind":"hellbat", "team":1, "id":8, "amount":1}])
	_check(layer.deaths.is_empty(), "A nonlethal flame hit does not kill the model")
	display.sim.units.clear()
	display.sim.by_id.clear()
	var events := [
		{"type":"attack_hit", "kind":"hellbat", "team":1, "id":6, "amount":22},
		{"type":"attack_hit", "kind":"hellbat_mech", "team":1, "id":7, "amount":24, "time":4.55},
		{"type":"attack_hit", "kind":"rifle", "team":1, "id":8, "amount":21},
		{"type":"death", "id":6, "team":0, "pos":GOAL},
		{"type":"death", "id":7, "team":0, "pos":GOAL + Vector2.DOWN},
		{"type":"death", "id":8, "team":0, "pos":GOAL + Vector2.DOWN * 2},
		{"type":"expired", "id":9}]
	var original := events.duplicate(true)
	_frame(91, events)
	_check(events == original and layer.ground.is_empty() and layer.active(), "Only death visuals remain")
	var expected := {6:Layer.Death.BURN, 7:Layer.Death.BURN, 8:Layer.Death.BURST, 9:Layer.Death.WITHER}
	for id in expected:
		_check(layer.deaths.get(id, {}).get("kind") == expected[id], "Independent death cause for %d" % id)
	_frame(160)
	_check(not layer.active() and layer.deaths.is_empty(), "Reclaim all three endings")


func _run() -> void:
	layer.scene = Node3D.new()
	root.add_child(layer.scene)
	layer.load_model()
	display.sim.units = [lord, target]
	display.sim.by_id = {1:lord, 2:target}
	_frame(1)
	if _check(layer.has_model(1), "Create the brood lord"):
		await _volley()
		_reenter()
		_single()
		_detached()
		_endings()
	layer.reset()
	_check(layer.entries.is_empty() and layer.shots.is_empty() and layer.ground.is_empty(), "Reset presentation")
	layer.scene.free()
	print("Brood lord layer failures: ", failures)
	quit(1 if failures else 0)
