extends "res://tests/swarm_layer_smoke.gd"
## Reuse the swarm display stub and hand-authored frames, never a combat controller.
const Roach = preload("res://scripts/visuals/roach_actor.gd")
const Hydra = preload("res://scripts/visuals/hydralisk_actor.gd")
const Shot = preload("res://scripts/visuals/spine_shot.gd")


class BurrowDisplay extends Display:
	var detected := false
	var pixels_per_cell := 20.0
	var camera := Rect2(0, 0, 40, 24)

	func _camera_rect() -> Rect2:
		return camera

	func pixels(distance: float) -> float:
		return distance * pixels_per_cell

	func _unit_visible(unit: Dictionary, require_revealed: bool = true) -> bool:
		return super._unit_visible(unit, require_revealed) and (
				unit.team == 0 or not unit.get("burrowed", false) or detected)


func _pose(rig: Skeleton3D) -> Dictionary:
	var pose := {"root":rig.global_transform}
	for i in rig.get_bone_count():
		var local := rig.get_bone_pose(i)
		_check(local.is_finite(), "Finite transform for " + rig.get_bone_name(i))
		pose[rig.get_bone_name(i)] = local
	return pose


func _rig(actor, kind: String, joints: Array) -> void:
	root.add_child(actor)
	actor.setup(17)
	var rig := actor.find_child("Skeleton3D", true, false) as Skeleton3D
	var mesh := rig.get_node("Carapace") as MeshInstance3D
	_check(mesh.skin.get_bind_count() == rig.get_bone_count(), kind + " full skin")
	actor.sample(1, 0, 0, 1)
	var start := _pose(rig)
	actor.sample(1, 0, 0.23, 1)
	var moving := _pose(rig)
	for joint in joints:
		_check(not start[joint].is_equal_approx(moving[joint]), kind + " moves " + joint)
	actor.sample(1, 0, 0, 0, -0.09)
	var prepared: Vector3 = actor.muzzle()
	actor.sample(1, 0, 0, 0, 0)
	var release: Vector3 = actor.muzzle()
	_check(release.is_finite() and release.y > 0 and release.x > 0 and prepared.distance_to(release) > 0.01,
			kind + " releases from its moving forward socket")
	actor.sample(1, PI * 0.5, 0, 0, 0)
	_check(release.rotated(Vector3.UP, -PI * 0.5).distance_to(actor.muzzle()) < 0.001,
			kind + " turns its firing socket with the body")
	if kind == "hydralisk":
		actor.sample(1, 0, 0, 0, 0, INF, 0, 0, 1)
		_check(actor.muzzle().y > release.y, "Raise the spine launch point for an air target")
	else:
		actor.sample(1, 0, 0, 0, INF, INF, 0, 0.5)
		var digging := _pose(rig)
		actor.sample(1, 0, 0, 0, INF, INF, 0, 1)
		_check(not mesh.is_visible_in_tree(), "Hide the entire buried body")
		actor.sample(1, 0, 0, 0, INF, INF, 0, 0.5)
		_check(mesh.is_visible_in_tree() and digging.Thorax.is_equal_approx(_pose(rig).Thorax),
				"Rewind from underground to the same digging pose")
	actor.sample(1, 0, 0, 0, INF, 0.28)
	_check(mesh.is_visible_in_tree(), kind + " animates before disappearing")
	var lifespan := Hydra.DEATH_TIME if kind == "hydralisk" else Roach.DEATH_TIME
	actor.sample(1, 0, 0, 0, INF, lifespan + 0.01)
	_check(not mesh.is_visible_in_tree(), kind + " retires after the death clip")
	actor.sample(1, 0, 0.23, 1)
	var rewind := _pose(rig)
	_check(mesh.is_visible_in_tree(), kind + " is visible again on rewind")
	for joint in moving:
		_check(moving[joint].is_equal_approx(rewind[joint]), kind + " restores " + str(joint))
	actor.free()


