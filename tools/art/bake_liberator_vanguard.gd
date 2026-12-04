extends SceneTree
## Run after importing both runtime GLBs, using the Compatibility renderer.
## godot --rendering-method gl_compatibility --script res://tools/art/bake_liberator_vanguard.gd
const Liberator = preload("res://scripts/visuals/liberator_actor.gd")
const Bounds = preload("res://scripts/visuals/rig_bounds.gd")
const Support = preload("res://scripts/visuals/protoss_support_layer.gd")
const PIXELS := 128
const SPAN := 1.75

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Baking transparent unit sprites requires a graphical renderer.")
		quit(1)
		return
	var view := SubViewport.new()
	view.size = Vector2i.ONE * PIXELS * 3
	view.own_world_3d = true
	view.transparent_bg = true
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = SPAN
	camera.position.y = 4.0
	camera.rotation.x = -PI / 2
	view.add_child(camera)
	camera.current = true
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_CLEAR_COLOR
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("c9dcf5")
	world.environment.ambient_light_energy = 0.75
	view.add_child(world)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	light.light_energy = 1.4
	view.add_child(light)

	var rig := load(Liberator.RIG_PATH) as PackedScene
	var ship := Liberator.new()
	view.add_child(ship)
	# UnitArt rotates this north-facing image onto the locked or moving heading.
	if not ship.setup(rig, Bounds.from_scene(rig), -PI / 2):
		push_error("Cannot bind the Liberator rig.")
		quit(1)
		return
	for pose in ["flight", "defender"]:
		ship.set_deployment_progress(1.0 if pose == "defender" else 0.0)
		if not await _save(view, "liberator/" + pose):
			quit(1)
			return
	ship.free()

	var packed := load(Support.PATHS["vanguard"]) as PackedScene
	var box := Bounds.from_scene(packed)
	var outer := Node3D.new()
	view.add_child(outer)
	outer.basis = Support.PROJECTION.scaled(Vector3.ONE / maxf(box.size.x, box.size.z))
	var facing := Node3D.new()
	outer.add_child(facing)
	facing.rotation.y = -PI / 8
	var walker := packed.instantiate() as Node3D
	facing.add_child(walker)
	walker.position -= box.get_center()
	quit(0 if await _save(view, "vanguard/idle") else 1)

func _save(view: SubViewport, pose: String) -> bool:
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	var area := image.get_used_rect()
	if not area.has_area() or not Rect2i(Vector2i.ONE * 6, view.size - Vector2i.ONE * 12).encloses(area):
		push_error("Empty or clipped render for " + pose)
		return false
	image.fix_alpha_edges()
	image.resize(PIXELS, PIXELS, Image.INTERPOLATE_LANCZOS)
	var path := "res://assets/units/" + pose + ".png"
	var result := image.save_png(path)
	if result != OK:
		push_error("Failed to write " + path)
	return result == OK
