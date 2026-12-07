extends SceneTree
## Synthetic snapshots and weapon events in the real battlefield presentation host.
## godot --headless --script res://tests/cyclone_banshee_visual_smoke.gd

const Host = preload("res://scripts/visuals/medivac_3d.gd")
const ViewFixture = preload("res://tests/mech_visual_smoke.gd")
const Flight = preload("res://scripts/skills/services/projectile_service.gd")
const RATE := 20

class Snapshot:
	extends RefCounted
	var catalog: Dictionary
	var units: Array = []
	var by_id: Dictionary = {}
	var projectiles: Array = []
	var active_beams: Array = []
	var skill_areas: Array = []
	var rules := {"tick_rate": RATE}
	var finished := false
	var tick := 20
	var detected := false

	func is_cloaked(unit: Dictionary) -> bool:
		return unit.get("cloaked", false) or tick < int(unit.get("cloak_field_until_tick", 0))

	func is_visible_to(team: int, target: Dictionary) -> bool:
		return target.team == team or not is_cloaked(target) or detected or tick < int(target.get("scan_revealed_until_tick", 0))

class Game:
	extends RefCounted
	var sim := Snapshot.new()
	var started := true
	var paused := false
	var backgrounded := false
	var help_open := false
	var economy_open := false
	var setup_open := false
	var accumulator := 0.0
	var fog := false

	func _hidden_team(team: int) -> bool:
		return fog and team == 1

	func _unit_visible(unit: Dictionary, require_revealed: bool = true) -> bool:
		return (not require_revealed or not _hidden_team(unit.team)) and sim.is_visible_to(0, unit)

	func _camera_rect() -> Rect2:
		return Rect2(0, 0, 40, 24)

var host = Host.new()
var game := Game.new()
var view := ViewFixture.FixtureView.new()
var failures: Array[String] = []
var serial := 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)

func _unit(id: int, kind: String, team: int, pos: Vector2) -> Dictionary:
	return {"id": id, "kind": kind, "team": team, "pos": pos, "prev": pos, "hp": 100.0}

func _roster(units: Array) -> void:
	game.sim.units = units
	game.sim.by_id.clear()
	for unit in units:
		game.sim.by_id[unit.id] = unit

func _time() -> float:
	return float(game.sim.tick - 1) / RATE + game.accumulator

func _sample(time: float) -> void:
	game.sim.tick = floori(time * RATE) + 1
	game.accumulator = time - float(game.sim.tick - 1) / RATE
	host.sync(view, 1.0 / RATE)

func _clear() -> void:
	host.reset()
	game.fog = false
	game.sim.detected = false
	game.sim.projectiles.clear()
	_roster([])

func _shot(source: Dictionary, target: Dictionary, mode_index: int, strike: int, when: float) -> Dictionary:
	var weapon: Dictionary = game.sim.catalog[source.kind].attack_modes[mode_index]
	var distance: float = source.pos.distance_to(target.pos)
	var due := when + Flight.flight_seconds(weapon.delivery, distance)
	serial += 1
	var native := {"id": serial, "kind": source.kind, "source_id": source.id, "team": source.team,
		"target_id": target.id, "weapon": weapon, "origin": source.pos, "pos": source.pos, "goal": target.pos,
		"strike": strike, "launch_time": when, "impact_time": due, "flight_distance": distance}
	var event := {"type": "attack", "kind": source.kind, "source_id": source.id, "team": source.team,
		"target_id": target.id, "from": source.pos, "to": target.pos, "mode": weapon.id, "strike": strike,
		"time": when, "splash": 0.0, "projectile": true, "projectile_id": serial}
	return {"event": event, "native": native, "key": [source.id, strike, when]}

func _send(layer, shot: Dictionary, before: Dictionary) -> bool:
	host.events([shot.event], before)
	return layer.event(shot.event, before, game, host.clock)

