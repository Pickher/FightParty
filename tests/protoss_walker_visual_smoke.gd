## Exercises the battlefield presentation with fixed snapshots and native-shaped events.
## godot --headless --script res://tests/protoss_walker_visual_smoke.gd
extends SceneTree

const Fixture = preload("res://tests/mech_visual_smoke.gd")
const SharedView = preload("res://scripts/visuals/medivac_3d.gd")
const Sprites = preload("res://scripts/visuals/protoss_walker_sprites.gd")
const STEP := 0.05

class FallbackSample extends Node2D:
	var layer
	var game
	var unit: Dictionary
	var sampled := false
	var alpha := 0.5

	func _draw() -> void:
		layer.draw_fallback(self, Vector2(32, 32), 12.0, 1.0, unit, game, alpha)
		sampled = true

# Exercise the same cloak-field and scan boundaries as the live HUD, using snapshots.
class WalkerGame extends Fixture.FixtureGame:
	func _unit_visible(unit: Dictionary, require_revealed: bool = true) -> bool:
		var cloaked: bool = unit.get("cloaked", false) or sim.tick < int(unit.get("cloak_field_until_tick", 0))
		var revealed: bool = sim.tick < int(unit.get("scan_revealed_until_tick", 0)) or sim.tick < int(unit.get("revealed_until_tick", 0))
		return (not require_revealed or not _hidden_team(unit.team)) and (unit.team == 0 or not cloaked or revealed or unit.get("detected", false))

var game := WalkerGame.new()
var view := Fixture.FixtureView.new()
var host = SharedView.new()
var failed := false

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, reason: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL: " + reason)

func add_unit(id: int, kind: String, team: int, pos: Vector2) -> Dictionary:
	var unit := {"id":id, "kind":kind, "team":team, "pos":pos, "prev":pos, "hp":100}
	game.sim.units.append(unit)
	game.sim.by_id[id] = unit
	return unit

func frames(count: int) -> void:
	for i in count:
		game.sim.tick += 1
		host.sync(view, STEP)

func now() -> float:
	var rate := float(game.sim.rules.tick_rate)
	return (float(game.sim.tick) - 1.0 + game.accumulator * rate) / rate

func deliver(event: Dictionary, before: Dictionary) -> bool:
	host.events([event], before)
	return host.vanguards.event(event, before, game, host.clock) or host.stalkers.event(event, before, game, host.clock)

func launch(shooter: Dictionary, target: Dictionary, strike: int, time: float) -> Dictionary:
	var mode: Dictionary = game.sim.catalog[shooter.kind].attack_modes[0]
	return {"type":"attack", "kind":shooter.kind, "team":shooter.team, "source_id":shooter.id,
		"from":shooter.pos, "to":target.pos, "time":time, "mode":mode.id, "strike":strike,
		"projectile":mode.delivery.flight != "contact", "splash":0.0}

