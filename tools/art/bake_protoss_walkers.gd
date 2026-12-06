extends SceneTree
## Bake the exact live poses for units beyond the 3D actor cap.
## godot --rendering-method gl_compatibility --script res://tools/art/bake_protoss_walkers.gd
## Append -- vanguard or -- stalker to rebuild just one sheet.
const Sprites = preload("res://scripts/visuals/protoss_walker_sprites.gd")
const Bounds = preload("res://scripts/visuals/rig_bounds.gd")
const Vanguard = preload("res://scripts/visuals/vanguard_actor.gd")
const Stalker = preload("res://scripts/visuals/stalker_actor.gd")
const STEP := 1.0 / 60.0
var view := SubViewport.new()
var camera := Camera3D.new()
var second_blade_time: float

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("A graphical renderer is required to bake unit sprites.")
		quit(1)
		return
	view.size = Vector2i.ONE * Sprites.CELL * 3
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.y = 4.0
	camera.rotation.x = -PI * 0.5
	view.add_child(camera)
	camera.current = true
	var surroundings := WorldEnvironment.new()
	surroundings.environment = Environment.new()
	surroundings.environment.background_mode = Environment.BG_CLEAR_COLOR
	surroundings.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	surroundings.environment.ambient_light_color = Color("c9dcf5")
	surroundings.environment.ambient_light_energy = 0.75
	view.add_child(surroundings)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	light.light_energy = 1.4
	view.add_child(light)
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units
	second_blade_time = catalog.vanguard.attack_modes[0].strike_offsets[1]
	var selected := OS.get_cmdline_user_args()
	if selected.is_empty():
		selected = PackedStringArray(Sprites.PATHS.keys())
	for kind in selected:
		if not Sprites.PATHS.has(kind):
			push_error("Unknown walker: " + kind)
			quit(1)
			return
		if not await _bake_unit(kind):
			quit(1)
			return
	quit(0)

func _bake_unit(kind: String) -> bool:
	var rig := load("res://assets/models/%s/%s_rig.glb" % [kind, kind]) as PackedScene
	var bounds := Bounds.from_scene(rig)
	var columns := Sprites.columns(kind)
	var rows := ceili(float(Sprites.heading_cells(kind) * Sprites.DIRECTIONS) / columns)
	var atlas := Image.create_empty(Sprites.CELL * columns, Sprites.CELL * rows, false, Image.FORMAT_RGBA8)
	var actions := Sprites.CLIPS.keys()
	actions.append(&"attack_alt")
	if kind == "vanguard":
		actions.append(&"prepare")
		actions.append(&"attack_single")
	for direction in Sprites.DIRECTIONS:
		var heading := TAU * direction / Sprites.DIRECTIONS
		for action in actions:
			var actor = Vanguard.new() if kind == "vanguard" else Stalker.new()
			camera.size = Sprites.span(kind, action)
			view.add_child(actor)
			if not actor.setup(rig, bounds, heading):
				push_error("Cannot bind " + kind)
				actor.free()
				return false
			if not await _record(atlas, actor, kind, direction, heading, action):
				actor.free()
				return false
			actor.free()
	if atlas.save_png(Sprites.PATHS[kind]) != OK:
		return false
	if kind == "stalker":
		return await _bake_articulation(rig, bounds)
	return true

func _run(actor, from: float, until: float, speed: float, heading: float) -> void:
	var t := from
	while until - t > 0.000001:
		var dt := minf(STEP, until - t)
		actor.advance(dt, heading, speed * dt, heading)
		t += dt

# Pose the approaching arm in exactly the same clock as the contact event.
# The leading cut recovers while the other arm is winding up.
func _prepare_blade(actor, strike: int, aim: Vector2, contact: float,
		from: float, until: float, heading: float) -> void:
	var t := from
	while until - t > 0.000001:
		var dt := minf(STEP, until - t)
		t += dt
		actor.set_attack_preparation(strike, aim, contact - t)
		actor.advance(dt, heading, 0.0, heading)

