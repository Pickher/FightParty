extends SceneTree
## Run in a graphical renderer after importing the scene; append -- adept or -- tempest to rebuild just one unit.
## godot --rendering-method gl_compatibility -s res://tools/art/bake_adept_tempest.gd
const Sprites = preload("res://scripts/visuals/adept_tempest_sprites.gd")
const Bounds = preload("res://scripts/visuals/rig_bounds.gd")
var view := SubViewport.new()
var camera := Camera3D.new()

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("A graphical renderer is required to bake the battle sprites.")
		quit(1)
		return
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.size = Vector2i.ONE * Sprites.CELL * 3
	root.add_child(view)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.y = 5.0
	camera.rotation.x = -PI / 2.0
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
	light.rotation_degrees = Vector3(-55.0, -30.0, 0.0)
	light.light_energy = 1.4
	view.add_child(light)

	var kinds := OS.get_cmdline_user_args()
	if kinds.is_empty():
		kinds = PackedStringArray(["adept", "tempest"])
	for kind in kinds:
		if kind not in ["adept", "tempest"] or not await _unit(kind):
			push_error("Could not bake " + kind)
			quit(1)
			return
	quit(0)

func _unit(kind: String) -> bool:
	var actor_script := load("res://scripts/visuals/" + kind + "_actor.gd") as GDScript
	if actor_script == null or not ResourceLoader.exists(actor_script.RIG_PATH):
		push_error("Import the battle rig and actor before baking " + kind)
		return false
	var rig := load(actor_script.RIG_PATH) as PackedScene
	var bounds := Bounds.from_scene(rig)
	var clips := Sprites.clips(kind)
	var count := 0
	for clip: Vector2i in clips.values():
		count = maxi(count, clip.x + clip.y)
	if kind == "tempest":
		count += Sprites.RECHARGE_STAGES * Sprites.EARLY_WRECK_FRAMES
	var rows := ceili(float(count * Sprites.BEARINGS) / Sprites.COLUMNS)
	var atlas := Image.create_empty(Sprites.COLUMNS * Sprites.CELL, rows * Sprites.CELL, false, Image.FORMAT_RGBA8)
	var sockets := Resource.new()
	var ports := PackedVector2Array()
	var axes := PackedVector2Array()
	for bearing in Sprites.BEARINGS:
		var heading := TAU * bearing / Sprites.BEARINGS
		for action: StringName in clips:
			var actor = actor_script.new()
			view.add_child(actor)
			if not actor.setup(rig, bounds, heading):
				actor.free()
				return false
			camera.size = Sprites.span(kind, action)
			var clip: Vector2i = clips[action]
			var divisor := clip.y if Sprites.cyclic(action) else clip.y - 1
			var release_frame := 0
			if kind == "adept" and action == &"attack":
				release_frame = roundi(actor.RELEASE_TIME / actor.ATTACK_DURATION * divisor)
			for frame in clip.y:
				var phase := float(frame) / divisor
				_pose(actor, kind, heading, action, phase)
				if action == &"attack" and frame == release_frame:
					ports.append(actor.muzzle_screen_offset())
					var axis: Vector3 = actor.muzzle_direction_world()
					axes.append(Vector2(axis.x, axis.z).normalized())
				if not await _stamp(atlas, bearing, clip.x + frame, action == &"death" and phase >= 0.5):
					push_error("%s %s bearing %d frame %d clipped or empty" % [kind, action, bearing, frame])
					actor.free()
					return false
			if kind == "tempest" and action == &"death":
				for stage in Sprites.RECHARGE_STAGES:
					var shot_age := lerpf(actor.RECHARGE_START, actor.RECHARGE_DURATION, float(stage) / Sprites.RECHARGE_STAGES)
					for frame in Sprites.EARLY_WRECK_FRAMES:
						var phase := float(frame) / divisor
						var alternate := clip.x + clip.y + stage * Sprites.EARLY_WRECK_FRAMES + frame
						actor.set_sprite_pose(heading, phase, false, shot_age, phase * actor.WRECK_DURATION)
						if not await _stamp(atlas, bearing, alternate, false):
							push_error("Clipped early wreck at bearing %d, charge stage %d" % [bearing, stage])
							actor.free()
							return false
			actor.free()
	var folder := Sprites.ROOT + kind + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	sockets.set_meta("offsets", ports)
	sockets.set_meta("axes", axes)
	if atlas.save_png(folder + "battle_atlas.png") != OK or ResourceSaver.save(sockets, folder + "battle_ports.tres") != OK:
		return false
	print("Baked ", kind, ": ", count * Sprites.BEARINGS, " frames and ", ports.size(), " launch sockets.")
	if kind == "tempest":
		return await _capture_orb(actor_script, rig, bounds, folder + "energy_orb.png")
	return true