func check_preparation(target: Dictionary) -> void:
	var source := add_unit(4, "vanguard", 0, target.pos - Vector2(4, 0))
	var layer = host.vanguards
	var mode: Dictionary = game.sim.catalog.vanguard.attack_modes[0]
	var reach := float(mode.range) + float(game.sim.catalog.vanguard.collision_radius) + float(game.sim.catalog[target.kind].collision_radius)
	source.engage_id = target.id
	source.attack_phase = "idle"
	source.cooldown = 0.0
	source.attack_rate = 1.0
	source.prev -= Vector2(0.15, 0)
	frames(1)
	var actor = layer.entries[source.id].actor
	check(not layer._preparations.has(source.id) and not layer._strikes.has(source.id), "A distant pursuit must not lift or release a blade.")
	source.pos = target.pos - Vector2(reach + 0.06, 0)
	source.prev = source.pos - Vector2(0.15, 0)
	frames(1)
	var pose: Dictionary = layer._preparations.get(source.id, {})
	check(pose.get("strike", -1) == 0 and actor._preparing == 0 and actor._ages[0] >= actor.SLASH_DURATION,
		"Closing to blade range should raise the first guard while both native hits are still pending.")
	var held: float = actor._preparation_age
	game.paused = true
	host.sync(view, 0.3)
	check(is_equal_approx(actor._preparation_age, held), "Pausing must freeze the guard on its sampled frame.")
	game.paused = false
	source.prev = source.pos - Vector2(0.15, 0)
	source.engage_id = 0
	source.attack_target_id = target.id # A stale attack target alone is not an active pursuit.
	frames(2)
	check(not layer._preparations.has(source.id) and actor._preparing == -1 and not layer._strikes.has(source.id),
		"Cancelling the pursuit must lower the guard without releasing either blade.")
	source.engage_id = target.id
	source.prev = source.pos + Vector2(0.15, 0)
	frames(1)
	check(not layer._preparations.has(source.id), "Backing out of range cancels the approach.")
	source.pos = target.pos - Vector2(reach - 0.01, 0)
	source.prev = source.pos
	source.locked_target_id = target.id
	source.cooldown = 0.32
	frames(1)
	check(not layer._preparations.has(source.id), "Melee range alone must not start a new round early.")
	source.attack_rate = 2.0
	frames(1)
	pose = layer._preparations.get(source.id, {})
	check(pose.get("strike", -1) == 0 and is_equal_approx(float(pose.get("seconds", -1)), 0.32 / 2.0 + 0.025),
		"First-blade preparation must divide the remaining native cooldown by the attack rate.")
	game.fog = true
	frames(1)
	check(not layer._preparations.has(source.id), "A hidden opponent must not telegraph a guard.")
	game.fog = false
	source.attack_rate = 1.0
	source.cooldown = 0.0
	source.attack_phase = "firing"
	source.attack_phase_left = 0.04
	source.attack_interval = mode.interval
	source.attack_serial = 3
	source.attack_cancelled_through = 2
	frames(1)
	check(not layer._preparations.has(source.id), "Zero cooldown during the live 0.28s round does not authorize another first blade.")
	var at := now()
	check(deliver(launch(source, target, 0, at), host.before_tick()), "The first contact must come from its native event.")
	var sequence := {"source_id":source.id, "serial":3, "weapon":mode, "target_id":target.id, "elapsed":0.12, "next_strike":1, "count":2}
	game.sim.attack_sequences = [sequence]
	frames(1)
	pose = layer._preparations.get(source.id, {})
	check(pose.get("strike", -1) == 1 and is_equal_approx(float(pose.get("seconds", -1)), 0.28 - 0.12 + 0.025)
		and actor._ages[1] >= actor.SLASH_DURATION, "The live serial can load blade two but must not release it.")
	source.attack_cancelled_through = 3
	frames(1)
	check(not layer._preparations.has(source.id), "A cancelled serial must not keep winding the second blade.")
	source.attack_cancelled_through = 2
	target.hp = 0
	frames(1)
	check(not layer._preparations.has(source.id) and layer._strikes[source.id].size() == 1 and actor._ages[1] >= actor.SLASH_DURATION,
		"A lost target must cancel blade two even when a stale sequence is still in the snapshot.")
	target.hp = 100
	game.sim.attack_sequences.clear()
	game.sim.by_id.erase(source.id)
	game.sim.units.erase(source)
	frames(1)

func check_interpolated_contacts(target: Dictionary) -> void:
	var layer = host.vanguards
	var mode: Dictionary = game.sim.catalog.vanguard.attack_modes[0]
	var source := add_unit(6, "vanguard", 0, target.pos - Vector2(0.85, 0))
	source.attack_serial = 1
	source.attack_cancelled_through = 0
	source.attack_target_id = target.id
	source.locked_target_id = target.id
	source.attack_phase = "firing"
	source.attack_interval = mode.interval
	source.attack_rate = 1.0
	source.attack_phase_left = 0.26
	game.sim.tick += 1
	game.accumulator = 0.01
	var first := now() + 0.02
	var sequence := {"source_id":source.id, "serial":1, "weapon":mode, "target_id":target.id, "elapsed":0.02, "next_strike":1, "count":2}
	game.sim.attack_sequences = [sequence]
	deliver(launch(source, target, 0, first), host.before_tick())
	host.sync(view, 0.01)
	var actor = layer.entries[source.id].actor
	check(layer._blade_frame(source.id, now()).get("action") == &"prepare" and actor._ages[0] >= actor.SLASH_DURATION,
		"Receiving a contact for later in this tick must leave the blade poised until its real timestamp.")
	var previous_camera := game.window
	game.window.position += Vector2(80, 0)
	host.sync(view, 0.0)
	check(not host.has_model(source.id), "A guard must be culled when the camera leaves its tile.")
	game.window = previous_camera
	host.sync(view, 0.0)
	actor = layer.entries[source.id].actor
	check(actor._preparing == 0 and actor._ages[0] >= actor.SLASH_DURATION,
		"Returning the camera in the same tick must restore the poised blade without firing.")
	game.accumulator = 0.04
	host.sync(view, 0.03)
	check(is_equal_approx(actor._ages[0], now() - first) and actor._ages[1] >= actor.SLASH_DURATION,
		"Interpolation must cross the true first contact before releasing its arm.")
	game.sim.tick += 6
	game.accumulator = 0.005
	var second := first + float(mode.strike_offsets[1])
	source.attack_phase = "idle"
	source.cooldown = 0.90
	game.sim.attack_sequences.clear()
	deliver(launch(source, target, 1, second), host.before_tick())
	host.sync(view, 0.01)
	check(layer._preparations.get(source.id, {}).get("strike", -1) == 1 and actor._ages[1] >= actor.SLASH_DURATION,
		"A known second contact inside this tick must bridge the interval after the native sequence disappears.")
	game.accumulator = 0.025
	host.sync(view, 0.02)
	check(is_equal_approx(actor._ages[1], now() - second) and layer._blade_frame(source.id, now()).get("phase", 0.0) >= 0.5,
		"The model and atlas must enter the second stroke together on its actual release.")
	game.sim.units.erase(source)
	game.sim.by_id.erase(source.id)
	frames(1)