func _attack(kind: String, mode: int, target_kind: String) -> void:
	_clear()
	var source := _unit(11, kind, 0, Vector2(6, 12))
	var victim := _unit(12, target_kind, 1, Vector2(11, 12))
	source.attack_target_id = victim.id
	source.locked_target_id = victim.id
	source.weapon_index = mode
	_roster([source, victim])
	_sample(1.0)
	var layer = host.banshees if kind == "banshee" else host.cyclones
	var label: String = game.sim.catalog[kind].attack_modes[mode].id
	if not host.has_model(source.id):
		_expect(false, label + " should have a live actor in the shared 3D viewport")
		return
	_expect(layer.entries[source.id].actor.get_viewport() == host.viewport, label + " used the wrong viewport")
	var shot := _shot(source, victim, mode, 0, _time())
	var untouched: Dictionary = shot.native.duplicate(true)
	game.sim.projectiles.append(shot.native)
	var before: Dictionary = host.before_tick()
	_expect(_send(layer, shot, before) and _send(layer, shot, before), label + " should claim a repeat launch")
	host.sync(view, 0.0)
	if not layer.shots.has(shot.key):
		_expect(false, label + " missing launch")
		return
	var flight: Dictionary = layer.shots[shot.key]
	var actor = layer.entries[source.id].actor
	var port: Vector2 = actor.muzzle_screen_offset(label, flight.side)
	var diameter: float = game.sim.catalog[kind].size[0]
	_expect(Vector2(flight.origin).distance_to(source.pos + port * diameter) < 0.005,
		label + " should release from the actual recoil socket")
	_expect(flight.released and layer.shots.size() == 1 and not layer.show_native_projectile(shot.native, game),
		label + " should draw one projectile in place of its native dot")
	_expect(shot.native == untouched and is_equal_approx(flight.impact_time, shot.native.impact_time),
		label + " must preserve flight data and the accelerated arrival time")
	if kind == "banshee":
		var first_origin: Vector2 = flight.origin
		var offsets: Array = game.sim.catalog[kind].attack_modes[mode].strike_offsets
		var second_time := _time() + float(offsets[1]) - float(offsets[0])
		_sample(second_time)
		_expect(layer.shots.size() == 1, "A second Backlash rocket must await its own attack event")
		var second := _shot(source, victim, mode, 1, second_time)
		game.sim.projectiles.append(second.native)
		_send(layer, second, host.before_tick())
		host.sync(view, 0.0)
		if layer.shots.has(second.key):
			var second_flight: Dictionary = layer.shots[second.key]
			_expect(second_flight.side != flight.side and first_origin.distance_to(second_flight.origin) > 0.05,
				"The two Backlash strikes should come from opposite physical pods")
			_expect(layer.shots.size() == 2 and not layer.show_native_projectile(second.native, game),
				"Both Backlash strikes should own their native projectile")
		else:
			_expect(false, "Second Backlash event missing")
	# Contact is a separate event. The incoming projectile can follow a moving target.
	shot.native.goal += Vector2(0.0, 0.4)
	var hit := {"type": "attack_hit", "id": victim.id, "source_id": source.id, "kind": kind,
		"team": source.team, "mode": label, "strike": 0, "time": shot.native.impact_time}
	layer.event(hit, host.before_tick(), game, host.clock)
	_expect(flight.hit and Vector2(flight.hit_pos).is_equal_approx(shot.native.goal), label + " missed native contact")
	_sample(float(shot.native.impact_time) + 1.0)
	_expect(layer.shots.is_empty(), label + " should retire spent shot records")

