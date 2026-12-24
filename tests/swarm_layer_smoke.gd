extends SceneTree
## Hand-authored presentation snapshots only. No combat simulation.
const Layer = preload("res://scripts/visuals/swarm_layer.gd")
const GOAL := Vector2(11, 8)

class Display:
	var sim := {
		"tick":0, "rules":{"tick_rate":20}, "finished":false, "revealed":true,
		"units":[], "by_id":{}, "projectiles":[], "self_destruct":{},
		"catalog":JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units
	}
	func _hidden_team(team: int) -> bool:
		return team != 0 and not sim.revealed
	func _unit_visible(unit: Dictionary, _require_revealed: bool = true) -> bool:
		return not _hidden_team(unit.team)
	func _camera_rect() -> Rect2:
		return Rect2(0, 0, 40, 24)
	func point(p: Vector2) -> Vector2:
		return p * 20.0
	func pixels(distance: float) -> float:
		return distance * 20.0


var layer := Layer.new()
var display := Display.new()
var before := {}
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> bool:
	if not ok:
		printerr("FAIL: ", label)
		failures += 1
	return ok


func _spawn(id: int, kind: String, pos: Vector2, team: int = 0) -> void:
	var unit := {"id":id, "kind":kind, "pos":pos, "prev":pos, "team":team, "hp":35,
			"attack_phase":"idle", "attack_phase_left":0.0, "attack_rate":1.0, "attack_target_id":10,
			"locked_target_id":10, "engage_id":10}
	display.sim.by_id[id] = unit
	if kind != "rifle":
		display.sim.units.append(unit)


func _death(id: int) -> Dictionary:
	var unit: Dictionary = display.sim.by_id[id]
	display.sim.units.erase(unit)
	display.sim.by_id.erase(id)
	return {"type":"death", "id":id, "pos":unit.pos, "team":unit.team}


func _frame(tick: int, events: Array = []) -> void:
	var dt := minf(float(tick - display.sim.tick) / 20.0, 0.1)
	display.sim.tick = tick
	var original := events.duplicate(true)
	layer.observe(events, before, display)
	layer.sync(display.sim.units, display, display, dt, 1.0)
	_check(events == original, "Presentation leaves native events unchanged")
	before.clear()
	for unit in display.sim.units:
		if display._unit_visible(unit):
			before[unit.id] = unit.duplicate()


func _movement() -> void:
	for unit in display.sim.units:
		unit.pos += Vector2.RIGHT * (0.28 if unit.kind == "mutalisk" else 0.175)
	_frame(2)
	var distances := {}
	for unit in display.sim.units:
		var entry: Dictionary = layer.entries[unit.id]
		distances[unit.id] = entry.distance
		_check(entry.distance > 0.0 and entry.pos.is_equal_approx(unit.pos), "Follow moving " + unit.kind)
	layer.sync(display.sim.units, display, display, 0.0, 1.0)
	for unit in display.sim.units:
		_check(is_equal_approx(layer.entries[unit.id].distance, distances[unit.id]), "Pause holds travel for " + unit.kind)
		unit.prev = unit.pos