func check_attack_rates(target: Dictionary) -> void:
	var layer = host.vanguards
	var mode: Dictionary = game.sim.catalog.vanguard.attack_modes[0]
	var gap := float(mode.strike_offsets[1])
	for speed: float in [0.5, 2.0]:
		var source := add_unit(5, "vanguard", 0, target.pos - Vector2(0.85, 0))
		source.attack_serial = 1
		source.attack_cancelled_through = 0
		source.attack_rate = speed
		source.attack_interval = mode.interval
		source.attack_phase = "firing"
		source.attack_target_id = target.id
		source.locked_target_id = target.id
		var start := now() + STEP
		var round_length := gap / speed
		var samples := floori((round_length - 0.005) / STEP)
		for i in range(samples + 1):
			game.sim.tick += 1
			var age := now() - start
			var elapsed := (age + 0.025) * speed
			source.attack_phase_left = maxf(0.0, gap - elapsed)
			game.sim.attack_sequences = [{"source_id":source.id, "serial":1, "target_id":target.id, "weapon":mode,
				"elapsed":elapsed, "next_strike":1, "count":2}]
			if i == 0:
				deliver(launch(source, target, 0, start), host.before_tick())
			host.sync(view, STEP)
			var pose: Dictionary = layer._blade_frame(source.id, now())
			if i == 0:
				check(is_zero_approx(pose.get("phase", -1.0)), "The first hit must start on its first atlas frame at %sx." % speed)
			if round_length - age <= layer.Vanguard.PREP_DURATION + 0.0001:
				check(pose.get("action") == &"attack" and is_equal_approx(float(pose.get("phase", -1)), 0.5 * age / round_length),
					"The paired atlas must reach the second contact on its actual schedule at %sx." % speed)
		check(layer._strikes[source.id].size() == 1 and layer.entries[source.id].actor._ages[1] >= layer.Vanguard.SLASH_DURATION,
			"Waiting for a second blade must never emit it.")
		game.sim.attack_sequences.clear()
		game.sim.units.erase(source)
		game.sim.by_id.erase(source.id)
		layer.event({"type":"expired", "id":source.id, "team":source.team, "pos":source.pos}, {source.id:source}, game, host.clock)
		frames(1)

func check_blades(vanguard: Dictionary, target: Dictionary) -> void:
	var layer = host.vanguards
	var actor = layer.entries[vanguard.id].actor
	vanguard.charge_until_tick = game.sim.tick + 10
	host.sync(view, 0.001)
	check(actor._charge_target, "The Vanguard pose should follow the native charge window.")
	vanguard.charge_until_tick = 0
	host.sync(view, 0.001)
	check(not actor._charge_target, "The Vanguard should stop charging when its window closes.")
	var start := now()
	var offsets: Array = game.sim.catalog.vanguard.attack_modes[0].strike_offsets
	for strike in offsets.size():
		var at := start + float(offsets[strike])
		while now() < at - 0.00001:
			frames(1)
		var event := launch(vanguard, target, strike, at)
		var before: Dictionary = host.before_tick()
		check(deliver(event, before), "The Vanguard should claim its native blade strike.")
		host.sync(view, 0.001)
		var key := [vanguard.id, strike, at]
		if not layer.shots.has(key):
			check(false, "Missing blade pose for strike %d." % strike)
			return
		var shot: Dictionary = layer.shots[key]
		check(shot.released and shot.side == strike and is_equal_approx(shot.impact_time, at),
			"The correct blade must swing on its own contact time.")
		check(actor._ages[strike] < STEP, "The actor must start the indicated arm's swing on its contact frame.")
		host.sync(view, 0.008)
		var age: float = actor._ages[strike]
		check(deliver(event.duplicate(true), before), "A repeated native event should remain owned.")
		host.sync(view, 0.001)
		check(layer._strikes[vanguard.id].size() == strike + 1 and actor._ages[strike] >= age,
			"A duplicate event must not create or restart a swing.")
	check(game.sim.projectiles.is_empty(), "The paired melee hits must not create native projectiles.")

