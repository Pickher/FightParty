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

	func _unit_visible(unit: Dictionary, require_revealed: bool = true) -> bool:
		if require_revealed and _hidden_team(unit.team):
			return false
		var cloaked: bool = unit.get("cloaked", false) or sim.tick < int(unit.get("cloak_field_until_tick", 0))
		return unit.team == 0 or not cloaked or sim.tick < int(unit.get("scan_revealed_until_tick", 0))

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
var shooter := {"id":41, "team":0, "kind":KIND, "hp":250, "attack_serial":0,
	"pos":Vector2(8, 9), "prev":Vector2(8, 9)}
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


func sample(wave: Dictionary, side: int = 0) -> Dictionary:
	return host.protoss.lances.sample(Vector3i(wave.source_id, wave.born, wave.strike), host.protoss.entries, side)


func check_beam(entry: Dictionary, wave: Dictionary, side: int) -> Dictionary:
	var beam := sample(wave, side)
	if not check(not beam.is_empty(), "Both bores should draw from the first native sweep"):
		return {}
	var muzzle: Node3D = entry.muzzles[side]
	var origin := Vector2(muzzle.global_position.x, muzzle.global_position.z)
	var contact: Vector2 = beam.contact
	var start: Vector2 = wave.origin
	var sweep: Vector2 = wave.direction
	if side == 1:
		start += sweep * float(wave.length)
		sweep = -sweep
	var offset := contact - start
	var along := offset.dot(sweep)
	var muzzle_axis := muzzle.global_basis.x
	var eye := Vector2(muzzle_axis.x, muzzle_axis.z).normalized()
	check(origin.distance_to(beam.muzzle_px) < 0.05 and int(beam.strike) == side
			and eye.dot(origin.direction_to(view.point(contact))) > 0.72,
		"Each beam should leave its own physical aperture and travel out of its forward bore")
	check(Vector2(beam.direction).is_equal_approx(sweep) and absf(offset.cross(sweep)) < 0.005
			and along >= -0.001 and along <= minf(wave.length, wave.distance) + 0.001
			and is_equal_approx(along / float(wave.length), float(beam.progress)),
		"Each contact should move along the transverse sweep from its correct end at the native speed")
	return beam


func check_pair(entry: Dictionary, wave: Dictionary) -> Array[Dictionary]:
	var right := check_beam(entry, wave, 0)
	var left := check_beam(entry, wave, 1)
	if right.is_empty() or left.is_empty():
		return []
	var midpoint := Vector2(wave.origin) + Vector2(wave.direction) * float(wave.length) * 0.5
	check(is_equal_approx(right.progress, left.progress)
			and Vector2(right.contact).lerp(left.contact, 0.5).distance_to(midpoint) < 0.005
			and Vector2(right.muzzle_px).distance_to(left.muzzle_px) > 1.0,
		"The distinct bores should sweep simultaneously at the same speed from opposite ends")
	return [right, left]


func check_warmup_and_cancel(entry: Dictionary) -> void:
	var player: AnimationPlayer = entry.player
	var model: Node3D = entry.model
	var right_heat := model.find_child("HeatR", true, false) as Node3D
	var left_heat := model.find_child("HeatL", true, false) as Node3D
	if not check(right_heat != null and left_heat != null, "The shared rig should expose both real heat lenses"):
		return
	var right_idle := right_heat.scale
	var left_idle := left_heat.scale
	var weapon: Dictionary = game.sim.catalog.colossus.attack_modes[0]
	var first_due := float(weapon.windup) + float(weapon.attack_duration) / 2.0
	shooter.attack_serial += 1
	var sequence := {"kind":KIND, "source_id":shooter.id, "target_id":target_a.id,
		"team":shooter.team, "weapon":weapon, "goal":target_a.pos, "count":2, "next_strike":0,
		"serial":shooter.attack_serial, "elapsed":first_due - 0.035, "born":game.sim.tick + 1, "start_offset":0.0}

	game.sim.attack_sequences = [sequence]
	var pending := publish()
	var warmth := right_heat.scale.length()
	check(player.is_playing() and warmth > right_idle.length() * 1.15
			and left_heat.scale.length() > left_idle.length() * 1.15
			and right_heat.scale.is_equal_approx(left_heat.scale),
		"The approaching first strike should lightly preheat the two physical lenses together")
	check(pending.owners.is_empty() and host.protoss.lances.shots.is_empty(),
		"A scheduled attack should have no beam until the first native line wave exists")

	game.sim.attack_sequences.clear()
	publish()
	check(not player.is_playing() and right_heat.scale.is_equal_approx(right_idle)
			and left_heat.scale.is_equal_approx(left_idle) and host.protoss.lances.shots.is_empty(),
		"Cancelling before the first release should return both lenses to idle with no beam")

	shooter.attack_serial += 1
	sequence.serial = shooter.attack_serial
	sequence.next_strike = 1
	sequence.elapsed = first_due + 0.015
	sequence.born = game.sim.tick + 1
	game.sim.attack_sequences = [sequence]
	var fired := sweep_for(target_a, 0)
	publish([fired])
	check(not check_pair(entry, fired).is_empty() and right_heat.scale.length() > warmth * 1.15
			and right_heat.scale.is_equal_approx(left_heat.scale),
		"The actual first wave should brighten both bores and emit the two beams in the same frame")
	game.sim.attack_sequences.clear()
	for step in 6:
		publish()
	check(not check_pair(entry, fired).is_empty() and game.sim.attack_waves == [fired]
			and host.protoss.lances.shots.size() == 1 and target_a.hp == 45,
		"With the later native wave cancelled, the paired effect should continue without another wave or any damage event")
	finish_sweeps()
	check(host.protoss.lances.shots.is_empty() and not player.is_playing(),
		"A first-only pair should finish and return both guns to idle")