func _ground() -> void:
	var ling: Dictionary = display.sim.by_id[1]
	var counts := [0, 0, 0, 0]
	var last_claw := -1
	ling.attack_serial = 1
	for serial in range(1, 9):
		var variant := Layer._attack_variant(ling.id, serial)
		counts[variant] += 1
		if variant >= 2:
			ling.attack_serial = serial
		else:
			_check(variant != last_claw, "Scythes alternate across intervening bites")
			last_claw = variant
	_check(counts == [3, 3, 1, 1], "Two sequences include both bites and six claw attacks")
	ling.attack_phase = "firing"
	ling.attack_phase_left = 0.1
	_frame(3)
	var choice := Layer._attack_variant(ling.id, ling.attack_serial)
	_check(choice >= 2 and layer.entries[1].side == choice, "Begin the selected bite during windup")
	_check(not is_finite(layer.entries[1].attack_time), "Windup alone does not confirm a contact")
	ling.attack_phase = "idle"
	ling.attack_phase_left = 0.0
	var claw := {"type":"attack", "kind":"zergling", "mode":"claw_strike", "team":0, "time":0.25,
			"source_id":1, "target_id":10, "from":before[1].pos, "to":GOAL, "strike":0,
			"projectile":false, "projectile_id":20}
	_frame(5, [claw, {"type":"attack_hit", "kind":"zergling", "mode":"claw_strike", "team":0,
			"source_id":1, "id":10, "strike":0, "time":0.25, "amount":10.0}])
	_check(layer.owns_effect(claw) and is_equal_approx(layer.entries[1].attack_time, 0.25)
			and layer.entries[1].side == choice and layer.shots.is_empty(),
			"Contact keeps the selected bite and suppresses the tracer")

	# Contact explodes immediately. Being killed creates a delayed native impact next tick.
	var contact := {"type":"area_impact", "kind":"baneling", "team":0, "radius":0.875,
			"from":before[2].pos, "to":before[2].pos}
	var delayed := {"type":"area_cast", "kind":"baneling", "team":0, "radius":0.875,
			"from":before[4].pos, "to":before[4].pos}
	display.sim.self_destruct[2] = true
	_frame(6, [contact, _death(2), _death(4), delayed])
	_check(layer.owns_effect(contact) and not layer.has_model(2) and not layer.has_model(4)
			and layer.bursts.size() == 1, "Only the contact death releases acid immediately")
	delayed = delayed.duplicate()
	delayed.type = "area_impact"
	_frame(7, [delayed, _death(1)])
	_check(layer.owns_effect(delayed) and layer.bursts.size() == 3, "Two acid explosions and one claw death")
	for id in [1, 2, 4]:
		_check(is_finite(layer.entries[id].death_time), "Play ground death for %d" % id)


func _launch(tick: int, id: int) -> void:
	var time := float(tick) / 20.0
	var pos: Vector2 = before[3].pos
	var native := {"id":id, "kind":"mutalisk", "source_id":3, "team":0, "target_id":10,
			"pos":pos, "origin":pos, "goal":GOAL, "strike":0, "launch_time":time,
			"impact_time":time + 0.15, "weapon":display.sim.catalog.mutalisk.attack_modes[0]}
	display.sim.projectiles = [native]
	var event := {"type":"attack", "kind":"mutalisk", "team":0, "mode":"glaive_wurm", "time":time,
			"source_id":3, "target_id":10, "from":pos, "to":GOAL, "strike":0,
			"projectile":true, "projectile_id":id}
	_frame(tick, [event])
	_check(layer.owns_effect(event) and layer.owns_projectile(native) and layer.shots.has(id)
			and is_equal_approx(layer.entries[3].attack_time, time), "Own a single flying glaive")