func check_blade_promotion(target: Dictionary) -> void:
	var layer = host.vanguards
	var crowd: Array[Dictionary] = []
	for i in layer.MAX_LIVE:
		crowd.append(add_unit(200 + i, "vanguard", 0, Vector2(12 + i % 8, 14 + floori(i / 8.0))))
	var source := crowd.back() as Dictionary
	frames(1)
	check(not host.has_model(source.id), "The Vanguard should be using the atlas when the strike starts.")
	var resting_pos: Vector2 = source.pos
	source.attack_phase = "idle"
	source.locked_target_id = target.id
	source.cooldown = 0.12
	source.pos = target.pos - Vector2(0.85, 0)
	source.prev = source.pos
	frames(1)
	var pose: Dictionary = layer._blade_frame(source.id, now())
	check(pose.get("action") == &"prepare" and not layer._strikes.has(source.id),
		"The capped Vanguard must show the guard atlas without creating a strike.")
	game.sim.units.reverse()
	frames(1)
	check(host.has_model(source.id) and layer.entries[source.id].actor._preparing == 0,
		"A returning 3D model must sample the guard already shown by its atlas.")
	game.sim.units.reverse()
	source.locked_target_id = 0
	source.cooldown = 0.0
	source.prev = resting_pos
	source.pos = resting_pos
	frames(1)
	check(layer._blade_frame(source.id, now()).is_empty(), "Culling a released target must clear the guard in the fallback.")
	var start := now()
	var resting_clearance: float = layer.blade_bar_clearance(source.id, start)
	check(deliver(launch(source, target, 0, start), host.before_tick()), "The capped Vanguard must own its first strike.")
	frames(5)
	var swing_clearance: float = layer.blade_bar_clearance(source.id, now())
	check(swing_clearance > resting_clearance, "The HUD must clear the raised blade even for atlas units.")
	game.sim.units.reverse() # First visible IDs get the available models.
	frames(1)
	var actor = layer.entries[source.id].actor
	check(is_equal_approx(actor._ages[0], now() - start) and actor._ages[1] >= actor.SLASH_DURATION,
		"Promotion after 0.30s must resume the first swing at contact age, even when the second strike was cancelled.")
	check(is_equal_approx(layer.blade_bar_clearance(source.id, now()), swing_clearance),
		"Switching to the model must keep the bars at the same height.")
	game.sim.units.reverse()
	frames(1)
	game.sim.units.reverse()
	frames(1)
	actor = layer.entries[source.id].actor
	check(actor._ages[0] >= actor.SLASH_DURATION and actor._ages[1] >= actor.SLASH_DURATION,
		"Promotion after 0.40s must leave both arms at rest.")
	game.sim.units.reverse()
	for unit in crowd:
		game.sim.units.erase(unit)
		game.sim.by_id.erase(unit.id)
	frames(1)

func check_particle_and_blink(stalker: Dictionary, target: Dictionary) -> void:
	var layer = host.stalkers
	var actor = layer.entries[stalker.id].actor
	var before: Dictionary = host.before_tick()
	var event := launch(stalker, target, 0, now())
	var weapon: Dictionary = game.sim.catalog.stalker.attack_modes[0]
	var due: float = event.time + stalker.pos.distance_to(target.pos) / float(weapon.delivery.speed)
	var native := {"id":77, "source_id":stalker.id, "kind":stalker.kind, "team":stalker.team, "weapon":weapon,
		"strike":0, "origin":stalker.pos, "pos":stalker.pos, "goal":target.pos, "target_id":target.id,
		"launch_time":event.time, "impact_time":due}
	game.sim.projectiles.append(native)
	var original := native.duplicate(true)
	check(deliver(event, before), "The Stalker should claim its native particle launch.")
	host.sync(view, 0.001)
	var key := [stalker.id, 0, event.time]
	if not layer.shots.has(key):
		check(false, "Missing tracked particle.")
		return
	var shot: Dictionary = layer.shots[key]
	var muzzle: Node3D = actor.muzzles[shot.side]
	var port := Vector2(muzzle.global_position.x, muzzle.global_position.z)
	check(shot.released and layer.owns_projectile(native) and shot.target_id == target.id and is_equal_approx(shot.impact_time, due),
		"The single visible bolt must follow its native target and delivery time.")
	check(port.distance_to(view.point(shot.origin)) < 1.0, "The Stalker particle must leave the live cannon socket.")
	var departure: Vector2 = stalker.pos
	var arrival := departure + Vector2(-6, 2)
	game.sim.tick += 1
	game.sim.teleports = {stalker.id:true}
	stalker.prev = departure
	stalker.pos = arrival
	var blink := {"type":"mobility", "team":stalker.team, "kind":stalker.kind, "from":departure, "to":arrival}
	check(deliver(blink, before), "A blink with no source_id should resolve from the teleporting unit and its pre-step snapshot.")
	for alpha in [0.0, 0.35, 0.75, 1.0]:
		game.accumulator = STEP * alpha
		host.sync(view, 0.001)
		check(Vector2(layer.entries[stalker.id].pos).is_equal_approx(arrival)
			and layer.display_position(stalker, alpha, game.sim.tick).is_equal_approx(arrival),
			"Neither the shared actor nor the fallback may walk through the space between blink endpoints.")
	var flash: Dictionary = layer._blinks.get(stalker.id, {})
	check(flash.get("from") == departure and flash.get("to") == arrival, "The blink should display both native endpoints.")
	check(view.point(shot.origin).distance_to(port) < 1.0 and native == original, "Teleporting must not drag or modify a released particle.")
	stalker.prev = arrival
	game.sim.teleports.clear()
	game.accumulator = STEP * 0.5
	game.paused = true
	var fixed_clock: float = host.clock
	var fixed_pose: Transform3D = muzzle.global_transform
	host.sync(view, 0.3)
	check(is_equal_approx(host.clock, fixed_clock) and muzzle.global_transform.is_equal_approx(fixed_pose),
		"Pausing must freeze the model during materialization.")
	game.paused = false
	# The tracked target has moved between launch and contact.
	target.prev = target.pos
	target.pos += Vector2(0.5, -0.4)
	game.sim.tick = ceili(due / STEP)
	var fraction := clampf(due / STEP - (float(game.sim.tick) - 1.0), 0.0, 1.0)
	native.goal = target.prev.lerp(target.pos, fraction)
	game.sim.projectiles.clear()
	deliver({"type":"attack_hit", "kind":stalker.kind, "mode":weapon.id, "team":stalker.team, "strike":0,
		"id":target.id, "source_id":stalker.id, "time":due, "amount":16}, host.before_tick())
	check(shot.hit and shot.hit_pos == native.goal, "The particle should register contact at the native impact point on the moving target.")
	frames(12)
	check(layer.shots.is_empty() and layer._blinks.is_empty(), "Particle and blink effects should expire.")

