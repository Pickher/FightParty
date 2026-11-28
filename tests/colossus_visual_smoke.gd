## Exercises the production Colossus renderer with synthetic line-wave snapshots.
## After importing the display rig: godot --headless -s tests/colossus_visual_smoke.gd
extends SceneTree

const SharedView = preload("res://scripts/visuals/medivac_3d.gd")
const DT := 0.05
const KIND := "colossus"


class FixtureGame:
	var started := true
	var paused := false
	var backgrounded := false
	var help_open := false
	var setup_open := false
	var economy_open := false
	var fog := false
	var window := Rect2(0, 0, 40, 24)
	var accumulator := 0.025
	var sim := {"tick":20, "finished":false, "rules":{"tick_rate":20}, "catalog":{},
		"units":[], "by_id":{}, "active_beams":[], "projectiles":[], "skill_areas":[], "attack_waves":[], "attack_sequences":[], "events":[]}

	func _hidden_team(team: int) -> bool:
		return fog and team == 1

	func _camera_rect() -> Rect2:
		return window


class FixtureView:
	func viewport_size() -> Vector2:
		return Vector2(800, 480)

	func point(pos: Vector2) -> Vector2:
		return pos * 20.0

	func pixels(distance: float) -> float:
		return distance * 20.0


var game := FixtureGame.new()
var view := FixtureView.new()
var host = SharedView.new()
var shooter := {"id":41, "team":0, "kind":KIND, "hp":250, "pos":Vector2(8, 9), "prev":Vector2(8, 9)}
var target_a := {"id":61, "team":1, "kind":"rifle", "hp":45, "pos":Vector2(14, 9), "prev":Vector2(14, 9)}
var target_b := {"id":62, "team":1, "kind":"rifle", "hp":45, "pos":Vector2(12, 14), "prev":Vector2(12, 14)}
var delivery: Dictionary
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> bool:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)
	return condition


func sweep_for(target: Dictionary, strike: int) -> Dictionary:
	var forward := Vector2(shooter.pos).direction_to(target.pos)
	var lateral := Vector2(-forward.y, forward.x) * (1.0 if strike == 0 else -1.0)
	return {"source_id":shooter.id, "target_id":target.id, "source":shooter.pos,
		"kind":KIND, "team":shooter.team, "effect":delivery.effect, "strike":strike,
		"born":game.sim.tick + 1, "launch_offset":0.0, "origin":Vector2(target.pos) + lateral * float(delivery.length) * 0.5,
		"direction":-lateral, "distance":0.0, "length":delivery.length, "speed":delivery.speed,
		"half_width":delivery.half_width, "hit_ids":{}, "base_hit":false}


func line_segment(wave: Dictionary, previous: float) -> Dictionary:
	return {"type":"line_attack", "kind":wave.kind, "effect":wave.effect, "team":wave.team,
		"source":wave.source, "half_width":wave.half_width,
		"from":Vector2(wave.origin) + Vector2(wave.direction) * previous,
		"to":Vector2(wave.origin) + Vector2(wave.direction) * float(wave.distance)}


func publish(launches: Array = [], unrelated: Array = []) -> Dictionary:
	var before: Dictionary = host.before_tick()
	game.sim.tick += 1
	var available: Array = game.sim.attack_waves + launches
	var retained: Array = []
	var events: Array = []
	for wave in available:
		# Supply the position of each already-authored wave in this visual snapshot.
		var previous := float(wave.distance)
		wave.distance = minf(float(wave.length), previous + DT * float(wave.speed))
		events.append(line_segment(wave, previous))
		if wave.distance < wave.length:
			retained.append(wave)
	game.sim.attack_waves = retained
	return apply_events(events + unrelated, before)