func _air() -> void:
	_launch(10, 21)
	display.sim.projectiles.clear()
	_frame(11, [{"type":"point_defense_intercept", "projectile_id":21, "projectile_kind":"mutalisk",
			"source_id":13, "team":1, "from":GOAL, "to":GOAL - Vector2(2, 0)}])
	_check(layer.shots.is_empty(), "Intercept removes the glaive before any bounce")
	_launch(15, 23)
	_frame(16, [_death(10)])
	_check(layer.shots[23].lost and layer.shots[23].node == null and layer.shots[23].chain.is_empty(),
			"Losing the target cancels the blade and its contact")
	display.sim.projectiles.clear()
	_frame(19)
	_check(layer.shots.is_empty(), "Cancelled shot relinquishes the native projectile")
	_spawn(10, "rifle", GOAL, 1)
	_launch(32, 22)
	display.sim.projectiles[0].pos = GOAL - Vector2(2, 0)
	_frame(33, [_death(3)])
	_check(_visible_burst("mutalisk_air") and not _visible_burst("mutalisk"),
			"Airborne rupture precedes the ground splash")
	_check(not layer.has_model(3) and is_finite(layer.entries[3].death_time)
			and layer.shots.has(22) and layer.shots[22].chain.is_empty(),
			"A launched glaive survives the flyer without inventing bounces")
	display.sim.projectiles.clear()
	var first := {"type":"chain", "kind":"mutalisk", "team":0, "from":GOAL, "to":GOAL + Vector2.DOWN}
	var second := {"type":"chain", "kind":"mutalisk", "team":0, "from":first.to, "to":GOAL + Vector2.ONE}
	_frame(35, [{"type":"attack_hit", "source_id":3, "id":10, "mode":"glaive_wurm", "strike":0,
			"kind":"mutalisk", "team":0, "amount":12.0, "time":1.75}, first, second])
	if _check(layer.owns_effect(first) and layer.owns_effect(second) and layer.shots.has(22)
			and layer.shots[22].chain.size() == 2, "Two native bounces follow one primary hit"):
		var hops: Array = layer.shots[22].chain
		_check(hops[0].node != null and hops[1].node == null, "Only the first bounce launches on contact")
		_frame(37)
		_check(hops[1].node != null and hops[1].goal == second.to, "Second bounce reaches the last target")
	_frame(34 + ceili(20 * Layer.Mutalisk.FALL_TIME))
	_check(_visible_burst("mutalisk"), "A falling flyer bursts on landing")
	_frame(100)
	_check(not layer.active() and layer.entries.is_empty() and layer.shots.is_empty()
			and layer.bursts.is_empty(), "Reclaim the falling flyer, ground deaths and glaive")


func _visible_burst(kind: String) -> bool:
	for burst in layer.bursts:
		if burst.kind == kind and burst.node != null and burst.node.visible:
			return true
	return false


func _fire() -> void:
	for id in range(14, 18):
		_spawn(id, "zergling", Vector2(id, 6))
	_frame(101)
	_frame(102, [{"type":"attack_hit", "kind":"hellbat", "team":1, "id":16, "amount":8.0}])
	_frame(103, [
		{"type":"attack_hit", "kind":"hellbat", "team":1, "id":14, "amount":20.0},
		{"type":"attack_hit", "kind":"hellbat_mech", "team":1, "id":15, "amount":20.0},
		{"type":"attack_hit", "kind":"rifle", "team":1, "id":16, "amount":20.0},
		{"type":"attack_hit", "kind":"hellbat", "team":1, "id":17, "amount":0.0},
		_death(14), _death(15), _death(16), _death(17)])
	_check(layer.entries[14].burn and layer.entries[15].burn, "Both flame weapons trigger charring")
	_check(not layer.entries[16].burn and not layer.entries[17].burn, "Ignore older or zero-damage flames")
	_check(layer.bursts.size() == 2, "Only the two ordinary deaths burst open")
	_frame(104 + ceili(20 * Layer.Zergling.DEATH_TIME))
	_check(layer.entries.has(14) and not layer.entries.has(16), "Keep only the longer burn deaths")
	_frame(104 + ceili(20 * Layer.Zergling.BURN_TIME))
	_check(layer.entries.is_empty(), "Reclaim burned actors")