func remove_unit(unit: Dictionary) -> void:
	var before: Dictionary = host.before_tick()
	game.sim.units.erase(unit)
	game.sim.by_id.erase(unit.id)
	deliver({"type":"death", "id":unit.id, "team":unit.team, "pos":unit.pos}, before)

func toe_positions(actor) -> PackedVector3Array:
	var feet := PackedVector3Array()
	for leg in actor.legs:
		feet.append(leg.toe.global_position)
	return feet

func foot_drift(actor, planted: PackedVector3Array) -> float:
	var furthest := 0.0
	for i in planted.size():
		furthest = maxf(furthest, planted[i].distance_to(actor.legs[i].toe.global_position))
	return furthest

func check_stalker_aim_and_stride() -> void:
	var layer = host.stalkers
	var source := add_unit(31, "stalker", 0, Vector2(14, 9))
	var ground := add_unit(32, "roach", 1, Vector2(18, 10))
	var air := add_unit(33, "mutalisk", 1, Vector2(10, 8))
	frames(1)
	var actor = layer.entries[source.id].actor
	var planted := toe_positions(actor)
	var chassis: float = actor.heading
	source.attack_phase = "firing"
	for side in 2:
		var target := ground if side == 0 else air
		source.attack_target_id = target.id
		source.locked_target_id = target.id
		frames(2)
		var event := launch(source, target, 0, now())
		event.target_id = target.id
		check(deliver(event, host.before_tick()), "The Stalker should claim its ground and air releases.")
		host.sync(view, 0.001)
		var shot: Dictionary = layer.shots[[source.id, 0, event.time]]
		var muzzle: Node3D = actor.muzzles[side]
		var port := Vector2(muzzle.global_position.x, muzzle.global_position.z)
		var expected := Vector2(shot.origin).direction_to(target.pos)
		check(shot.side == side and port.distance_to(view.point(shot.origin)) < 0.5
			and expected.dot(Vector2(shot.direction).normalized()) >= 0.995,
			"Alternating ground and air releases must leave the selected barrel aimed at the target.")
		var drift := foot_drift(actor, planted)
		for frame in 8:
			frames(1)
			drift = maxf(drift, foot_drift(actor, planted))
		check(drift < 0.25 and absf(angle_difference(chassis, actor.heading)) < 0.001,
			"Stationary retargeting and recoil must leave all four toes and the chassis in place.")
	source.attack_phase = "idle"
	source.attack_target_id = 0
	source.locked_target_id = 0
	var old_phase: float = actor.walk_phase
	for frame in 8:
		source.prev = source.pos
		source.pos += Vector2.DOWN * 0.09
		frames(1)
	check(not is_equal_approx(old_phase, actor.walk_phase) and actor.heading > 0.7,
		"A real change in travel direction should advance the gait and turn the chassis.")
	source.prev = source.pos
	frames(10)
	planted = toe_positions(actor)
	frames(7)
	check(foot_drift(actor, planted) < 0.25, "A Stalker should settle on four stable contacts after travel.")
	# One last eastward move leaves the chassis facing mostly south. After
	# its actual translation ends, it completes that turn on grounded pairs.
	source.pos += Vector2.RIGHT * 0.08
	frames(1)
	source.prev = source.pos
	frames(2)
	var pivots := 0
	var planted_intervals := 0
	for frame in 24:
		planted = toe_positions(actor)
		var previous: float = actor.heading
		frames(1)
		if absf(angle_difference(previous, actor.heading)) > 0.001:
			pivots += 1
			var grounded := 0
			var supporting := 0
			for i in planted.size():
				var floor_y: float = actor.model_root.to_global(actor.legs[i].neutral).y
				if absf(actor.legs[i].toe.global_position.y - floor_y) < 0.25:
					grounded += 1
				if planted[i].distance_to(actor.legs[i].toe.global_position) < 0.25:
					supporting += 1
			check(grounded >= 2, "A chassis turn should keep a supporting diagonal on the ground.")
			if supporting >= 2:
				planted_intervals += 1
	# A 50ms sample can span the handoff between the two planted pairs.
	check(planted_intervals >= 2 and pivots > 0 and absf(actor.heading) < 0.15,
		"The turn should finish the movement heading while holding successive supporting feet in place.")
	for unit in [source, ground, air]:
		game.sim.units.erase(unit)
		game.sim.by_id.erase(unit.id)
	frames(1)