func apply_events(events: Array, before: Dictionary) -> Dictionary:
	var waves: Array = game.sim.attack_waves.duplicate(true)
	var sequences: Array = game.sim.attack_sequences.duplicate(true)
	var native_events := events.duplicate(true)
	var owners: Dictionary = host.events(events, before)
	host.sync(view, DT)
	check(game.sim.attack_waves == waves and game.sim.attack_sequences == sequences
			and events == native_events and game.sim.events.is_empty(),
		"The renderer must preserve native waves and events without creating damage or extra targets")
	return {"events":events, "owners":owners}


func finish_sweeps() -> void:
	for step in ceili(float(delivery.length) / float(delivery.speed) / DT) + 16:
		publish()


func check_warmup_and_cancel(entry: Dictionary) -> void:
	var player: AnimationPlayer = entry.player
	var first_heat: Node3D = entry.arms[0].heat
	var second_heat: Node3D = entry.arms[1].heat
	var second_focus: Node3D = entry.arms[1].focus
	var first_idle := first_heat.scale
	var second_idle := second_heat.scale
	var focus_idle := second_focus.transform

	var weapon: Dictionary = game.sim.catalog.colossus.attack_modes[0]
	var first_due := float(weapon.windup) + float(weapon.attack_duration) / 2.0
	var sequence := {"kind":KIND, "source_id":shooter.id, "target_id":target_a.id,
		"team":shooter.team, "weapon":weapon, "goal":target_a.pos, "count":2, "next_strike":0,
		"elapsed":first_due - 0.035, "born":game.sim.tick + 1, "start_offset":0.0}

	game.sim.attack_sequences = [sequence]
	var pending := publish()
	var warm := first_heat.scale.length()
	check(player.is_playing() and warm > first_idle.length() * 1.15 and second_heat.scale.is_equal_approx(second_idle),
		"The approaching native first strike should lightly preheat only its own lens")
	check(pending.owners.is_empty() and host.protoss.lances.shots.is_empty(),
		"A scheduled strike should produce no laser until its actual native line wave exists")

	game.sim.attack_sequences.clear()
	publish()
	check(not player.is_playing() and first_heat.scale.is_equal_approx(first_idle)
			and host.protoss.lances.shots.is_empty(), "Cancelling an unlaunched sequence should return the lenses to idle")

	sequence.next_strike = 1
	sequence.elapsed = first_due + 0.015
	sequence.born = game.sim.tick + 1
	game.sim.attack_sequences = [sequence]
	var fired := sweep_for(target_a, 0)
	publish([fired])
	check(not sample(fired).is_empty() and first_heat.scale.length() > warm * 1.15,
		"The real first wave should drive a brighter discharge from its lens")
	game.sim.attack_sequences.clear()
	for step in 6:
		publish()
	check(player.current_animation_position > 0.34 and not sample(fired).is_empty()
			and host.protoss.lances.shots.size() == 1,
		"The first beam should continue past the second ignition cue after its unlaunched counterpart is cancelled")
	check(second_heat.scale.is_equal_approx(second_idle) and second_focus.transform.is_equal_approx(focus_idle),
		"The cancelled second emitter must keep its idle heat and mechanical pose")
	finish_sweeps()


func sample(wave: Dictionary) -> Dictionary:
	return host.protoss.lances.sample(Vector3i(wave.source_id, wave.born, wave.strike), host.protoss.entries)


func check_native_segment(entry: Dictionary, wave: Dictionary) -> Dictionary:
	var beam := sample(wave)
	if not check(not beam.is_empty(), "A visible native strike should have its own beam sample"):
		return {}
	var muzzle: Node3D = entry.muzzles[int(wave.strike)]
	var origin := Vector2(muzzle.global_position.x, muzzle.global_position.z)
	var contact: Vector2 = beam.contact
	var offset: Vector2 = contact - Vector2(wave.origin)
	var direction: Vector2 = wave.direction
	var along := offset.dot(direction)
	var muzzle_axis := muzzle.global_basis.x
	var eye := Vector2(muzzle_axis.x, muzzle_axis.z).normalized()
	check(origin.distance_to(beam.muzzle_px) < 0.05 and int(beam.strike) == int(wave.strike)
			and eye.dot(origin.direction_to(view.point(contact))) > 0.72,
		"The beam should start at the actual aperture and travel out of its forward bore")
	check(Vector2(beam.direction).is_equal_approx(direction) and absf(offset.cross(direction)) < 0.005
			and along >= -0.001 and along <= minf(wave.length, wave.distance) + 0.001
			and is_equal_approx(along / float(wave.length), float(beam.progress)),
		"The contact should stay on the native transverse segment and advance only as far as its front")
	return beam