func _record(atlas: Image, actor, kind: String, direction: int, heading: float, action: StringName) -> bool:
	var vanguard := kind == "vanguard"
	var clip := Sprites.clip_range(action)
	var walk := action == &"move" or (action == &"skill" and vanguard)
	var speed := 0.0
	var duration := 0.0
	var aim := Vector2.from_angle(heading) * 2.5
	if walk:
		var stride := Vanguard.STRIDE if vanguard else Stalker.STRIDE
		if action == &"skill":
			actor.set_charging(true)
			stride = Vanguard.CHARGE_STRIDE
		duration = 0.43 if action == &"skill" else 0.62
		speed = stride / duration
		_run(actor, 0, duration * 2, speed, heading)
	elif vanguard and action == &"prepare":
		duration = Vanguard.PREP_DURATION
		actor.set_attack_preparation(0, aim, duration)
	elif action in [&"attack", &"attack_alt", &"attack_single"]:
		if vanguard:
			_prepare_blade(actor, 0, aim, 0.0, -Vanguard.PREP_DURATION, 0.0, heading)
			actor.fire_at(0, aim)
			duration = Vanguard.SLASH_DURATION if action == &"attack_single" else second_blade_time
			if action == &"attack_alt":
				_prepare_blade(actor, 1, aim, second_blade_time, 0.0, second_blade_time, heading)
				actor.fire_at(1, aim)
				duration = Vanguard.SLASH_DURATION
		else:
			actor.fire_at("particle_disruptor", aim, 0.0, int(action == &"attack_alt"))
			duration = Stalker.SHOT_DURATION
	elif action == &"skill":
		actor.blink()
		duration = Stalker.BLINK_TIME
	elif action == &"death":
		actor.destroy()
		duration = Vanguard.WRECK_DURATION if vanguard else Stalker.WRECK_DURATION

	var t := 0.0
	for i in clip.y:
		var next := duration * float(i) / clip.y
		if vanguard and action == &"prepare":
			_prepare_blade(actor, 0, aim, duration, t, next, heading)
		elif vanguard and action == &"attack":
			_prepare_blade(actor, 1, aim, second_blade_time, t, next, heading)
		else:
			_run(actor, t, next, speed, heading)
		t = next
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var frame := view.get_texture().get_image()
		frame.convert(Image.FORMAT_RGBA8)
		var used := frame.get_used_rect()
		if (not used.has_area() and action != &"death") or (used.has_area() and not Rect2i(Vector2i.ONE, view.size - Vector2i.ONE * 2).encloses(used)):
			push_error("Empty or clipped %s %s direction %d frame %d, bounds %s" % [kind, action, direction, i, used])
			return false
		frame.fix_alpha_edges()
		frame.resize(Sprites.CELL, Sprites.CELL, Image.INTERPOLATE_LANCZOS)
		atlas.blit_rect(frame, Rect2i(Vector2i.ZERO, frame.get_size()), Sprites.tile(kind, direction, clip.x + i) * Sprites.CELL)
	return true