func check_sprite_only_stalker() -> void:
	var layer = host.stalkers.get_script().new("stalker")
	var source := add_unit(35, "stalker", 0, Vector2(12, 9))
	var target := add_unit(36, "mutalisk", 1, Vector2(9, 11))
	var sample := FallbackSample.new()
	sample.layer = layer
	sample.unit = source
	sample.game = game
	sample.alpha = 1.0
	game.accumulator = STEP
	root.add_child(sample)
	await process_frame
	await process_frame
	source.attack_target_id = target.id
	source.locked_target_id = target.id
	source.attack_phase = "firing"
	var phase_at_stop := 0.0
	for side in 2:
		source.prev = source.pos
		if side == 0:
			source.pos += Vector2.RIGHT * 0.21
		game.sim.tick += 1
		var event := launch(source, target, 0, now())
		event.target_id = target.id
		var weapon: Dictionary = game.sim.catalog.stalker.attack_modes[0]
		var native := {"id":80 + side, "source_id":source.id, "kind":"stalker", "team":0, "weapon":weapon,
			"strike":0, "pos":source.pos, "goal":target.pos, "target_id":target.id, "launch_time":event.time,
			"impact_time":event.time + source.pos.distance_to(target.pos) / float(weapon.delivery.speed)}
		game.sim.projectiles.append(native)
		check(layer.event(event, {}, game, host.clock) and layer.event(event, {}, game, host.clock),
			"A sprite-only Stalker must own the same native launch exactly once.")
		layer.sync(game, view, STEP, host.clock, 1.0)
		sample.queue_redraw()
		await process_frame
		await process_frame
		var step: Dictionary = layer._steps[source.id]
		var shot: Dictionary = layer.shots[[source.id, 0, event.time]]
		var socket: Transform2D = layer._flat_socket(step, step.aim, side)
		check(shot.released and shot.side == side and layer.owns_projectile(native) and layer.shots.size() == 1 and layer.entries.is_empty()
			and Vector2(shot.origin).is_equal_approx(source.pos + socket.origin * layer._diameter(game.sim))
			and Vector2(shot.direction).is_equal_approx(socket.x.normalized()),
			"The sprite and its single tracked bolt must use the same planted chassis, gait and firing port.")
		game.sim.projectiles.erase(native)
		if side == 0:
			check(step.action == &"move" and step.phase > 0.0, "Firing while moving must preserve the walking legs.")
			game.sim.tick += ceili(float(game.sim.catalog.stalker.attack_modes[0].interval) / STEP)
			layer.sync(game, view, STEP, host.clock, 1.0)
			sample.queue_redraw()
			await process_frame
			await process_frame
			phase_at_stop = layer._steps[source.id].phase
		else:
			check(step.action == &"settle" and is_equal_approx(step.phase, phase_at_stop) and is_zero_approx(step.heading),
				"The first stationary shot must land the last stride without resetting its feet or rotating toward the target.")
	sample.free()
	for unit in [source, target]:
		game.sim.units.erase(unit)
		game.sim.by_id.erase(unit.id)
	game.accumulator = STEP * 0.5