func check_attack(entry: Dictionary) -> void:
	var player: AnimationPlayer = entry.player
	if not check(is_instance_valid(player) and player.has_animation("Attack"), "The real Colossus rig should import its coupled lance actuation"):
		return
	var right_socket: Node3D = entry.muzzles[0]
	var left_socket: Node3D = entry.muzzles[1]
	check(left_socket.name == "MuzzleL" and right_socket.name == "MuzzleR"
			and right_socket.global_position.z - left_socket.global_position.z > 1.0,
		"The first wave should start at the physical right gun and the second at the left")

	var hit := {"type":"attack_hit", "kind":KIND, "id":target_a.id, "team":shooter.team,
		"strike":0, "amount":21.0}
	var unbound := {"type":"line_attack", "kind":KIND, "effect":delivery.effect, "team":shooter.team,
		"source":shooter.pos, "half_width":delivery.half_width, "from":target_b.pos, "to":Vector2(target_b.pos) + Vector2.DOWN}
	var empty := publish([], [hit, unbound])
	check(empty.owners.is_empty() and host.protoss.lances.shots.is_empty(),
		"Damage notifications and unmatched line fragments must leave existing presentation alone")

	var first_wave := sweep_for(target_a, 0)
	var first := publish([first_wave], [hit, unbound])
	check(first.owners == {0:shooter.id} and host.protoss.lances.shots.size() == 1,
		"Exactly the source-linked native segment should transfer to the first gun")
	var launch := check_native_segment(entry, first_wave)
	if not check(not launch.is_empty(), "The opening sweep should be sampled in the viewport"):
		return
	check(player.current_animation == "Attack" and player.current_animation_position > 0.08,
		"The first emitted strike should seek the corresponding firing pose")

	for step in 3:
		var frame := publish()
		check(frame.owners == {0:shooter.id} and host.protoss.lances.shots.size() == 1,
			"Consecutive native segments should continue the existing first shot")
	var before_second := player.current_animation_position
	var second_wave := sweep_for(target_a, 1)
	var overlap := publish([second_wave])
	check(overlap.owners == {0:shooter.id, 1:shooter.id} and host.protoss.lances.shots.size() == 2,
		"Both distinct native strikes should overlap with exactly one visual beam each")
	check(player.current_animation_position > before_second,
		"Firing the second gun must continue the rig's animation rather than restarting it")
	var first_beam := check_native_segment(entry, first_wave)
	var second_beam := check_native_segment(entry, second_wave)
	if first_beam.is_empty() or second_beam.is_empty():
		return
	check(Vector2(first_beam.direction).dot(Vector2(second_beam.direction)) < -0.99
			and Vector2(first_beam.muzzle_px).distance_to(second_beam.muzzle_px) > 1.0,
		"The two physical beams should sweep in opposite directions from different bores")
	for step in ceili(float(delivery.length) / (2.0 * float(delivery.speed) * DT)):
		publish()
	first_beam = check_native_segment(entry, first_wave)
	second_beam = check_native_segment(entry, second_wave)
	if not first_beam.is_empty() and not second_beam.is_empty():
		var crossed = Geometry2D.segment_intersects_segment(first_beam.muzzle_px, view.point(first_beam.contact),
			second_beam.muzzle_px, view.point(second_beam.contact))
		check(crossed != null, "The overlapping beams should physically cross as both sweep past the center")

	var held_animation := player.current_animation_position
	game.paused = true
	host.sync(view, 0.1)
	await create_timer(0.08).timeout
	host.sync(view, 0.1)
	check(sample(first_wave) == first_beam and sample(second_wave) == second_beam
			and is_equal_approx(player.current_animation_position, held_animation),
		"Pause should freeze the endpoints, beam phases and physical firing pose across render frames")
	game.paused = false
	finish_sweeps()
	check(game.sim.attack_waves.is_empty() and host.protoss.lances.shots.is_empty() and not player.is_playing()
			and sample(first_wave).is_empty() and sample(second_wave).is_empty(),
		"Completing the native sweeps should stop the beams and let the temporary records expire")


