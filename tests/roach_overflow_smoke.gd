extends SceneTree
## Exercise the real battle canvas across the former 32-Roach boundary.
const Sim = preload("res://scripts/battle_sim.gd")

class ProbeCanvas extends "res://scripts/battle_view.gd":
	var markers: Array[Vector2] = []
	var draws := 0

	func _draw() -> void:
		markers.clear()
		super._draw()
		draws += 1

	func _draw_roach_burrow_marker(p: Vector2, dimensions: Vector2, color: Color, opacity: float) -> void:
		markers.append(p)
		super._draw_roach_burrow_marker(p,dimensions,color,opacity)

var failed := false
var game
var canvas: ProbeCanvas

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if condition:return
	failed = true
	printerr("ROACH OVERFLOW FAIL: " + message)

func frame() -> void:
	var before := canvas.draws
	canvas.queue_redraw()
	await process_frame
	await process_frame
	check(canvas.draws > before, "battle canvas was drawn")

func buried(unit: Dictionary) -> void:
	unit.burrowed = true
	unit.burrow_phase = "buried"

func run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	if DisplayServer.get_name() == "headless":game.speaker.stream = null
	game.set_process(false)
	game.setup_open = false
	game.started = true
	game.sim = Sim.new(42,{"races":["protoss","zerg"],"structures":false})
	game.sim.revealed = true
	game.sim.tick = 30
	game.camera_center = Vector2(98,59)
	game.camera_zoom = 1.75
	var previous_canvas = game.battle_viewport.get_child(0)
	game.battle_viewport.remove_child(previous_canvas)
	previous_canvas.free()
	canvas = ProbeCanvas.new()
	canvas.game = game
	game.battle_viewport.add_child(canvas)

	var sim = game.sim
	var anchor: Vector2 = game.camera_center
	var covered: Dictionary
	for i in range(32):
		var unit: Dictionary = sim.spawn_unit(i%2,"roach",anchor+Vector2((float(i%8)-3.5)*2.0,(floori(i/8.0)-1.5)*2.0))
		if i == 0:
			covered = unit
			buried(unit)
	await frame()
	var layer = game.medivac_visual.swarm_units
	check(layer.entries.size()==32 and layer.has_model(covered.id) and layer.entries[covered.id].soil != null,
			"32 Roaches use the existing 3D rigs, including 3D soil")
	check(canvas.markers.is_empty(), "no 2D soil with a 3D rig")

	var extra: Dictionary = sim.spawn_unit(0,"roach",anchor+Vector2(9,0))
	await frame()
	check(layer.has_model(extra.id) and layer.entries[extra.id].actor.shell.visible and canvas.markers.is_empty(),
			"the 33rd surface Roach has a visible 3D shell")
	buried(extra)
	await frame()
	check(layer.has_model(extra.id) and not layer.entries[extra.id].actor.shell.visible
			and layer.entries[extra.id].soil != null and canvas.markers.is_empty(),
			"the 33rd buried Roach shows only 3D soil")
	extra.burrowed = false
	extra.burrow_phase = "emerging"
	extra.burrow_duration_ticks = 16
	extra.burrow_until_tick = sim.tick+7
	await frame()
	check(layer.has_model(extra.id) and layer.entries[extra.id].actor.shell.visible
			and layer.entries[extra.id].soil != null and layer.entries[extra.id].soil._dust.visible_instance_count > 0
			and canvas.markers.is_empty(),
			"emergence reanimates the settled soil and reveals the shell")
	extra.burrow_phase = "surface"
	await frame()
	check(layer.has_model(extra.id) and layer.entries[extra.id].soil == null,
			"surfacing releases the soil")

	var enemy: Dictionary = sim.spawn_unit(1,"roach",anchor+Vector2(11,0))
	buried(enemy)
	await frame()
	check(not sim.is_visible_to(0,enemy) and not layer.has_model(enemy.id) and canvas.markers.is_empty(),
			"no enemy soil or 3D actor without detection")
	var detector: Dictionary = sim.spawn_unit(0,"observer",enemy.pos+Vector2(2,0))
	await frame()
	check(sim.is_visible_to(0,enemy) and layer.has_model(enemy.id) and layer.entries[enemy.id].soil != null
			and canvas.markers.is_empty(), "detection reveals enemy 3D soil past the old cap")
	game.sim.revealed = false
	await frame()
	check(sim.is_visible_to(0,enemy) and not layer.has_model(enemy.id) and canvas.markers.is_empty(),
			"keep unrevealed faction anonymous")
	game.sim.revealed = true
	await frame()
	check(layer.has_model(enemy.id), "detected enemy regains its rig on reveal")
	detector.pos = Vector2(30,30)
	detector.prev = detector.pos
	await frame()
	check(not sim.is_visible_to(0,enemy) and not layer.has_model(enemy.id) and canvas.markers.is_empty(),
			"no residual enemy soil after detector loss")

	game.medivac_visual.ready_model = false
	await frame()
	check(canvas.markers == [canvas.point(covered.pos)], "2D fallback covers only visible buried units without 3D")
	game.medivac_visual.ready_model = true
	for i in range(63):
		sim.spawn_unit(i%2,"roach",anchor+Vector2((i%9-4)*2,6+floori(i/9.0)*2))
	await frame()
	check(layer.entries.size()==96 and canvas.markers.is_empty(), "all 96 visible Roaches have 3D rigs")
	covered.prev = Vector2(2,2)
	covered.pos = covered.prev
	await frame()
	check(not layer.has_model(covered.id) and layer.entries.size()==95, "out-of-view Roach releases its rig")
	covered.prev = anchor
	covered.pos = anchor
	await frame()
	check(layer.has_model(covered.id) and layer.entries[covered.id].soil != null and canvas.markers.is_empty(),
			"re-entering the view restores the buried 3D pose")
	var last_hydralisk: Dictionary
	for i in range(33):
		last_hydralisk = sim.spawn_unit(i%2,"hydralisk",anchor+Vector2((i%9-4)*2,-6-floori(i/9.0)*2))
	await frame()
	check(layer.entries.size()==96+32 and not layer.has_model(last_hydralisk.id),
			"Roaches do not change the independent Hydralisk limit")
	game.queue_free()
	await process_frame
	if not failed:print("PASS: Roach overflow and visibility")
	quit(1 if failed else 0)