func check_attack(entry: Dictionary) -> void:
	var player: AnimationPlayer = entry.player
	if not check(is_instance_valid(player) and player.has_animation("Attack"), "The shared rig should import its linked lance actuation"):
		return
	var right_socket: Node3D = entry.muzzles[0]
	var left_socket: Node3D = entry.muzzles[1]
	check(left_socket.name == "MuzzleL" and right_socket.name == "MuzzleR"
			and right_socket.global_position.z - left_socket.global_position.z > 1.0,
		"The visual pair should have separate physical right and left bores")

	var hit := {"type":"attack_hit", "kind":KIND, "id":target_a.id, "team":shooter.team,
		"strike":0, "amount":21.0}
	var unbound := {"type":"line_attack", "kind":KIND, "effect":delivery.effect, "team":shooter.team,
		"source":shooter.pos, "half_width":delivery.half_width, "from":target_b.pos, "to":Vector2(target_b.pos) + Vector2.DOWN}
	var empty := publish([], [hit, unbound])
	check(empty.owners.is_empty() and host.protoss.lances.shots.is_empty(),
		"Damage notifications and unmatched line fragments should never start a visual pair")

	shooter.attack_serial += 1
	var first_wave := sweep_for(target_a, 0)
	var first := publish([first_wave], [hit, unbound])
	check(first.owners == {0:shooter.id} and host.protoss.lances.shots.size() == 1,
		"Exactly the source-linked first native segment should establish one visual pair")
	if check_pair(entry, first_wave).is_empty():
		return

	# Move the source's presentation while its already launched wave stays fixed.
	shooter.prev = shooter.pos
	shooter.pos += Vector2.RIGHT * 0.08
	publish()
	var body: Node3D = entry.root
	var map_center := Vector2(shooter.prev).lerp(shooter.pos, game.accumulator / DT)
	check(Vector2(body.position.x, body.position.z).is_equal_approx(view.point(map_center)),
		"The physical bores should remain attached to the snapshot's interpolated moving model")
	check_pair(entry, first_wave)
	shooter.prev = shooter.pos
	for step in 2:
		publish()
	var phase_before := player.current_animation_position
	var second_wave := sweep_for(target_a, 1)
	var native_second := publish([second_wave])
	check(second_wave.born - first_wave.born == 4 and native_second.owners == {0:shooter.id, 1:shooter.id}
			and host.protoss.lances.shots.size() == 1 and sample(second_wave).is_empty() and sample(second_wave, 1).is_empty(),
		"The second native wave should retain its identity after 0.2 seconds without starting a second visual pair")
	check(player.current_animation_position > phase_before,
		"The later native wave should never restart the mechanical firing pose")
	var held := check_pair(entry, first_wave)
	if held.is_empty():
		return
	var held_animation := player.current_animation_position
	game.paused = true
	host.sync(view, 0.1)
	await create_timer(0.08).timeout
	host.sync(view, 0.1)
	check(sample(first_wave) == held[0] and sample(first_wave, 1) == held[1]
			and is_equal_approx(player.current_animation_position, held_animation),
		"Pause should freeze both ray endpoints and the firing pose across render frames")
	game.paused = false

	var crossed := false
	var ended_before_second := false
	var duration := float(delivery.length) / float(delivery.speed)
	for step in ceili(duration / DT) + 16:
		var frame := publish()
		var right := sample(first_wave, 0)
		var left := sample(first_wave, 1)
		var age := float(game.sim.tick - first_wave.born) * DT + game.accumulator
		var active := age < duration
		check(right.is_empty() == left.is_empty() and right.is_empty() != active,
			"Both lasers should stop on the first sweep's deadline in the same frame")
		if not right.is_empty() and not left.is_empty():
			check(is_equal_approx(right.progress, left.progress), "The two visual fronts should keep one sweep phase")
			crossed = crossed or Geometry2D.segment_intersects_segment(right.muzzle_px, view.point(right.contact),
				left.muzzle_px, view.point(left.contact)) != null
		elif game.sim.attack_waves.has(second_wave):
			ended_before_second = true
			# The last first-wave segment can occupy an index even on the cutoff tick.
			var tip: Vector2 = second_wave.origin + second_wave.direction * float(second_wave.distance)
			var second_segment: int = frame.events.find_custom(func(event: Dictionary):
				var travel: Vector2 = event.to - event.from
				var same_front: bool = event.source == second_wave.source and event.to.is_equal_approx(tip)
				return same_front and travel.dot(second_wave.direction) > 0.0)
			check(second_segment >= 0 and frame.owners.get(second_segment, -1) == shooter.id
					and host.protoss.lances.shots.is_empty() and sample(second_wave).is_empty(),
				"A remaining native second wave keeps its source without extending or reopening the completed pair")
	check(crossed and ended_before_second and game.sim.attack_waves.is_empty() and not player.is_playing(),
		"The pair should visibly cross and stop while the native second wave runs its own later course")