func _visibility_and_interruption() -> void:
	_clear()
	var source := _unit(30, "banshee", 1, Vector2(12, 8))
	var victim := _unit(31, "rifle", 0, Vector2(8, 8))
	source.cloaked = true
	source.attack_target_id = victim.id
	_roster([source, victim])
	_sample(3.0)
	var layer = host.banshees
	var hidden := _shot(source, victim, 0, 0, _time())
	game.sim.projectiles.append(hidden.native)
	_send(layer, hidden, host.before_tick())
	_expect(not host.has_model(source.id) and layer.shots.is_empty() and not layer.show_native_projectile(hidden.native, game),
		"An undetected enemy must not disclose the Banshee, launcher or native dot")
	# A bunker scan reveals a cloaked unit without lifting the cloak itself.
	source.scan_revealed_until_tick = 80
	_sample(3.1)
	_expect(not layer.show_native_projectile(hidden.native, game), "Revealing the shooter must not expose its old hidden rocket")
	if not host.has_model(source.id):
		_expect(false, "A detected Banshee should regain a 3D actor")
		return
	var actor = layer.entries[source.id].actor
	var live := _shot(source, victim, 0, 0, _time())
	game.sim.projectiles.append(live.native)
	var before: Dictionary = host.before_tick()
	_send(layer, live, before)
	host.sync(view, 0.0)
	var clock_before: float = host.clock
	var rotor := actor.find_child("RotorP", true, false) as Node3D
	var at_pause := rotor.global_transform
	game.paused = true
	host.sync(view, 0.1)
	game.paused = false
	_expect(is_equal_approx(clock_before, host.clock) and rotor.global_transform.is_equal_approx(at_pause),
		"Pause should freeze the presentation clock and the visible Banshee")
	_roster([victim])
	var death := {"type": "death", "id": source.id, "team": source.team, "pos": source.pos}
	host.events([death], before)
	layer.event(death, before, game, host.clock)
	_sample(3.23)
	_expect(not host.has_model(source.id) and layer.shots.size() == 1 and layer.owns_projectile(live.native),
		"Death between the two strikes should preserve the airborne rocket and suppress the unlaunched second one")
	_sample(4.3)
	_expect(layer.shots.is_empty(), "An interrupted Backlash sequence should finish cleanly")
	source.cloaked = false
	game.fog = true
	_roster([source, victim])
	_sample(4.4)
	_expect(not host.has_model(source.id), "The hidden opposing team should not reveal its Banshee")
	var anonymous := _shot(source, victim, 0, 0, _time())
	game.sim.projectiles.append(anonymous.native)
	_send(layer, anonymous, host.before_tick())
	_expect(layer.shots.is_empty() and layer.show_native_projectile(anonymous.native, game),
		"A concealed team should retain only its anonymous native projectile")
	var intercepted := {"type": "point_defense_intercept", "projectile_kind": "banshee",
		"projectile_id": anonymous.native.id, "source_id": victim.id, "team": victim.team}
	_expect(not layer.event(intercepted, host.before_tick(), game, host.clock)
		and not layer.show_native_projectile(anonymous.native, game),
		"Intercepting an anonymous round should remove the dot and leave the drone beam to the battlefield")


func _point_defense(kind: String, sprite_only: bool) -> void:
	_clear()
	var layer = host.banshees if kind == "banshee" else host.cyclones
	var saved_rig = layer.model
	if sprite_only:
		layer.model = null
	var source := _unit(61, kind, 0, Vector2(8, 12))
	var target := _unit(62, "rifle", 1, Vector2(11, 12))
	var wingman := _unit(63, kind, 0, Vector2(8, 13))
	_roster([source, wingman, target])
	_sample(6.0)
	var before: Dictionary = host.before_tick()
	var removed := _shot(source, target, 0, 0, _time())
	var kept := _shot(wingman, target, 0, 0, _time())
	# A shot intercepted in the launch tick has already left the native list.
	game.sim.projectiles.append(kept.native)
	_send(layer, removed, before)
	_send(layer, removed, before)
	_send(layer, kept, before)
	_expect(layer.shots.size() == 2, kind + " should own both distinct launches and deduplicate the repeated event")
	var intercepted := {"type": "point_defense_intercept", "source_id": 91, "team": 1,
		"projectile_kind": kind, "projectile_id": removed.native.id, "from": target.pos, "to": source.pos}
	for i in 2:
		_expect(not layer.event(intercepted, before, game, host.clock),
			"The point-defense drone's beam belongs to the battlefield")
	_expect(not layer.shots.has(removed.key) and layer.owns_projectile(kept.native),
		kind + " interception must remove only the matching projectile even without a rig or native entry")
	_expect(not layer._recent_fire.has(source.id), "An intercepted launch retired before release drew a muzzle")
	_sample(6.025)
	_expect(layer._recent_fire.has(wingman.id) and not layer._recent_fire.has(source.id),
		"The unaffected launcher alone should fire on its release")
	layer.model = saved_rig

