extends SceneTree
## Import the two display rigs first, then use a graphical Compatibility renderer.
## godot --rendering-method gl_compatibility -s res://tools/art/bake_cyclone_banshee.gd
const Sprites = preload("res://scripts/visuals/cyclone_banshee_sprites.gd")
const Bounds = preload("res://scripts/visuals/rig_bounds.gd")
const SAMPLE_TIMES := [0.017, 0.075]
var view := SubViewport.new()
var failed := false

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use a graphical renderer to bake battle sprites.")
		quit(1)
		return
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.size = Vector2i.ONE * Sprites.CELL * 2
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = Sprites.SPAN
	camera.position.y = 4.0
	camera.rotation.x = -PI/2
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

	var kinds := OS.get_cmdline_user_args()
	if kinds.is_empty():
		kinds = PackedStringArray(["cyclone", "banshee"])
	for kind in kinds:
		if kind not in ["cyclone", "banshee"]:
			push_error("Unknown unit " + kind)
			failed = true
			break
		await _unit(kind)
		if failed:
			break
	quit(1 if failed else 0)

func _unit(kind: String) -> void:
	var actor_type := load("res://scripts/visuals/" + kind + "_actor.gd") as GDScript
	if actor_type == null:
		push_error("Missing actor for " + kind)
		failed = true
		return
	var rig := load(actor_type.RIG_PATH) as PackedScene
	if rig == null:
		push_error("Missing rig for " + kind)
		failed = true
		return
	var bounds := Bounds.from_scene(rig)
	var rows := Sprites.PHASES + 9 if kind == "cyclone" else 2 * Sprites.PHASES * 5
	var height := ceili(float(rows * Sprites.DIRECTIONS) / Sprites.COLUMNS)
	var atlas := Image.create_empty(Sprites.COLUMNS * Sprites.CELL, height * Sprites.CELL, false, Image.FORMAT_RGBA8)
	var stored := Resource.new()
	var pivots := PackedVector2Array()
	var mounts := {}
	var modes := ["rapid_pod", "typhoon_air"] if kind == "cyclone" else ["backlash_rockets"]
	for mode in modes:
		var ports := PackedVector2Array()
		ports.resize(Sprites.DIRECTIONS * (4 if kind == "banshee" else 2))
		mounts[mode] = ports
	for direction in Sprites.DIRECTIONS:
		var heading := TAU * direction / Sprites.DIRECTIONS
		for row in rows:
			var actor = actor_type.new()
			view.add_child(actor)
			if not actor.setup(rig, bounds, heading):
				push_error("Could not bind " + kind + " rig")
				actor.free()
				failed = true
				return
			if kind == "cyclone":
				if row == 0:
					var turret: Node3D = actor.model_root.find_child("Turret", true, false)
					var at: Vector3 = actor.to_local(turret.global_position)
					pivots.append(Vector2(at.x, at.z))
				_cyclone_pose(actor, row, heading)
				var shot := row - Sprites.PHASES - 1
				if shot >= 0 and shot % 2 == 0:
					var mode: String = modes[floori(float(shot) / 4)]
					var side := floori(float(shot) / 2) % 2
					mounts[mode][2 * direction + side] = actor.muzzle_screen_offset(mode, side)
			else:
				_banshee_pose(actor, row, heading)
				var group := row % (5 * Sprites.PHASES)
				if group in [1, 3]:
					var side := 0 if group == 1 else 1
					var offset := 2 * Sprites.DIRECTIONS if row >= 5 * Sprites.PHASES else 0
					mounts["backlash_rockets"][offset + 2 * direction + side] = actor.muzzle_screen_offset("backlash_rockets", side)
			var frame := await _capture()
			actor.free()
			if frame == null:
				push_error("Invalid %s frame at bearing %d, row %d" % [kind, direction, row])
				failed = true
				return
			var index := row * Sprites.DIRECTIONS + direction
			var tile := Vector2i(index % Sprites.COLUMNS, floori(float(index) / Sprites.COLUMNS))
			atlas.blit_rect(frame, Rect2i(Vector2i.ZERO, frame.get_size()), tile * Sprites.CELL)
	if not pivots.is_empty():
		stored.set_meta("pivots", pivots)
	for mode in modes:
		stored.set_meta(mode, mounts[mode])
	var folder := Sprites.ROOT + kind
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	if atlas.save_png(folder + "/battle_atlas.png") != OK or ResourceSaver.save(stored, folder + "/battle_ports.tres") != OK:
		push_error("Could not write " + folder)
		failed = true

func _cyclone_pose(actor, row: int, heading: float) -> void:
	var turret := actor.model_root.find_child("Turret", true, false) as Node3D
	if row < Sprites.PHASES:
		turret.hide()
		# Sample a half-footprint of track travel, as in the fallback animator.
		actor.advance(0.08, heading, 0.5 * row / Sprites.PHASES, heading)
		return
	var shot := row - Sprites.PHASES
	if shot > 0:
		var mode := "rapid_pod" if shot <= 4 else "typhoon_air"
		_fire(actor, mode, (shot - 1) % 4, heading)
	for part in actor.model_root.find_children("*", "GeometryInstance3D", true, false):
		if not turret.is_ancestor_of(part):
			part.hide()

func _banshee_pose(actor, row: int, heading: float) -> void:
	var shot := row % 5
	var phase := floori(float(row) / 5) % Sprites.PHASES
	var moving := row >= Sprites.PHASES * 5
	# Warm up in identical increments so the bank, duct tilt and hover settle
	# consistently across all four phases of the same movement loop.
	for i in 24:
		actor.advance(1.0/60, heading, 1.0/60 if moving else 0.0, heading)
	var period := 0.20 if moving else 0.32
	var elapsed := period * phase / Sprites.PHASES
	actor.advance(elapsed, heading, elapsed if moving else 0.0, heading)
	if shot > 0:
		_fire(actor, "backlash_rockets", shot - 1, heading)

func _fire(actor, mode: String, event: int, heading: float) -> void:
	var side := floori(float(event) / 2)
	actor.fire_at(mode, Vector2.from_angle(heading) * 7.0, SAMPLE_TIMES[event % 2], side)

func _capture() -> Image:
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var frame := view.get_texture().get_image()
	frame.convert(Image.FORMAT_RGBA8)
	var used := frame.get_used_rect()
	if not used.has_area() or not Rect2i(Vector2i.ONE * 2, view.size - Vector2i.ONE * 4).encloses(used):
		return null
	frame.fix_alpha_edges()
	frame.resize(Sprites.CELL, Sprites.CELL, Image.INTERPOLATE_LANCZOS)
	return frame