func _impact(kind: String) -> void:
	var shot := Shot.new()
	root.add_child(shot)
	shot.setup_shot(kind, Vector3.UP * 0.3, Vector3.RIGHT * 4, 0.2, 13)
	shot.sample(-0.01)
	_check(not shot.visible, kind + " waits until release")
	shot.sample(0.1, Vector3(4, 0.3, 1))
	_check(shot.visible and shot._goal == Vector3(4, 0.3, 1), kind + " tracks a moving target")
	if kind == "hydralisk":
		shot.sample(0.1, Vector3(1, 9, 0))
		var axis := shot._needle.basis.x.normalized()
		_check(axis.x > 0.7 and axis.y > 0., "Keep a rising spine readable in the overhead view")
	shot.sample(0.21, Vector3.INF, false)
	_check(not shot.visible, kind + " no unconfirmed impact")
	shot.sample(0.21)
	_check(shot.visible, kind + " confirmed hit has an impact")
	shot.sample(shot.duration() + 0.01)
	_check(not shot.visible, kind + " impact expires")
	shot.free()


func _burrow() -> void:
	var unit: Dictionary = display.sim.by_id[1]
	var entry: Dictionary = layer.entries[1]
	_check(entry.burrow == 0 and not entry.soil, "No burrow without a display request")
	# Older snapshots only specify the final pose.
	unit.burrowed = true
	for tick in range(2, 10):
		_frame(tick)
	_check(is_equal_approx(entry.burrow, 0.5) and entry.soil != null, "Half buried with soil")
	layer.sync(display.sim.units, display, display, 0, 1)
	_check(is_equal_approx(entry.burrow, 0.5), "Pause freezes excavation")
	for tick in range(10, 19):
		_frame(tick)
	_check(entry.burrow == 1 and layer.has_model(1), "Buried model still owns its 2D fallback")
	unit.burrowed = false
	for tick in range(19, 36):
		_frame(tick)
	_check(entry.burrow == 0 and not entry.soil, "Resurfacing releases the dirt effect")


func _timed_burrow() -> void:
	var viewer := BurrowDisplay.new()
	display = viewer
	_spawn(3, "roach", GOAL, 1)
	var unit: Dictionary = display.sim.by_id[3]
	unit.burrowed = false
	unit.burrow_phase = "digging"
	unit.burrow_until_tick = 17
	unit.burrow_duration_ticks = 16
	_frame(1)
	_frame(9)
	_check(is_equal_approx(layer.entries[3].burrow, 0.5), "Start digging before the cloak takes effect")
	layer.sync(display.sim.units, display, display, 0.0, 0.5)
	_check(is_equal_approx(layer.entries[3].burrow, 7.5 / 16.0), "Dig depth follows sub-tick interpolation")
	unit.pos = Vector2(-4, 8)
	_frame(10)
	_check(not layer.has_model(3), "Cull a digging roach outside the camera")
	unit.pos = GOAL
	_frame(13)
	_check(is_equal_approx(layer.entries[3].burrow, 0.75), "Re-entry resumes the current depth")
	unit.burrowed = true
	unit.burrow_phase = "buried"
	_frame(17)
	_check(not layer.has_model(3), "Conceal a buried enemy without detection")
	viewer.detected = true
	_frame(18)
	var entry: Dictionary = layer.entries[3]
	_check(entry.burrow == 1.0 and entry.soil != null, "Detection restores a fully buried roach")
	unit.pos += Vector2.RIGHT * 0.1
	_frame(19)
	_check(entry.soil.position.is_equal_approx(Vector3(unit.pos.x, 0, unit.pos.y)), "Soil follows underground travel")
	viewer.detected = false
	_frame(20)
	_check(not layer.has_model(3) and not entry.soil.visible, "Loss of detection removes the actor and soil")
	unit.burrowed = false
	unit.burrow_phase = "emerging"
	unit.burrow_until_tick = 37
	_frame(29)
	_check(is_equal_approx(layer.entries[3].burrow, 0.5), "An emerging enemy returns at its current depth")
	unit.burrow_phase = "surface"
	_frame(37)
	_check(layer.entries[3].burrow == 0.0 and not layer.entries[3].soil, "Surface phase immediately releases soil")


func _travel_frames(unit: Dictionary, soil: Layer.Soil) -> int:
	# One second of motion at 20 simulation ticks and 60 display frames.
	var changes := 0
	for tick in 20:
		unit.prev = unit.pos
		unit.pos += Vector2.DOWN * .06
		display.sim.tick += 1
		for substep in 3:
			var last := soil._trail_frame
			layer.sync(display.sim.units, display, display, 1./60., (substep+1)/3.)
			if soil._trail_frame != last:
				changes += 1
	return changes


