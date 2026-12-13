extends SceneTree
## godot --rendering-method gl_compatibility --script res://tools/art/bake_dark_templar.gd
## Append -- attacks for only the extra cuts, or -- base for only the original sheet.
const Sprites = preload("res://scripts/visuals/dark_templar_sprites.gd")
const Actor = preload("res://scripts/visuals/dark_templar_actor.gd")
const Bounds = preload("res://scripts/visuals/rig_bounds.gd")
const SCALE := 3
var view := SubViewport.new()
var camera := Camera3D.new()

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	if DisplayServer.get_name() == "headless" or not ResourceLoader.exists(Actor.RIG_PATH):
		push_error("Import the Dark Templar rig and run the baker with a graphical renderer.")
		quit(1)
		return
	view.size = Vector2i.ONE * Sprites.CELL * SCALE
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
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

	var rig := load(Actor.RIG_PATH) as PackedScene
	var bounds := Bounds.from_scene(rig)
	var sheets := OS.get_cmdline_user_args()
	if sheets.is_empty():
		sheets = PackedStringArray(["base", "attacks"])
	for sheet in sheets:
		if sheet not in ["base", "attacks"]:
			push_error("Unknown Dark Templar atlas " + sheet)
			quit(1)
			return
		if not await _sheet(rig, bounds, sheet == "attacks"):
			quit(1)
			return
	quit(0)

func _sheet(rig: PackedScene, bounds: AABB, extra: bool) -> bool:
	var path: String = Sprites.ATTACK_PATH if extra else Sprites.PATH
	var styles := range(1, Actor.CUT_COUNT) if extra else [Actor.Cut.SWEEP]
	var actions := Sprites.ATTACK_ACTIONS if extra else Sprites.CLIPS.keys()
	var count := 0
	for action: StringName in actions:
		count += Sprites.CLIPS[action].y
	count *= styles.size() * Sprites.BEARINGS
	var rows := ceili(float(count) / Sprites.COLUMNS)
	var atlas := Image.create_empty(Sprites.COLUMNS * Sprites.CELL, rows * Sprites.CELL, false, Image.FORMAT_RGBA8)
	for style: int in styles:
		if not await _record(atlas, rig, bounds, actions, style):
			return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	if atlas.save_png(path) != OK:
		push_error("Could not write " + path)
		return false
	print("Baked Dark Templar: ", count, " poses at ", path)
	return true

func _record(atlas: Image, rig: PackedScene, bounds: AABB, actions: Array, style: int) -> bool:
	for bearing in Sprites.BEARINGS:
		var heading := TAU * bearing / Sprites.BEARINGS
		for action: StringName in actions:
			var actor := Actor.new()
			view.add_child(actor)
			camera.size = Sprites.span(action)
			if not actor.setup(rig, bounds, heading):
				push_error("Failed to bind the Dark Templar rig.")
				actor.free()
				return false
			var clip: Vector2i = Sprites.CLIPS[action]
			for frame in clip.y:
				var phase := Sprites.sample_phase(action, frame)
				actor.set_sprite_pose(heading, action, phase, style)
				view.render_target_update_mode = SubViewport.UPDATE_ONCE
				await RenderingServer.frame_post_draw
				var image := view.get_texture().get_image()
				image.convert(Image.FORMAT_RGBA8)
				var used := image.get_used_rect()
				var may_vanish := (action == &"death" and phase >= 0.5) or (action == &"blink" and phase < 0.34)
				if (used.has_area() and not Rect2i(Vector2i.ZERO, view.size).grow(-SCALE).encloses(used)
						or not used.has_area() and not may_vanish):
					push_error("Empty or clipped Dark Templar %s style %d at bearing %d, frame %d, bounds %s" % [action, style, bearing, frame, used])
					actor.free()
					return false
				var cell := _downsample(image)
				atlas.blit_rect(cell, Rect2i(Vector2i.ZERO, cell.get_size()), Sprites.tile(bearing, clip.x + frame, style).position)
			actor.free()
	return true

# Keep premultiplied colors through resampling, then convert to straight alpha
# to preserve the bright blade trails against the battlefield background.
func _downsample(image: Image) -> Image:
	image.resize(Sprites.CELL, Sprites.CELL, Image.INTERPOLATE_LANCZOS)
	var pixels := image.get_data()
	for offset in range(0, pixels.size(), 4):
		var a := pixels[offset + 3]
		if a > 0 and a < 255:
			for c in 3:
				pixels[offset + c] = mini(255, roundi(255.0 * pixels[offset + c] / a))
	var result := Image.create_from_data(Sprites.CELL, Sprites.CELL, false, Image.FORMAT_RGBA8, pixels)
	result.fix_alpha_edges()
	return result