func check_retarget_and_cull(entry: Dictionary) -> void:
	var next := sweep_for(target_b, 0)
	var native_goal: Vector2 = target_b.pos
	var sightline := Vector2(shooter.pos).direction_to(native_goal)
	publish([next])
	check_native_segment(entry, next)
	# The source might keep following a moving enemy, but a native transverse
	# wave remains anchored at the target location at its own launch time.
	var original_hp: int = target_b.hp
	target_b.prev = target_b.pos
	target_b.pos += Vector2(1.0, 1.1)
	for step in 5:
		publish()
	var diagonal := check_native_segment(entry, next)
	if not diagonal.is_empty():
		var facing: Node3D = entry.facing
		var axis := facing.global_basis.x
		check(Vector2(axis.x, axis.z).normalized().dot(sightline) > 0.94
				and is_zero_approx(Vector2(diagonal.direction).dot(sightline)),
			"A later attack should rotate to its different target and keep that native transverse axis")
		check(Vector2(diagonal.contact).distance_to(native_goal) < float(delivery.length) * 0.5 + 0.01,
			"The moving enemy must not pull its previously launched sweep to a new target location")
	check(target_a.hp == 45 and target_b.hp == original_hp and game.sim.by_id.size() == 3,
		"Presentation should leave every unit and target intact")

	var saved_window := game.window
	game.window = Rect2(12, 7, 20, 14)
	host.sync(view, 0.0)
	if not check(not host.has_model(shooter.id) and not entry.root.is_visible_in_tree(),
			"The offscreen source should release its visible actor while its target stays in the viewport"):
		return
	publish()
	var fallback := publish()
	# Metadata may identify the source even while culled. BattleView suppresses
	# its ordinary line only when that renderer is currently in the viewport.
	var linked_source: int = fallback.owners.get(0, -1)
	check(fallback.events.size() == 1 and game.window.has_point(fallback.events[0].to)
			and not host.protoss.entries.has(linked_source) and sample(next).is_empty(),
		"With no visible muzzle, the original native segment must remain eligible for fallback drawing")

	game.window = saved_window
	host.sync(view, 0.0)
	check(host.has_model(shooter.id), "Returning to the camera should restore the Colossus model")
	finish_sweeps()
	check(host.protoss.lances.shots.is_empty(), "Returning to the camera should not leave any sweep stuck on")


func run() -> void:
	game.sim.catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units
	delivery = game.sim.catalog.colossus.attack_modes[0].delivery
	game.sim.units = [shooter, target_a, target_b]
	game.sim.by_id = {shooter.id:shooter, target_a.id:target_a, target_b.id:target_b}
	host.game = game
	root.add_child(host)
	host.sync(view, 0.0)
	if check(host.has_model(shooter.id), "The imported Colossus display rig must spawn in the normal battlefield layer"):
		var entry: Dictionary = host.protoss.entries[shooter.id]
		check(entry.root.get_viewport() == host.viewport, "The Colossus should share the battlefield render target")
		check_warmup_and_cancel(entry)
		await check_attack(entry)
		check_retarget_and_cull(entry)
	host.reset()
	host.free()
	if failures == 0:
		print("Colossus thermal lance presentation smoke passed")
	quit(0 if failures == 0 else 1)