func _burrow_travel() -> void:
	var viewer := BurrowDisplay.new()
	display = viewer
	_spawn(4, "roach", GOAL)
	_spawn(10, "rifle", GOAL + Vector2.LEFT * 3, 1)
	var unit: Dictionary = display.sim.by_id[4]
	unit.burrow_phase = "buried"
	unit.burrowed = true
	_frame(1)
	_frame(2)
	var entry: Dictionary = layer.entries[4]
	var soil: Layer.Soil = entry.soil
	var stones := soil._stones
	var rim := stones.visible_instance_count
	_check(entry.heading == 0.0 and soil._trail_frame == -1, "Buried idle Roach ignores enemies and throws no chips")
	var near := _travel_frames(unit, soil)
	_check(is_equal_approx(entry.heading, PI*.5) and is_equal_approx(soil.rotation.y, -entry.heading),
			"Only the travel direction steers the buried Roach")
	_check(near >= 11 and near <= 13 and stones.visible_instance_count > rim, "Moving close-up gravel runs at 12 Hz")
	var frozen := soil._trail_frame
	layer.sync(display.sim.units, display, display, .1, 1.)
	_check(frozen == soil._trail_frame, "Pause freezes airborne chips")
	unit.prev = unit.pos
	_frame(display.sim.tick+1)
	_check(stones.visible_instance_count == rim and soil._trail_frame == -1, "Stopping immediately leaves only the static rim")
	viewer.pixels_per_cell = 12.
	var mid := _travel_frames(unit, soil)
	_check(mid >= 5 and mid <= 7 and stones.visible_instance_count < rim, "Medium zoom uses fewer stones at 6 Hz")
	var mid_count := stones.visible_instance_count
	viewer.pixels_per_cell = 5.
	_frame(display.sim.tick+1)
	_check(_travel_frames(unit, soil) == 0 and soil._trail_frame == -1
			and stones.visible_instance_count < mid_count, "Overview keeps a small static rim while moving")
	viewer.pixels_per_cell = 24.
	unit.prev = unit.pos
	_frame(display.sim.tick+1)
	_check(stones == soil._stones and stones.visible_instance_count == rim, "Zoom restores detail in the same batch")
	var heading: float = entry.heading
	viewer.camera.position.x = 50
	_frame(display.sim.tick+1)
	_check(not layer.has_model(unit.id), "Offscreen buried actor releases its rig")
	viewer.camera.position.x = 0
	_frame(display.sim.tick+1)
	entry = layer.entries[4]
	soil = entry.soil
	_check(entry.heading == heading, "Camera panning preserves the underground heading")
	unit.burrow_phase = "emerging"
	unit.burrowed = false
	unit.burrow_duration_ticks = 16
	unit.burrow_until_tick = display.sim.tick+16
	_frame(display.sim.tick+8)
	_check(entry.heading == heading and entry.actor.shell.visible and soil._dust.visible_instance_count > 0,
			"Shell rises facing the travel direction with the normal emergence effect")
	unit.burrow_phase = "surface"
	_frame(unit.burrow_until_tick)
	_check(entry.heading == heading and not entry.soil, "First surface pose retains the underground heading")
	_frame(display.sim.tick+1)
	_check(entry.heading != heading, "Resume tracking the enemy after surfacing")

	# A cached offscreen heading is discarded on loss of detection or death.
	unit.team = 1
	unit.burrow_phase = "buried"
	unit.burrowed = true
	viewer.detected = true
	_frame(display.sim.tick+1)
	viewer.camera.position.x = 50
	_frame(display.sim.tick+1)
	viewer.detected = false
	_frame(display.sim.tick+1)
	_check(layer._culled_headings.is_empty(), "Lost detection forgets the offscreen heading")
	viewer.detected = true
	viewer.camera.position.x = 0
	_frame(display.sim.tick+1)
	viewer.camera.position.x = 50
	_frame(display.sim.tick+1)
	_frame(display.sim.tick+1, [_death(unit.id)])
	_check(layer._culled_headings.is_empty(), "Death forgets the offscreen heading")