func _stamp(atlas: Image, bearing: int, pose: int, may_vanish: bool) -> bool:
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	var used := image.get_used_rect()
	if (not used.has_area() and not may_vanish
			or used.has_area() and not Rect2i(Vector2i.ONE * 3, view.size - Vector2i.ONE * 6).encloses(used)):
		return false
	var frame := _downsample(image)
	atlas.blit_rect(frame, Rect2i(Vector2i.ZERO, frame.get_size()), Sprites.tile(bearing, pose).position)
	return true

# Isolate the charged core in its displayed pose. Using the projected vertices for
# framing keeps the in-flight sprite tangent to the live orb even with a tilted hull.
func _capture_orb(actor_script: GDScript, rig: PackedScene, bounds: AABB, output: String) -> bool:
	var actor = actor_script.new()
	view.add_child(actor)
	if not actor.setup(rig, bounds, 0.0):
		actor.free()
		return false
	actor.set_sprite_pose(0.0, 0.0)
	var orb := actor.find_child("ChargeOrbShell", true, false) as MeshInstance3D
	if orb == null:
		actor.free()
		return false
	for piece in actor.find_children("*","GeometryInstance3D",true,false):
		if piece != orb:
			piece.hide()
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for surface in orb.mesh.get_surface_count():
		var vertices: PackedVector3Array = orb.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			var at := orb.to_global(vertex)
			low = low.min(Vector2(at.x, at.z))
			high = high.max(Vector2(at.x, at.z))
	const SIZE := 128
	var center := (high + low) * 0.5
	camera.position = Vector3(center.x, 5.0, center.y)
	camera.size = maxf(high.x-low.x, high.y-low.y) * 1.05
	view.size = Vector2i.ONE * SIZE * 3
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	var used := image.get_used_rect()
	var valid := used.has_area() and Rect2i(Vector2i.ONE * 2, view.size - Vector2i.ONE * 4).encloses(used)
	if valid:
		valid = _downsample(image, SIZE).save_png(output) == OK
	view.size = Vector2i.ONE * Sprites.CELL * 3
	camera.position = Vector3(0, 5.0, 0)
	actor.free()
	return valid

func _pose(actor, kind: String, heading: float, action: StringName, phase: float) -> void:
	if kind == "adept":
		actor.set_sprite_pose(heading, action, phase)
	else:
		var bank := 0.0
		if action in [&"turn_left", &"turn_right"]:
			bank = phase * actor.MAX_BANK * (-1.0 if action == &"turn_left" else 1.0)
		var shot: float = phase * actor.RECHARGE_DURATION if action == &"attack" else INF
		var wreck: float = phase * actor.WRECK_DURATION if action == &"death" else -1.0
		actor.set_sprite_pose(heading, phase, action == &"move" or bank != 0.0, shot, wreck, bank)

# The transparent viewport produces premultiplied colors. Keep them that way for
# the reduction, then restore straight alpha for the sprite blitter and shade.
func _downsample(image: Image, size: int = Sprites.CELL) -> Image:
	image.resize(size, size, Image.INTERPOLATE_LANCZOS)
	var pixels := image.get_data()
	for offset in range(0, pixels.size(), 4):
		var a := pixels[offset + 3]
		if a > 0 and a < 255:
			for c in 3:
				pixels[offset + c] = mini(255, roundi(255.0 * pixels[offset + c] / a))
	var result := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, pixels)
	result.fix_alpha_edges()
	return result