func _overseer() -> void:
	_spawn(18, "overseer", Vector2(14, 8), 1)
	var unit: Dictionary = display.sim.by_id[18]
	unit.watch_state = "mobile"
	_frame(200)
	if not _check(layer.has_model(18), "Overseer uses the swarm layer"):
		return
	var entry: Dictionary = layer.entries[18]
	var rig := entry.actor.find_child("Skeleton3D", true, false) as Skeleton3D
	if not _check(rig != null and rig.get_bone_count() == 29, "Overseer has its full rig"):
		return
	var stats: Dictionary = display.sim.catalog.overseer
	var width: float = stats.size[0]
	_check(is_equal_approx(entry.actor.scale.x * Layer.Overseer.REFERENCE_WIDTH, width),
			"Overseer root follows the configured width")
	var tail := rig.find_bone("MEnd")
	var eye := rig.find_bone("LEye")
	var start := rig.get_bone_pose(tail)
	var folded := rig.get_bone_pose_position(eye)
	unit.pos += Vector2.DOWN * .17
	_frame(201)
	_check(entry.turn < 0.0 and entry.moving > 0.0 and not start.is_equal_approx(rig.get_bone_pose(tail)),
			"Moving banks the overseer and swings its tendrils")
	unit.prev = unit.pos
	var span := ceili(stats.skills.detector.morph_seconds * display.sim.rules.tick_rate)
	unit.watch_state = "deploying"
	unit.skill_states = {"detector":{"until_tick":202 + span}}
	var mid := 202 + floori(span * .5)
	_frame(mid)
	var opening: float = entry.focus
	_check(opening > .3 and opening < .7, "Overseer opens over the detector countdown")
	var paused := rig.get_bone_pose(eye)
	_frame(mid)
	_check(paused.is_equal_approx(rig.get_bone_pose(eye)), "Pause holds the eye sacs")
	display.sim.revealed = false
	_frame(mid + 1)
	_check(not layer.has_model(18), "No hidden detector or scan effects")
	display.sim.revealed = true
	_frame(mid + 2)
	entry = layer.entries[18]
	rig = entry.actor.find_child("Skeleton3D", true, false)
	_check(entry.focus > opening and entry.focus < 1.0, "Resume the partial pose on re-entry")
	var opened := 202 + span
	unit.watch_state = "deployed"
	_frame(opened)
	_check(is_equal_approx(entry.focus, 1.) and rig.get_bone_pose_position(eye).x < folded.x - .09,
			"Fully open eyes track the deployed state")
	unit.watch_state = "packing"
	unit.skill_states.detector.until_tick = opened + span
	_frame(opened + floori(span * .5))
	_check(entry.focus > .3 and entry.focus < .7, "Packing retracts the eye sacs")
	unit.watch_state = "mobile"
	_frame(opened + span)
	_check(is_zero_approx(entry.focus), "Mobile detector is folded")
	var death := opened + span + 1
	var height: float = entry.actor.position.y
	_frame(death, [_death(18)])
	_frame(death + 6)
	_check(not layer.has_model(18) and entry.actor.position.y < height and entry.actor._spray.visible,
			"Death ruptures the shell and drops the plates out of the air")
	_frame(death + ceili(20 * Layer.Overseer.DEATH_TIME))
	_check(not layer.active(), "Reclaim the overseer and its debris")


func _run() -> void:
	layer.scene = Node3D.new()
	root.add_child(layer.scene)
	_spawn(1, "zergling", Vector2(10.25, 8))
	_spawn(2, "baneling", Vector2(10.2, 8.3))
	_spawn(3, "mutalisk", Vector2(7.72, 8))
	_spawn(4, "baneling", Vector2(6, 5))
	_spawn(5, "mutalisk", Vector2(12, 6), 1)
	_spawn(10, "rifle", GOAL, 1)
	_spawn(11, "rifle", GOAL + Vector2.DOWN, 1)
	_spawn(12, "rifle", GOAL + Vector2.ONE, 1)
	display.sim.revealed = false
	_frame(1)
	_check(not layer.has_model(5) and not layer.entries.has(5), "Keep hidden enemies out of the layer")
	_death(5)
	display.sim.revealed = true
	if _check(layer.has_model(1) and layer.has_model(2) and layer.has_model(3) and layer.has_model(4),
			"Create all three visible species"):
		_movement()
		_ground()
		_air()
		_fire()
	_overseer()
	layer.reset()
	layer.scene.free()
	print("Swarm layer failures: ", failures)
	quit(1 if failures else 0)
