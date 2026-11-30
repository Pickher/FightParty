extends SceneTree
## Regenerate with a graphical renderer after importing the project:
## godot --path . --rendering-method gl_compatibility --script res://tools/art/bake_tank_atlas.gd
const TankActor = preload("res://scripts/visuals/tank_actor.gd")
const RigBounds = preload("res://scripts/visuals/rig_bounds.gd")
const MODEL = preload("res://assets/models/mortar/mortar_rig.glb")
const OUTPUT := "res://assets/units/mortar/battle_atlas.png"
const CELL := 128
const DIRECTIONS := 8
const POSES := 5

func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("A graphical renderer is required to bake the tank.")
		quit(1)
		return
	_bake.call_deferred()

func _bake() -> void:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view.size = Vector2i.ONE * CELL * 2
	root.add_child(view)

	# Match the orthographic battle camera and lighting in medivac_3d.gd.
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0  # One atlas cell spans two mobile tank diameters.
	camera.rotation_degrees.x = -90.0
	camera.position.y = 5.0
	view.add_child(camera)
	camera.current = true
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c9dcf5")
	env.ambient_light_energy = 0.75
	var world_environment := WorldEnvironment.new()
	world_environment.environment = env
	view.add_child(world_environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	light.light_energy = 1.4
	view.add_child(light)

	var atlas := Image.create_empty(CELL * DIRECTIONS, CELL * POSES, false, Image.FORMAT_RGBA8)
	var bounds := RigBounds.from_scene(MODEL)
	for direction in DIRECTIONS:
		var actor := TankActor.new()
		view.add_child(actor)
		if not actor.setup(MODEL, bounds, TAU * direction / DIRECTIONS):
			printerr("Cannot bind the battle tank rig.")
			quit(1)
			return
		for pose in POSES:
			actor.set_deployment_progress(float(pose) / (POSES - 1))
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var frame := view.get_texture().get_image()
			frame.convert(Image.FORMAT_RGBA8)
			if frame.get_used_rect().size.x == 0:
				printerr("Tank atlas frame is empty.")
				quit(1)
				return
			frame.fix_alpha_edges()
			frame.resize(CELL, CELL, Image.INTERPOLATE_BILINEAR)
			atlas.blit_rect(frame, Rect2i(0, 0, CELL, CELL), Vector2i(direction, pose) * CELL)
		actor.free()
	var result := atlas.save_png(OUTPUT)
	if result != OK:
		printerr("Could not write ", OUTPUT, ": ", error_string(result))
	quit(0 if result == OK else 1)