func check_detection_and_intercept() -> void:
	var walker = host.stalkers.get_script().new("stalker")
	var blades = host.vanguards.get_script().new("vanguard")
	var enemy := add_unit(71, "stalker", 1, Vector2(20, 11))
	var target := add_unit(72, "vanguard", 0, Vector2(16, 11))
	var weapon: Dictionary = game.sim.catalog.stalker.attack_modes[0]
	var cover_until: int = game.sim.tick + 40
	enemy.cloak_field_until_tick = cover_until
	enemy.attack_target_id = target.id
	target.locked_target_id = enemy.id
	var native := {"id":1071, "strike":0, "source_id":enemy.id, "kind":enemy.kind, "team":enemy.team,
		"weapon":weapon, "target_id":target.id, "goal":target.pos, "launch_time":now(), "impact_time":now() + 0.45}
	game.sim.projectiles.append(native)
	var fire := launch(enemy, target, 0, now())
	fire.projectile_id = native.id
	check(walker.event(fire, {}, game, host.clock) and walker.shots.is_empty() and not walker.show_native_projectile(native, game),
		"An undetected shot must have neither a recognizable bolt nor a generic native dot.")
	check(is_nan(walker._aim(target, game, target.pos, 1.0)) and blades._preparation_target(game, target, enemy.id).is_empty(),
		"Field cloaking must hide the aim and melee preparations for an undetected target.")

	var previous := enemy.duplicate()
	var arrival: Vector2 = enemy.pos + Vector2(-3, 1)
	var blink := {"type":"mobility", "team":enemy.team, "kind":enemy.kind, "from":enemy.pos, "to":arrival}
	enemy.pos = arrival
	game.sim.teleports[enemy.id] = true
	check(walker.event(blink, {71:previous}, game, host.clock) and walker._blinks.is_empty(),
		"An undetected blink must consume the fallback line and reveal neither endpoint.")
	var death := {"type":"death", "id":enemy.id, "team":enemy.team, "pos":arrival}
	walker.event(death, {71:enemy}, game, host.clock)
	check(not walker._flat_wrecks.has(enemy.id), "An undetected death must not leave an atlas wreck.")

	enemy.scan_revealed_until_tick = cover_until
	check(walker.event(blink, {71:previous}, game, host.clock) and walker._blinks[enemy.id].from == arrival,
		"Blinking into detection may show the landing without exposing the hidden departure.")
	var visible_before := enemy.duplicate()
	visible_before.pos = blink.from
	walker.reset()
	check(walker.event(blink, {71:visible_before}, game, host.clock) and walker._blinks[enemy.id].from == blink.from,
		"A scan covering both snapshots should show both blink endpoints.")
	check(not blades._preparation_target(game, target, enemy.id).is_empty(), "Scanning must restore target visibility.")

	game.fog = true
	check(not walker.event(fire, {71:visible_before}, game, host.clock) and walker.show_native_projectile(native, game) and walker.shots.is_empty(),
		"A visible, unrevealed shooter can only launch an anonymous bolt.")
	var intercept := {"type":"point_defense_intercept", "team":0, "projectile_kind":"stalker", "projectile_id":native.id}
	check(not walker.event(intercept, {}, game, host.clock) and not walker.show_native_projectile(native, game),
		"Intercepting an anonymous bolt must leave only the drone's own flash.")
	game.fog = false
	fire.target_id = target.id
	var key := [enemy.id, 0, now()]
	check(walker.event(fire, {71:visible_before}, game, host.clock) and walker.shots.has(key),
		"A scanned attacker should still use its baked cannon when the live rig is absent.")
	walker.event(intercept, {}, game, host.clock)
	check(walker.shots.is_empty() and walker._contacts.is_empty() and not walker.show_native_projectile(native, game),
		"Intercepting a recognized bolt must remove the projectile and queued contact, including without the 3D rig.")
	walker.event(death, {71:enemy}, game, host.clock)
	check(walker._flat_wrecks.has(enemy.id), "A death under scan should retain the fallback wreck.")
	game.sim.projectiles.erase(native)
	game.sim.teleports.erase(enemy.id)
	for unit in [enemy, target]:
		game.sim.units.erase(unit)
		game.sim.by_id.erase(unit.id)

