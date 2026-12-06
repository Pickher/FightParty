extends Node3D
## Both modes use one airframe. All weapon sockets follow the folding, banking rig.
const RIG_PATH := "res://assets/models/liberator/liberator_rig.glb"
const AIR := "anti_air_burst"
const CANNON := "defender_cannon"
const Fold = preload("res://scripts/visuals/liberator_fold.gd")
const FlightEffects = preload("res://scripts/visuals/viking_effects.gd")
const AirWreck = preload("res://scripts/visuals/viking_wreck.gd")
const HOVER_HEIGHT := 0.27
const BORE_FLASH_SECONDS := 0.070

var heading := 0.0
var deployment_progress := 0.0
var wreck_age := -1.0
var wreck: AirWreck
var model_root: Node3D

var _projection := Node3D.new()
var _facing := Node3D.new()
var _body := Node3D.new()
var _centered := Node3D.new()
var _fold := Fold.new()
var _rockets: Array[Node3D] = []
var _exhausts: Array[Node3D] = []
var _yaw: Node3D
var _bore_flash: MeshInstance3D
static var _discharge: ArrayMesh
var _muzzle: Node3D
var _yaw_rest: Transform3D
var _diameter := 1.0
var _floor_y := 0.0
var _bank := 0.0
var _speed := 0.0
var _clock := 0.0
var _aim := 0.0
var _contact := Vector2.INF
var _ground_shot_age := 10.0
var _effects := FlightEffects.new()

func setup(model: PackedScene, bounds: AABB, initial_heading: float, initial_deployment: float = 0.0) -> bool:
	if model == null:
		return false
	model_root = model.instantiate() as Node3D
	if model_root == null:
		return false
	add_child(_projection)
	_projection.add_child(_facing)
	_facing.add_child(_body)
	_body.add_child(_centered)
	_centered.add_child(model_root)
	# Imported mesh bounds include the extremes of the folded and extended skins.
	# The two authored corners describe only the flight footprint used for gameplay.
	var flight_min := model_root.find_child("FlightMin", true, false) as Node3D
	var flight_max := model_root.find_child("FlightMax", true, false) as Node3D
	if flight_min != null and flight_max != null:
		var minimum := model_root.to_local(flight_min.global_position)
		var maximum := model_root.to_local(flight_max.global_position)
		bounds = AABB(minimum, maximum - minimum)
	_diameter = maxf(0.001, maxf(bounds.size.x, bounds.size.z))
	_centered.scale = Vector3.ONE / _diameter
	_centered.position = -bounds.get_center() / _diameter
	_floor_y = -0.5 * bounds.size.y / _diameter
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var overhead := smoothstep(0.86, 0.995, camera.global_basis.z.normalized().dot(Vector3.UP))
		var shear := 0.32 * overhead
		_projection.basis = Basis(Vector3.RIGHT, Vector3(0, 1, -shear), Vector3.BACK)
		_projection.position.z = HOVER_HEIGHT * shear

	if not _fold.bind(model_root):
		return false
	_yaw = model_root.find_child("CannonYaw", true, false)
	_muzzle = model_root.find_child("CannonMuzzle", true, false)
	if _yaw == null or _muzzle == null:
		return false
	_yaw_rest = _yaw.transform
	for side in ["P", "N"]:
		_rockets.append(model_root.find_child("Missile" + side, true, false))
		_exhausts.append(model_root.find_child("Exhaust" + side, true, false))
	if _rockets.has(null) or _exhausts.has(null):
		return false
	heading = initial_heading
	_aim = initial_heading
	deployment_progress = clampf(initial_deployment, 0.0, 1.0)
	_pose()
	return true

func set_deployment_progress(value: float) -> void:
	var next := clampf(value, 0.0, 1.0)
	if wreck == null and not is_equal_approx(next, deployment_progress):
		deployment_progress = next
		_pose()

