extends SceneTree
## Run with a graphical Compatibility renderer after importing the Ghost rig.
## godot --rendering-method gl_compatibility --script res://tools/art/bake_ghost.gd
const Actor = preload("res://scripts/visuals/ghost_actor.gd")
const Bounds = preload("res://scripts/visuals/rig_bounds.gd")
const Sprites = preload("res://scripts/visuals/ghost_sprites.gd")
const MODEL := "res://assets/models/ghost/ghost_rig.glb"

func _initialize() -> void:
	call_deferred("_bake")

func _bake() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use a graphical renderer to bake the Ghost.")
		quit(1)
		return
	var model := load(MODEL) as PackedScene
	if model == null:
		quit(1)
		return
	var view := SubViewport.new()
	view.size = Vector2i.ONE * Sprites.CELL * 3
	view.transparent_bg = true
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = Sprites.SPAN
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
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-55, -30, 0)
	key.light_energy = 1.4
	view.add_child(key)

	var bounds := Bounds.from_scene(model)
	var actor := Actor.new()
	view.add_child(actor)
	if not actor.setup(model, bounds, 0.0):
		push_error("Could not bind the Ghost.")
		quit(1)
		return
	var per_stage := Sprites.POSES * Sprites.HEADINGS
	var rows := ceili(float(per_stage * Sprites.CLOAK_STAGES) / Sprites.COLUMNS)
	var atlas := Image.create_empty(Sprites.CELL * Sprites.COLUMNS, Sprites.CELL * rows, false, Image.FORMAT_RGBA8)
	var ports := PackedVector2Array()
	for stage in Sprites.CLOAK_STAGES:
		var cloak := float(stage) / (Sprites.CLOAK_STAGES - 1)
		for pose in Sprites.POSES:
			for bearing in Sprites.HEADINGS:
				var heading := TAU * bearing / Sprites.HEADINGS
				_sample(actor, heading, pose, cloak)
				if stage == 0:
					var tip: Vector3 = actor.muzzle_position()
					ports.append(Vector2(tip.x, tip.z))
				view.render_target_update_mode = SubViewport.UPDATE_ONCE
				await RenderingServer.frame_post_draw
				var frame := view.get_texture().get_image()
				frame.convert(Image.FORMAT_RGBA8)
				var extent := frame.get_used_rect()
				if not extent.has_area() or not Rect2i(Vector2i.ONE * 2, view.size - Vector2i.ONE * 4).encloses(extent):
					push_error("Ghost frame clipped or empty: pose %d bearing %d cloak %d extent %s" % [pose, bearing, stage, extent])
					quit(1)
					return
				frame = _downsample(frame)
				var index := stage * per_stage + pose * Sprites.HEADINGS + bearing
				atlas.blit_rect(frame, Rect2i(Vector2i.ZERO, frame.get_size()), Sprites.tile(index))
	var sockets := Resource.new()
	sockets.set_meta("muzzles", ports)
	var err := atlas.save_png(Sprites.ATLAS)
	if err == OK:
		err = ResourceSaver.save(sockets, Sprites.SOCKETS)
	if err != OK:
		push_error("Failed to write Ghost atlas or sockets: " + error_string(err))
	print("Ghost tiles: ", per_stage * Sprites.CLOAK_STAGES, ", sockets: ", ports.size())
	quit(0 if err == OK else 1)

func _sample(actor: Node3D, heading: float, pose: int, cloak: float) -> void:
	var moving := pose >= Sprites.WALK and pose < Sprites.AIM
	var phase := float(pose - Sprites.WALK) / Sprites.WALK_FRAMES if moving else 0.0
	var aim := 0.0
	var age := INF
	if pose >= Sprites.AIM and pose < Sprites.SHOT:
		aim = float(pose - Sprites.AIM + 1) / Sprites.AIM_FRAMES
	elif pose >= Sprites.SHOT:
		aim = 1.0 if pose >= Sprites.BRACED_SHOT else 0.0
		age = Sprites.FIRE_TIMES[(pose - Sprites.SHOT) % Sprites.FIRE_TIMES.size()]
	actor.set_sprite_pose(heading, phase, moving, aim, age, cloak)

# The viewport stores premultiplied RGB. Filter in that space, then convert to
# straight alpha so a translucent cloak does not darken twice in the 2D pass.
func _downsample(frame: Image) -> Image:
	frame.resize(Sprites.CELL, Sprites.CELL, Image.INTERPOLATE_LANCZOS)
	var pixels := frame.get_data()
	for offset in range(0, pixels.size(), 4):
		var alpha := pixels[offset + 3]
		if alpha == 0 or alpha == 255:
			continue
		var divisor := 255.0 / float(alpha)
		for channel in 3:
			pixels[offset + channel] = mini(255, roundi(pixels[offset + channel] * divisor))
	var result := Image.create_from_data(Sprites.CELL, Sprites.CELL, false, Image.FORMAT_RGBA8, pixels)
	result.fix_alpha_edges()
	return result