func check_skipped_first() -> void:
	shooter.attack_serial += 1
	var late := sweep_for(target_a, 1)
	var native := publish([late])
	check(native.events.size() == 1 and native.owners.is_empty()
			and host.protoss.lances.shots.is_empty() and sample(late).is_empty(),
		"A different attack round with no first wave should retain the lone native line as fallback")
	finish_sweeps()


func check_detection() -> void:
	var weapon: Dictionary = game.sim.catalog.colossus.attack_modes[0]
	game.sim.attack_sequences = [{"kind":KIND, "source_id":shooter.id, "target_id":target_b.id,
		"weapon":weapon, "goal":target_b.pos, "count":2, "next_strike":0, "elapsed":0.0}]
	target_b.cloak_field_until_tick = game.sim.tick + 10
	publish()
	check(host.protoss.lances.aim(shooter.id, shooter.pos, game).is_zero_approx(),
		"A concealed target should not turn the Colossus toward its hidden position during windup")
	target_b.scan_revealed_until_tick = game.sim.tick + 3
	publish()
	check(host.protoss.lances.aim(shooter.id, shooter.pos, game).is_equal_approx(Vector2(shooter.pos).direction_to(target_b.pos)),
		"A target revealed by a radar scan should drive the ordinary prefire aim")
	game.sim.attack_sequences.clear()
	target_b.erase("cloak_field_until_tick")
	target_b.erase("scan_revealed_until_tick")
	shooter.team = 1
	shooter.cloak_field_until_tick = game.sim.tick + 10
	host.sync(view, 0.0)
	check(not host.has_model(shooter.id), "An undetected Colossus should have no visible model or physical bores")
	shooter.scan_revealed_until_tick = game.sim.tick + 1
	host.sync(view, 0.0)
	check(host.has_model(shooter.id), "Radar visibility should restore the normal Colossus actor")
	publish()
	check(not host.has_model(shooter.id), "Expiring the scan should hide the still-cloaked Colossus again")
	shooter.erase("cloak_field_until_tick")
	shooter.erase("scan_revealed_until_tick")
	shooter.team = 0


func check_shared_limit() -> void:
	var roster: Array = game.sim.units
	var supports := []
	for i in host.protoss.MAX_LIVE:
		var unit := {"id":100 + i, "kind":"sentry", "team":0, "hp":40, "prev":shooter.pos, "pos":shooter.pos}
		supports.append(unit)
		game.sim.by_id[unit.id] = unit
	game.sim.units = supports + roster
	shooter.attack_serial += 1
	var wave := sweep_for(target_a, 0)
	var frame := publish([wave])
	check(host.protoss.entries.size() == host.protoss.MAX_LIVE and not host.has_model(shooter.id)
			and frame.owners == {0:shooter.id} and sample(wave).is_empty() and sample(wave, 1).is_empty(),
		"A full shared pool should keep the native Colossus fallback without duplicating the beams")
	for unit: Dictionary in supports:
		game.sim.by_id.erase(unit.id)
	game.sim.units = roster
	host.sync(view, 0.0)
	check(host.has_model(shooter.id) and not sample(wave).is_empty() and not sample(wave, 1).is_empty(),
		"Releasing a shared slot should restore both bores at the current sweep phase")
	finish_sweeps()


func check_retarget_and_cull(entry: Dictionary) -> void:
	shooter.attack_serial += 1
	var next := sweep_for(target_b, 0)
	var native_goal: Vector2 = target_b.pos
	var sightline := Vector2(shooter.pos).direction_to(native_goal)
	publish([next])
	check_pair(entry, next)
	# The source might keep following a moving enemy, but a native transverse
	# wave remains anchored at the target location at its own launch time.
	var original_hp: int = target_b.hp
	target_b.prev = target_b.pos
	target_b.pos += Vector2(1.0, 1.1)
	for step in 5:
		publish()
	var diagonal := check_beam(entry, next, 0)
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
			and not host.protoss.entries.has(linked_source) and sample(next).is_empty() and sample(next, 1).is_empty(),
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
		check_skipped_first()
		check_retarget_and_cull(entry)
		check_detection()
		check_shared_limit()
	host.reset()
	host.free()
	if failures == 0:
		print("Colossus thermal lance presentation smoke passed")
	quit(0 if failures == 0 else 1)