func check_crowd_and_death(stalker: Dictionary, vanguard: Dictionary, target: Dictionary) -> void:
	var layer = host.stalkers
	var last: Dictionary
	for i in layer.MAX_LIVE:
		last = add_unit(100 + i, "stalker", 0, Vector2(12 + i % 8, 14 + floori(i / 8.0)))
	frames(1)
	check(layer.entries.size() == layer.MAX_LIVE and not host.has_model(last.id), "A visible unit over the model cap should use the atlas.")
	for kind in Sprites.PATHS:
		var sheet := load(Sprites.PATHS[kind]) as Texture2D
		var rows := ceili(float(Sprites.heading_cells(kind) * Sprites.DIRECTIONS) / Sprites.columns(kind))
		check(sheet != null and sheet.get_size() == Vector2(Sprites.columns(kind), rows) * Sprites.CELL,
			"The %s atlas must contain every action and heading in the runtime layout." % kind)
	last.prev -= Vector2(0.15, 0)
	var sample := FallbackSample.new()
	sample.layer = layer
	sample.unit = last
	sample.game = game
	root.add_child(sample)
	await process_frame
	await process_frame
	check(sample.sampled and layer._steps.has(last.id), "The capped unit's live snapshot should reach the fallback draw path.")
	var ports: Array[Vector2] = []
	var released: Dictionary
	for side in 2:
		var event := launch(last, target, 0, now())
		check(deliver(event, host.before_tick()), "An over-cap Stalker should claim its firing event.")
		var shot: Dictionary = layer.shots[[last.id, 0, event.time]]
		released = shot
		check(shot.socket_bound and shot.side == side, "The baked firing pose and projectile must select the same side.")
		ports.append(shot.origin)
		if side == 0:
			frames(ceili(float(game.sim.catalog.stalker.attack_modes[0].interval) / STEP))
			sample.queue_redraw()
			await process_frame
			await process_frame
			last.prev = last.pos
			last.pos += Vector2.RIGHT * 0.40
			frames(1)
			sample.queue_redraw()
			await process_frame
			await process_frame
			last.prev = last.pos
			frames(1)
	check(ports[0].distance_to(ports[1]) > 0.03, "Capped Stalkers must fire from two distinct cannon ports.")
	host.sync(view, 0.001)
	sample.queue_redraw()
	await process_frame
	await process_frame
	var step: Dictionary = layer._steps[last.id]
	var gait := floorf(float(step.phase) * 8.0) / 8.0
	var emitted: Vector2 = released.origin
	var shot_count: int = layer.shots.size()
	game.sim.units.erase(last)
	game.sim.units.push_front(last)
	host.sync(view, 0.0)
	var promoted = layer.entries[last.id].actor
	check(step.action == &"settle" and gait > 0.0 and is_equal_approx(promoted.walk_phase, gait)
		and promoted._shot_side == 1 and promoted._shot_age < promoted.RECOIL_TIME
		and released.released and Vector2(released.origin).is_equal_approx(emitted) and layer.shots.size() == shot_count,
		"Promotion mid-shot must restore the last landing and recoil without moving or duplicating the bolt.")
	sample.free()
	frames(10)
	game.sim.units.erase(last)
	game.sim.units.append(last)
	host.sync(view, 0.0)
	check(layer._steps[last.id].action == &"settle" and layer._steps[last.id].settle_age > 0.4,
		"A fully planted Stalker returning to the atlas must keep its landing age.")
	remove_unit(last)
	check(layer._flat_wrecks.has(last.id), "A capped unit should leave a timed sprite wreck.")
	remove_unit(stalker)
	remove_unit(vanguard)
	check(layer.entries[stalker.id].dead and host.vanguards.entries[vanguard.id].dead
		and not host.has_model(stalker.id) and not host.has_model(vanguard.id),
		"Both 3D walkers should relinquish their live IDs and play their death poses.")
	frames(60)
	check(not layer.entries.has(stalker.id) and not host.vanguards.entries.has(vanguard.id) and layer._flat_wrecks.is_empty(),
		"Both actor wrecks and the capped sprite wreck should finish and release their entries.")

func run() -> void:
	game.sim.catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units
	game.sim.teleports = {}
	game.fog = false
	var vanguard := add_unit(1, "vanguard", 0, Vector2(13, 8))
	var stalker := add_unit(2, "stalker", 0, Vector2(10, 8))
	var target := add_unit(3, "roach", 1, Vector2(14, 8))
	vanguard.attack_target_id = target.id
	stalker.attack_target_id = target.id
	game.medivac_visual = host
	host.game = game
	root.add_child(host)
	host.sync(view, STEP)
	if not host.has_model(stalker.id) or not host.has_model(vanguard.id):
		check(false, "Import the two game rigs before running the walker visual smoke.")
	else:
		check_preparation(target)
		check_attack_rates(target)
		check_interpolated_contacts(target)
		check_blades(vanguard, target)
		check_blade_promotion(target)
		check_particle_and_blink(stalker, target)
		check_stalker_aim_and_stride()
		await check_sprite_only_stalker()
		check_detection_and_intercept()
		await check_crowd_and_death(stalker, vanguard, target)
	host.reset()
	host.free()
	if not failed:
		print("Protoss walker poses, event ownership, blink, fallback and wrecks verified.")
	quit(1 if failed else 0)
