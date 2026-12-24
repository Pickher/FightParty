extends SceneTree
## Exercises the real battle canvas and shared 3D pool with deterministic visual states.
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
	game._show_page(game.menu.Page.BATTLE)
	game._set_battle_expanded(true)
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

	var overflow: Dictionary = sim.spawn_unit(0,"roach",anchor+Vector2(9,0))
	await frame()
	check(not layer.has_model(overflow.id) and canvas.markers.is_empty(), "surface overflow keeps the normal 2D fallback")
	buried(overflow)
	await frame()
	check(layer.entries.size()==32 and canvas.markers==[canvas.point(overflow.pos)],
			"friendly buried overflow shows exactly one 2D soil cue at the unit")
	overflow.burrowed = false
	overflow.burrow_phase = "emerging"
	await frame()
	check(canvas.markers.is_empty(), "emerging overflow returns to the normal 2D fallback")

	var enemy: Dictionary = sim.spawn_unit(1,"roach",anchor+Vector2(11,0))
	buried(enemy)
	await frame()
	check(not sim.is_visible_to(0,enemy) and not layer.has_model(enemy.id) and canvas.markers.is_empty(),
			"no enemy soil or 3D actor without detection")
	var detector: Dictionary = sim.spawn_unit(0,"observer",enemy.pos+Vector2(2,0))
	await frame()
	check(sim.is_visible_to(0,enemy) and not layer.has_model(enemy.id) and canvas.markers==[canvas.point(enemy.pos)],
			"actual detector shows enemy soil even at the 32-rig cap")
	game.sim.revealed = false
	await frame()
	check(sim.is_visible_to(0,enemy) and canvas.markers.is_empty(), "keep unrevealed faction anonymous")
	game.sim.revealed = true
	detector.pos = Vector2(30,30)
	detector.prev = detector.pos
	await frame()
	check(not sim.is_visible_to(0,enemy) and not layer.has_model(enemy.id) and canvas.markers.is_empty(),
			"no residual enemy soil after detector loss")
	game.queue_free()
	await process_frame
	if not failed:print("PASS: Roach overflow and visibility")
	quit(1 if failed else 0)
