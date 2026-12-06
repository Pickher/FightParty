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

	func _draw() -> void:
		layer.draw_fallback(self, Vector2(32, 32), 12.0, 1.0, unit, game, 0.5)
		sampled = true

var game := Fixture.FixtureGame.new()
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

func check_crowd_and_death(stalker: Dictionary, vanguard: Dictionary, target: Dictionary) -> void:
	var layer = host.stalkers
	var last: Dictionary
	for i in layer.MAX_LIVE:
		last = add_unit(100 + i, "stalker", 0, Vector2(12 + i % 8, 14 + floori(i / 8.0)))
	frames(1)
	check(layer.entries.size() == layer.MAX_LIVE and not host.has_model(last.id), "A visible unit over the model cap should use the atlas.")
	for kind in Sprites.PATHS:
		var sheet := load(Sprites.PATHS[kind]) as Texture2D
		var rows := ceili(float(Sprites.heading_cells(kind) * Sprites.DIRECTIONS) / Sprites.COLUMNS)
		check(sheet != null and sheet.get_size() == Vector2(Sprites.COLUMNS, rows) * Sprites.CELL,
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
	sample.free()
	var ports: Array[Vector2] = []
	for side in 2:
		var event := launch(last, target, 0, now())
		check(deliver(event, host.before_tick()), "An over-cap Stalker should claim its firing event.")
		var shot: Dictionary = layer.shots[[last.id, 0, event.time]]
		check(shot.socket_bound and shot.side == side, "The baked firing pose and projectile must select the same side.")
		ports.append(shot.origin)
		if side == 0:
			frames(ceili(float(game.sim.catalog.stalker.attack_modes[0].interval) / STEP))
	check(ports[0].distance_to(ports[1]) > 0.03, "Capped Stalkers must fire from two distinct cannon ports.")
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
		check_blades(vanguard, target)
		check_blade_promotion(target)
		check_particle_and_blink(stalker, target)
		await check_crowd_and_death(stalker, vanguard, target)
	host.reset()
	host.free()
	if not failed:
		print("Protoss walker poses, event ownership, blink, fallback and wrecks verified.")
	quit(1 if failed else 0)