func _wrong_target(kind: String, mode: int, victim_kind: String) -> void:
	_clear()
	var source := _unit(50, kind, 0, Vector2(6, 4))
	var victim := _unit(51, victim_kind, 1, Vector2(10, 4))
	_roster([source, victim])
	_sample(5.0)
	var layer = host.cyclones if kind == "cyclone" else host.banshees
	var invalid := _shot(source, victim, mode, 0, _time())
	game.sim.projectiles.append(invalid.native)
	_expect(_send(layer, invalid, host.before_tick()) and layer.shots.is_empty() and not layer.show_native_projectile(invalid.native, game),
		"Wrong target layer must suppress the " + String(invalid.event.mode) + " effect and native dot")


func _capacity(kind: String) -> void:
	_clear()
	var layer = host.banshees if kind == "banshee" else host.cyclones
	var target := _unit(100, "rifle", 1, Vector2(12, 10))
	var units := [target]
	for i in range(layer.MAX_LIVE + 1):
		units.append(_unit(200 + i, kind, 0, Vector2(7 + i % 5, 8 + i / 5)))
	var overflow: Dictionary = units.back()
	target.pos = overflow.pos + Vector2.RIGHT * 2.0
	target.prev = target.pos
	_roster(units)
	_sample(7.0)
	overflow.attack_target_id = target.id
	_expect(layer.entries.size() == layer.MAX_LIVE and not host.has_model(overflow.id), kind + " model budget")
	var shot := _shot(overflow, target, 0, 0, _time())
	game.sim.projectiles.append(shot.native)
	_send(layer, shot, host.before_tick())
	host.sync(view, 0.0)
	_expect(layer.shots.has(shot.key) and layer.owns_projectile(shot.native) and not host.has_model(overflow.id),
		kind + " overflow shot should use the 2D launcher without spending a 3D slot")
	if layer.shots.has(shot.key):
		var flight: Dictionary = layer.shots[shot.key]
		var reference = layer.entries[units[1].id].actor
		var port: Vector2 = reference.muzzle_screen_offset(shot.event.mode, flight.side)
		var diameter: float = game.sim.catalog[kind].size[0]
		_expect(Vector2(flight.origin).distance_to(overflow.pos + port * diameter) < 0.10,
			kind + " fallback should launch within a tenth of a map cell of the authored port")
		# Cross the 3D budget in both directions while this round is still in flight.
		var original_port: Vector2 = flight.origin
		units.erase(overflow)
		units.insert(1, overflow)
		_roster(units)
		_sample(7.02)
		_expect(host.has_model(overflow.id), kind + " should regain its 3D actor during recoil")
		units.erase(overflow)
		units.append(overflow)
		_roster(units)
		_sample(7.04)
		_expect(not host.has_model(overflow.id) and layer.shots.size() == 1
			and flight.released and original_port.is_equal_approx(flight.origin),
			kind + " changing detail during recoil must preserve the launched round and its original port")

func _run() -> void:
	game.sim.catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units
	host.game = game
	root.add_child(host)
	_attack("cyclone", 0, "rifle")
	_attack("cyclone", 1, "banshee")
	_attack("banshee", 0, "rifle")
	_visibility_and_interruption()
	_wrong_target("banshee", 0, "mutalisk")
	_wrong_target("cyclone", 0, "mutalisk")
	_wrong_target("cyclone", 1, "rifle")
	_point_defense("banshee", false)
	_point_defense("cyclone", true)
	_capacity("banshee")
	_capacity("cyclone")
	host.free()
	for failure in failures:
		printerr("FAIL ", failure)
	print("Cyclone and Banshee presentation snapshots: ", failures.size(), " failures")
	quit(0 if failures.is_empty() else 1)
