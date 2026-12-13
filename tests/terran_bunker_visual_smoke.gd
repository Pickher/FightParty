## Check real bunker attacks through the shared presentation with an unobserved twin simulation.
extends SceneTree
const Simulation = preload("res://scripts/battle_sim.gd")
const Visual = preload("res://scripts/visuals/medivac_3d.gd")
const Catalog = preload("res://scripts/catalog.gd")
const KIND := "terran_bunker"
const DUMMY := {"name":"Target","symbol":"?","race":"terran","status":"ready","cost":100,"hp":20000,"armor_type":"heavy","armor":0,"damage":0,"interval":1.0,"range":1.0,"speed":0.0,"splash":0,"size":[1.0,1.0],"collision_radius":0.5,"color":"7ed8ed","role":"Test","counter":"Test","layer":"ground","target_layers":["ground"],"sc2":"Test","attack_duration":0.10}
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
var control
var visual := Visual.new()
var checks := 0
var failures := 0
var launches := {}
var flash_sides := {}
var impacts := 0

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
	check(events == original and events == expected and game.sim.projectiles == control.projectiles, "presentation leaves native events and projectiles intact")
	var layer = visual.terran_bunkers
	for event: Dictionary in events:
		if event.get("kind") != KIND or event.get("source_id") != cannon_id:
			continue
		if event.type == "attack":
			launches[event.mode] = int(launches.get(event.mode, 0)) + 1
			var show_shell := str(event.mode) == "garrison_marauder"
			check(bool(event.projectile) == show_shell, "only the garrison Marauder has travel time")
			check(layer.shots.has(event.projectile_id) == show_shell, "exactly one grenade visual per native grenade; no gun tracers")
			if show_shell:
				var s: Dictionary = layer.shots[event.projectile_id]
				check(s.origin.distance_to(event.from) > 0.15, "grenade exits fixed hull instead of center")
		elif event.type == "attack_hit" and event.mode == "garrison_marauder":
			impacts += 1
	for frame in range(3):
		visual.sync(view, 1.0/60.0)
		if layer.has_model(cannon_id):
			var e: Dictionary = layer.entries[cannon_id]
			for i in range(2):
				if e.flashes[i].visible:
					flash_sides[i] = true

func run() -> void:
	Catalog.extra_units = {"dummy":DUMMY}
	game.sim = Simulation.new(42, {"structures":false})
	control = Simulation.new(42, {"structures":false})
	visual.game = game
	root.add_child(visual)
	var layer = visual.terran_bunkers
	check(layer.model != null, "new bunker imports with yaw node and both flashes")
	if failures:
		quit(1)
		return
	var own := pairs(0, KIND, SITE)
	var enemy := pairs(1, KIND, SITE + Vector2(18,0))
	var id: int = own[0].id
	visual.sync(view, 0.016)
	check(layer.has_model(id) and not layer.has_model(enemy[0].id), "own model rendered, undisclosed enemy model hidden")
	var e: Dictionary = layer.entries[id]
	var base := e.actor.find_child("BunkerBase", true, false) as Node3D
	var base_transform := base.global_transform
	var first := pairs(1, "dummy", SITE + Vector2(7.5,0))
	step(id)
	check(int(launches.get("garrison_marauder", 0)) == 2 and layer.shots.size() == 2, "both simultaneous grenade launchers are preserved")
	check(flash_sides.is_empty() and not launches.has("shrike_turret") and not launches.has("garrison_rifle"), "grenade-only target does not turn on the Shrike flash")
	var ids: Array = layer.shots.keys()
	layer.observe([{"type":"point_defense_intercept","projectile_kind":KIND,"projectile_id":ids[0]}], {}, game)
	check(not layer.shots.has(ids[0]) and layer.shots.has(ids[1]), "interception cancels only that grenade's visual")
	# Restore the diagnostic-only interception before continuing the real fixture.
	layer._register({"from":SITE,"to":first[0].pos,"time":0.0,"projectile_id":ids[0],"source_id":id,"target_id":first[0].id,"team":0}, game.sim.projectiles[0], game)
	for unit in first:
		unit.pos = SITE + Vector2(4,0)
		unit.prev = unit.pos
	for i in range(16):
		step(id)
	check(int(launches.get("shrike_turret", 0)) > 0 and int(launches.get("garrison_rifle", 0)) > 0 and flash_sides.size() == 2,
		"rifles stay unanimated and the Shrike alternates muzzle flashes across shots")
	check(absf(angle_difference(e.pivot.rotation.y, PI*0.5)) < 0.06 and base.global_transform.is_equal_approx(base_transform), "eastward attack leaves hull fixed")
	for unit in first:
		unit.pos = SITE + Vector2(0,-4)
		unit.prev = unit.pos
	for i in range(10):
		step(id)
	check(absf(angle_difference(e.pivot.rotation.y, PI)) < 0.06 and base.global_transform.is_equal_approx(base_transform), "northward retarget rotates only the head")
	for i in range(12):
		if not game.sim.projectiles.is_empty():
			break
		step(id)
	check(not game.sim.projectiles.is_empty(), "grenade in flight at removal")
	for unit in own:
		unit.hp = 0
	var previous_impacts := impacts
	for i in range(18):
		step(id)
	check(not layer.has_model(id) and impacts > previous_impacts, "destroyed hull is removed while existing grenades still hit")
	check(layer.shots.is_empty(), "flight and impact visuals are retired")
	visual.reset()
	check(layer.entries.is_empty() and layer.shots.is_empty(), "world reset releases presentation state")
	print("Terran bunker presentation: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