func _release(tick: int, source: int, target: int, id: int) -> void:
	var unit: Dictionary = display.sim.by_id[source]
	var weapon: Dictionary = display.sim.catalog[unit.kind].attack_modes[0]
	unit.attack_phase = "firing"
	unit.attack_target_id = target
	unit.locked_target_id = target
	for remaining in [3, 2, 1]:
		unit.attack_phase_left = remaining * 0.05
		_frame(tick - remaining)
	_check(not layer.shots.has(id), "Windup alone never releases a projectile")
	unit.attack_phase = "idle"
	unit.attack_phase_left = 0.0
	var time := tick / 20.0
	var goal: Vector2 = display.sim.by_id[target].pos
	var native := {"id":id, "kind":unit.kind, "source_id":source, "target_id":target, "team":0,
			"origin":unit.pos, "pos":unit.pos, "goal":goal, "weapon":weapon, "strike":0,
			"launch_time":time, "impact_time":time + unit.pos.distance_to(goal) / weapon.delivery.speed}
	display.sim.projectiles = [native]
	var event := {"type":"attack", "kind":unit.kind, "mode":weapon.id, "team":0, "time":time,
			"source_id":source, "target_id":target, "from":unit.pos, "to":goal, "strike":0,
			"projectile":true, "projectile_id":id, "splash":0.0}
	_frame(tick, [event])
	if not _check(layer.owns_effect(event) and layer.owns_projectile(native) and layer.shots.has(id),
			unit.kind + " suppresses both duplicate tracers"):
		return
	var shot: Dictionary = layer.shots[id]
	var origin := Vector3(unit.pos.x, 0, unit.pos.y)
	var socket: Vector3 = layer.entries[source].actor.muzzle()
	_check(shot.node is Shot and shot.origin.distance_to(origin + socket) < 0.001,
			unit.kind + " projectile starts on its socket")
	_check(not shot.from_air and shot.to_air == (target == 11), "Select ground or airborne endpoint")
	var contact := Layer._destination(shot)
	var edge := Vector2(contact.x, contact.z)
	_check(shot.goal == goal and edge.distance_to(goal) < shot.radius
			and edge.distance_to(unit.pos) < goal.distance_to(unit.pos),
			"Show the hit on the near side without moving the native goal")


func _shots() -> void:
	_release(40, 1, 10, 21)
	display.sim.projectiles.clear()
	_frame(41, [{"type":"point_defense_intercept", "projectile_id":21, "projectile_kind":"roach",
			"source_id":13, "team":1, "from":GOAL, "to":GOAL - Vector2.RIGHT * 2}])
	_check(layer.shots.is_empty(), "Intercepted acid has no impact")
	_release(50, 2, 10, 22)
	_frame(51, [_death(10)])
	_check(layer.shots.has(22) and layer.shots[22].lost and not layer.shots[22].node,
			"A dead ground target cancels its tracking spine")
	display.sim.projectiles.clear()
	_frame(56)
	_check(layer.shots.is_empty(), "Cancelled shot retires")
	_release(70, 2, 11, 23)
	_frame(71, [_death(2)])
	_check(layer.shots.has(23) and not layer.has_model(2), "A released spine survives its launcher")
	display.sim.projectiles.clear()
	_frame(74, [{"type":"attack_hit", "source_id":2, "kind":"hydralisk", "id":11,
			"mode":"needle_spines", "amount":15.0, "team":0, "strike":0, "time":3.7}, _death(1)])
	_check(layer.shots.has(23) and layer.shots[23].hit, "Confirm the airborne impact")
	_frame(81)
	_check(_visible_burst("roach") and _visible_burst("hydralisk"), "Separate ground death effects")
	_frame(140)
	_check(not layer.active(), "All actors, trails and death effects retire")


func _run() -> void:
	_rig(Roach.new(), "roach", ["LForeHip", "RMidKnee", "LHindKnee"])
	_rig(Hydra.new(), "hydralisk", ["Tail0", "Tail2", "Tail4", "Waist"])
	_impact("roach")
	_impact("hydralisk")
	layer.scene = Node3D.new()
	root.add_child(layer.scene)
	_spawn(1, "roach", GOAL - Vector2.RIGHT * 3)
	_spawn(2, "hydralisk", GOAL + Vector2(-4, 2))
	_spawn(10, "rifle", GOAL, 1)
	var air := GOAL + Vector2.DOWN * 2
	display.sim.by_id[11] = {"id":11, "kind":"banshee", "team":1, "pos":air, "prev":air, "hp":50}
	_frame(1)
	if _check(layer.has_model(1) and layer.has_model(2), "Both ground species are present"):
		_burrow()
		_shots()
		layer.reset()
		_timed_burrow()
		layer.reset()
		_burrow_travel()
	layer.reset()
	layer.scene.free()
	print("Acid and spine animation failures: ", failures)
	quit(1 if failures else 0)
