## Real BattleSim launches/destruction through the shared battle presentation.
extends SceneTree
const Simulation = preload("res://scripts/battle_sim.gd")
const Visual = preload("res://scripts/visuals/medivac_3d.gd")
const KIND := "protoss_photon_cannon"
const SITE := Vector2(98,59)

class Game:
	extends RefCounted
	var sim
	var accumulator := 0.025
	var started := true
	var paused := false
	var backgrounded := false
	var help_open := false
	var economy_open := false
	var setup_open := false
	func _camera_rect() -> Rect2:
		return Rect2(76,44,44,30)
	func _hidden_team(team: int) -> bool:
		return team != 0 and not sim.revealed
	func _unit_visible(unit: Dictionary, require_revealed: bool = true) -> bool:
		return (not require_revealed or not _hidden_team(unit.team)) and sim.is_visible_to(0, unit)

class View:
	extends RefCounted
	func viewport_size() -> Vector2:
		return Vector2(880,600)
	func point(p: Vector2) -> Vector2:
		return (p - Vector2(76,44)) * 20.0
	func pixels(value: float) -> float:
		return value * 20.0

var game := Game.new()
var view := View.new()
var control = Simulation.new(42, {"structures":false})
var visual := Visual.new()
var checks := 0
var failures := 0
var directions: Array[float] = []
var projectile_ids := {}
var seen_flash := false
var destroy_events := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: " + label)

func _initialize() -> void:
	call_deferred("run")

func pairs(team: int, kind: String, pos: Vector2) -> Array:
	return [game.sim.spawn_unit(team, kind, pos), control.spawn_unit(team, kind, pos)]

func step(cannon_id: int) -> void:
	var before := visual.before_tick()
	var events: Array = game.sim.step()
	var expected: Array = control.step()
	var original := events.duplicate(true)
	visual.events(events, before)
	check(events == original and events == expected and game.sim.projectiles == control.projectiles, "presentation leaves events and projectiles intact")
	for event: Dictionary in events:
		if event.type == "attack" and event.kind == KIND:
			check(not projectile_ids.has(event.projectile_id), "one native projectile per launch")
			projectile_ids[event.projectile_id] = true
			directions.append(-Vector2(event.to - event.from).angle())
		if event.type == "structure_destroyed" and event.kind == KIND:
			destroy_events += 1
	for frame in range(3):
		visual.sync(view, 1.0/60.0)
		if visual.photon_cannons.has_model(cannon_id):
			var e: Dictionary = visual.photon_cannons.entries[cannon_id]
			var flash := e.actor.find_child("MuzzleFlash", true, false) as MeshInstance3D
			if flash.visible:
				seen_flash = true
				check(absf(angle_difference(e.pivot.rotation.y, directions.back())) < 0.06, "flash points toward the projectile's actual launch direction")

func run() -> void:
	game.sim = Simulation.new(42, {"structures":false})
	visual.game = game
	root.add_child(visual)
	check(visual.photon_cannons.model != null, "animated cannon imported")
	if failures:
		quit(1)
		return
	var own := pairs(0, KIND, SITE)
	var enemy := pairs(1, KIND, SITE + Vector2(15,0))
	var id: int = own[0].id
	visual.sync(view, 0.016)
	check(visual.photon_cannons.has_model(id), "own cannon represented")
	check(not visual.photon_cannons.has_model(enemy[0].id), "enemy cannon concealed before race disclosure")
	var e: Dictionary = visual.photon_cannons.entries[id]
	var base := e.actor.find_child("CannonBase", true, false) as Node3D
	var base_before := base.transform
	var first := pairs(1, "rifle", SITE + Vector2(7,0))
	for i in range(15):
		step(id)
	check(seen_flash and not directions.is_empty() and absf(directions[0]) < 0.2, "first target seen and fired on to the east")
	check(first[0].hp <= 0 and first[1].hp <= 0, "native damage still kills the first rifle")
	check(base.transform.is_equal_approx(base_before), "firing does not move the base")

	var second := pairs(1, "rifle", SITE + Vector2(0,-8))
	var n := directions.size()
	for i in range(5):
		step(id)
		if directions.size() > n:
			break
	check(directions.size() > n and directions.back() > 1.4 and directions.back() < 1.8, "next shot is directed at a different target")
	check(absf(angle_difference(e.pivot.rotation.y, directions.back())) > 0.02, "large change is not snapped during the first simulation step")
	for i in range(3):
		step(id)
	check(absf(angle_difference(e.pivot.rotation.y, directions.back())) < 0.06, "emitter settles on new direction")
	check(base.transform.is_equal_approx(base_before), "retarget still leaves the base fixed")

	# Kill the cannon while its shots are still travelling.
	check(game.sim.projectiles.any(func(p): return p.source_id == id), "native shot airborne at cannon death")
	for unit in own:
		unit.hp = 0
	step(id)
	check(destroy_events == 1 and not visual.photon_cannons.has_model(id) and visual.photon_cannons.entries[id].dead, "one wreck remains after the real destruction event")
	var last_yaw: float = e.pivot.rotation.y
	var age: float = e.player.current_animation_position
	game.paused = true
	visual.sync(view, 0.1)
	check(is_equal_approx(e.player.current_animation_position, age), "pause freezes destruction")
	game.paused = false
	check(is_equal_approx(e.pivot.rotation.y, last_yaw), "wreck preserves facing")
	for i in range(26):
		step(id)
	check(second[0].hp < 55 and second[0].hp == second[1].hp, "airborne projectile still damages target after the tower dies")
	check(not visual.photon_cannons.entries.has(id), "finished wreck is cleaned up")
	visual.reset()
	check(visual.photon_cannons.entries.is_empty(), "world reset releases the layer")
	print("Photon cannon presentation: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