func advance(delta: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	var dt := maxf(0.0, delta)
	if dt <= 0.0:
		return
	if wreck != null:
		wreck_age += dt
		wreck.seek(wreck_age)
		return
	var previous := heading
	heading = rotate_toward(heading, desired_heading, dt * lerpf(2.75, 3.60, deployment_progress))
	var turn_speed := angle_difference(previous, heading) / dt
	var bank := clampf(turn_speed * 0.24, -0.40, 0.40) * (1.0 - deployment_progress)
	_bank = move_toward(_bank, bank, dt * 1.7)
	_speed = move_toward(_speed, clampf(absf(distance) / dt, 0.0, 1.0), dt * 3.8)
	_clock = fmod(_clock + dt, TAU * 100.0)
	_ground_shot_age += dt
	if _ground_shot_age >= 0.25:
		_contact = Vector2.INF
		_aim = rotate_toward(_aim, aim_heading if is_finite(aim_heading) else heading, dt * 3.7)
	_effects.advance(dt)
	_pose()

func _pose() -> void:
	var p := deployment_progress
	var wing_sweep := smoothstep(0.0, 0.28, p) * (1.0 - smoothstep(0.29, 0.49, p))
	var settling := smoothstep(0.40, 0.53, p) * (1.0 - smoothstep(0.53, 0.73, p))
	var speed := _speed * (1.0 - p)
	_facing.rotation.y = -heading
	var bob := sin(_clock * 2.15) * 0.012 * (1.0 - smoothstep(0.0, 0.24, p))
	var dip := smoothstep(0.07, 0.41, p) * (1.0 - smoothstep(0.49, 0.70, p))
	var rebound := smoothstep(0.58, 0.73, p) * (1.0 - smoothstep(0.79, 0.91, p))
	_body.position.y = HOVER_HEIGHT + bob - 0.045 * dip + 0.008 * rebound
	var pitch := -0.103 * wing_sweep + 0.037 * settling - 0.017 * rebound - 0.065 * speed
	_body.basis = Basis(Vector3.RIGHT, _bank * (1.0 - p)) * Basis(Vector3.BACK, pitch)
	_fold.seek(p)
	_yaw.transform = _yaw_rest
	var bearing := _aim
	if _contact.is_finite():
		var mount := to_local(_yaw.global_position)
		var line := _contact - Vector2(mount.x, mount.z)
		if line.length_squared() > 0.0001:
			bearing = line.angle()
	var swivel := clampf(angle_difference(heading, bearing), -PI / 9, PI / 9)
	_yaw.basis = _yaw_rest.basis * Basis(Vector3.UP, -swivel * smoothstep(0.89, 1.0, p))
	var shimmer := 0.04 * sin(_clock * 26.0)
	# The same plume stays on the same gimballed nozzle as it turns from aft
	# to down. Feed in a little thrust as the inboard arm takes the weight.
	var thrust := lerpf(0.48, 0.53, p) + speed * 0.56 + 0.14 * settling
	_effects.sync_exhausts(_exhausts, thrust * (1.0 + shimmer), _diameter)
	_effects.sync_flashes(_rockets, _rockets, _diameter)
	if _bore_flash != null:
		var life := _ground_shot_age / BORE_FLASH_SECONDS
		_bore_flash.visible = life < 1.0 and is_equal_approx(p, 1.0)
		if _bore_flash.visible:
			var length := lerpf(1.0, 0.12, life)
			var width := 1.0 - life
			_bore_flash.global_transform = _muzzle.global_transform.scaled_local(Vector3(length, width, width) * _diameter)

# A single tapered discharge along the bore gives the cannon a short, hard flash.
# Its motion stays in the luminous gas. The stabilized aircraft holds its aim.
func _create_bore_flash() -> void:
	if _discharge == null:
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		var stations := [Vector2(0.0, 0.014), Vector2(0.027, 0.026), Vector2(0.082, 0.014), Vector2(0.22, 0.001)]
		var colors := [Color("fff6d6"), Color("ffe7ac"), Color("ffb969ad"), Color("ff9d5a00")]
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(material)
		for length_index in stations.size() - 1:
			for segment in 8:
				for offset in [Vector2i(0,0), Vector2i(1,0), Vector2i(1,1), Vector2i(0,0), Vector2i(1,1), Vector2i(0,1)]:
					var i: int = length_index + offset.y
					var ring: Vector2 = stations[i]
					var angle: float = TAU * (segment + offset.x) / 8.0
					surface.set_color(colors[i])
					surface.add_vertex(Vector3(ring.x, cos(angle) * ring.y, sin(angle) * ring.y))
		_discharge = surface.commit()
	_bore_flash = MeshInstance3D.new()
	_bore_flash.name = "CannonDischarge"
	_bore_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bore_flash.mesh = _discharge
	add_child(_bore_flash)

func fire_at(mode: String, target_offset: Vector2, elapsed: float = 0.0, _side: int = 0) -> void:
	if wreck != null:
		return
	var age := maxf(0.0, elapsed)
	match mode:
		AIR:
			if not is_zero_approx(deployment_progress):
				return
			for launcher in _rockets.size():
				_effects.start(self, launcher, FlightEffects.AIR, age)
		CANNON:
			if not is_equal_approx(deployment_progress, 1.0):
				return
			_ground_shot_age = age
			if age < 0.25:
				_contact = target_offset
				_aim = target_offset.angle() if not target_offset.is_zero_approx() else heading
			if age < BORE_FLASH_SECONDS and _bore_flash == null:
				_create_bore_flash()
		_:
			return
	_pose()

func _socket(mode: String, side: int) -> Node3D:
	return _muzzle if mode == CANNON else _rockets[clampi(side, 0, 1)]

func muzzle_screen_offset(mode: String, side: int = 0) -> Vector2:
	var point := to_local(_socket(mode, side).global_position)
	return Vector2(point.x, point.z)

func muzzle_direction_world(mode: String, side: int = 0) -> Vector3:
	return _socket(mode, side).global_basis.x.normalized()

func destroy() -> void:
	if wreck != null:
		return
	if _bore_flash != null:
		_bore_flash.hide()
	_effects.stop()
	var groups := {"Hull": "Trunk", "GunLink": "GunMount", "CannonPitch": "GunMount", "CannonSlide": "GunBarrel"}
	for side in ["P", "N"]:
		groups["Wing" + side] = "Wing" + side
		groups["Engine" + side] = "Engine" + side
	var roles := {}
	for renderer in model_root.find_children("*", "MeshInstance3D", true, false):
		if not renderer.is_visible_in_tree():
			continue
		var joint: Node3D = (renderer as MeshInstance3D).get_parent_node_3d()
		while joint != null and not groups.has(String(joint.name)):
			joint = joint.get_parent_node_3d()
		if joint != null:
			roles[renderer] = groups[String(joint.name)]
	wreck = AirWreck.new()
	_projection.add_child(wreck)
	# Vectored exhaust arrests forward speed. A deployed ship sheds its debris
	# closer to the point of failure than an airframe still cruising.
	wreck.airborne = lerpf(0.48, 1.0, maxf(1.0 - deployment_progress, _speed))
	wreck_age = 0.0
	wreck.begin(model_root, roles, _floor_y)

func is_finished() -> bool:
	return wreck_age >= AirWreck.WRECK_DURATION