# Render the actual leg meshes and the upper assembly separately. A walk
# cycle can then continue under either gun without restarting a footstep.
func _bake_articulation(rig: PackedScene, bounds: AABB) -> bool:
	var end := Sprites.upper_region(7, 7, Sprites.UPPER_PER_AIM - 1).end.y
	var parts := Image.create_empty(Sprites.PARTS_WIDTH, end, false, Image.FORMAT_RGBA8)
	var ports := []
	var mounts := []
	camera.size = Sprites.span("stalker", &"idle")
	for d in Sprites.DIRECTIONS:
		var heading := TAU * d / Sprites.DIRECTIONS
		var walk_mounts := []
		walk_mounts.resize(Sprites.LEGS_PER_HEADING)
		walk_mounts[0] = [1, 0, 0, 1, 0, 0]
		for i in 8:
			var walker := Stalker.new()
			view.add_child(walker)
			if not walker.setup(rig, bounds, heading):
				walker.free()
				return false
			_show_legs_only(walker)
			var rest := _project_body(walker)
			if i == 0 and not await _stamp(parts, Sprites.leg_region(d, 0), Vector2i.ZERO):
				walker.free()
				return false
			var cycle := 0.62
			_run(walker, 0, cycle * (2.0 + float(i) / 8), Stalker.STRIDE / cycle, heading)
			# Stop from this exact gait phase: a planted foot stays in place,
			# while a raised foot first lands and then holds the same spot.
			var t := 0.0
			for stage in 3:
				var next := [0.0, 0.045, 0.15][stage] as float
				_run(walker, t, next, 0.0, heading)
				t = next
				var gait := 1 + stage * 8 + i
				if not await _stamp(parts, Sprites.leg_region(d, gait), Vector2i.ZERO):
					walker.free()
					return false
				var m := _project_body(walker) * rest.affine_inverse()
				walk_mounts[gait] = [m.x.x, m.x.y, m.y.x, m.y.y, m.origin.x, m.origin.y]
			walker.free()
		mounts.append(walk_mounts)
		var directions := []
		for a in Sprites.DIRECTIONS:
			var aim := TAU * a / Sprites.DIRECTIONS
			var actor := Stalker.new()
			view.add_child(actor)
			if not actor.setup(rig, bounds, heading):
				actor.free()
				return false
			for leg in actor.legs:
				leg.hip.hide()
			# Let the upper assembly acquire the full rear arc before sampling
			# the muzzle position and each weapon frame from the same pose.
			for i in 150:
				actor.advance(STEP, heading, 0.0, aim)
			if not await _stamp(parts, Sprites.upper_region(d, a, 0), Sprites.UPPER_ORIGIN):
				actor.free()
				return false
			var sockets := []
			for side in 2:
				actor.fire_at(Stalker.MODE, Vector2.from_angle(aim) * 2.5, 0.0, side)
				var muzzle := actor.muzzle_screen_offset(Stalker.MODE, side)
				var axis := actor.muzzle_direction_world(Stalker.MODE, side)
				var forward := Vector2(axis.x, axis.z).normalized()
				sockets.append([muzzle.x, muzzle.y, forward.x, forward.y])
				for i in Sprites.SHOT_SAMPLES:
					var slot := 1 + side * Sprites.SHOT_SAMPLES + i
					if not await _stamp(parts, Sprites.upper_region(d, a, slot), Sprites.UPPER_ORIGIN):
						actor.free()
						return false
					var delta := Stalker.SHOT_DURATION / Sprites.SHOT_SAMPLES
					actor.advance(delta, heading, 0.0, aim)
			actor.free()
			directions.append(sockets)
		ports.append(directions)
	if parts.save_png(Sprites.STALKER_PARTS) != OK:
		return false
	return _save_table(Sprites.STALKER_PORTS, ports) and _save_table(Sprites.STALKER_MOUNTS, mounts)

func _show_legs_only(actor: Node3D) -> void:
	for mesh in actor.model_root.find_children("*", "MeshInstance3D", true, false):
		mesh.hide()
		for leg in actor.legs:
			if leg.hip.is_ancestor_of(mesh):
				mesh.show()
				break

# Map the upper rig's plane at the gun mounts into the battle camera. This
# retains the roll, pitch and bob of a moving stalker when it fires sideways.
func _project_body(actor: Node3D) -> Transform2D:
	var transform: Transform3D = actor.global_transform.affine_inverse() * actor.body.global_transform
	return Transform2D(Vector2(transform.basis.x.x, transform.basis.x.z),
		Vector2(transform.basis.z.x, transform.basis.z.z), Vector2(transform.origin.x, transform.origin.z))

func _save_table(path: String, values: Array) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_line(JSON.stringify(values))
	return file.get_error() == OK

func _stamp(parts: Image, region: Rect2i, crop: Vector2i) -> bool:
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var frame := view.get_texture().get_image()
	frame.convert(Image.FORMAT_RGBA8)
	var used := frame.get_used_rect()
	var source := Rect2i(crop, region.size)
	if not used.has_area() or not Rect2i(source.position * 3, source.size * 3).grow(-2).encloses(used):
		push_error("Articulation frame %s crops visible pixels %s in %s." % [region, used, source])
		return false
	frame.fix_alpha_edges()
	frame.resize(Sprites.CELL, Sprites.CELL, Image.INTERPOLATE_LANCZOS)
	parts.blit_rect(frame, source, region.position)
	return true
