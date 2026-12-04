extends Node3D
## Both modes use one airframe. All weapon sockets follow the folding, banking rig.
const RIG_PATH := "res://assets/models/liberator/liberator_rig.glb"
const AIR := "anti_air_burst"
const CANNON := "defender_cannon"
const FlightEffects = preload("res://scripts/visuals/viking_effects.gd")
const AirWreck = preload("res://scripts/visuals/viking_wreck.gd")
const HOVER_HEIGHT := 0.27

# On entering defender mode the side fans brake first, the aft pylons swing out
# and the chin breech finally lowers and extends. Packing samples the same path.
const FOLD_WINDOWS := {
	"EngineP": Vector2(0.02, 0.61), "EngineN": Vector2(0.02, 0.61),
	"WingP": Vector2(0.14, 0.79), "WingN": Vector2(0.14, 0.79),
	"CannonPitch": Vector2(0.37, 0.80), "CannonSlide": Vector2(0.57, 0.985)
}

var heading := 0.0
var deployment_progress := 0.0
var wreck_age := -1.0
var wreck: AirWreck
var model_root: Node3D

var _projection := Node3D.new()
var _facing := Node3D.new()
var _body := Node3D.new()
var _centered := Node3D.new()
var _joints: Dictionary = {}
var _flight_pose: Dictionary = {}
var _defender_pose: Dictionary = {}
var _rockets: Array[Node3D] = []
var _exhausts: Array[Node3D] = []
var _fan_nozzles: Array[Node3D] = []
var _cannon_ports: Array[Node3D] = []
var _yaw: Node3D
var _slide: Node3D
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
var _fan_effects := FlightEffects.new()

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

	for key in FOLD_WINDOWS:
		var live := model_root.find_child(key, true, false) as Node3D
		var marker := model_root.find_child("Defender" + key, true, false) as Node3D
		if live == null or marker == null:
			return false
		var parent := live.get_parent_node_3d()
		var end_parent := model_root.find_child("Defender" + String(parent.name), true, false) as Node3D
		var parent_frame := end_parent.global_transform if end_parent != null else parent.global_transform
		_joints[key] = live
		_flight_pose[key] = live.transform
		_defender_pose[key] = parent_frame.affine_inverse() * marker.global_transform

	_yaw = model_root.find_child("CannonYaw", true, false)
	_muzzle = model_root.find_child("CannonMuzzle", true, false)
	_slide = _joints.CannonSlide
	if _yaw == null or _muzzle == null:
		return false
	_yaw_rest = _yaw.transform
	for side in ["P", "N"]:
		_rockets.append(model_root.find_child("Missile" + side, true, false))
		_exhausts.append(model_root.find_child("Exhaust" + side, true, false))
		_fan_nozzles.append(model_root.find_child("HoverJet" + side, true, false))
		_cannon_ports.append(_muzzle)
	if _rockets.has(null) or _exhausts.has(null) or _fan_nozzles.has(null):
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
	var braking := sin(PI * p)
	var speed := _speed * (1.0 - p)
	var kick := (1.0 - smoothstep(0.025, 0.18, _ground_shot_age)) * p
	_facing.rotation.y = -heading
	var bob := sin(_clock * 2.15) * lerpf(0.012, 0.005, p)
	_body.position = Vector3(-0.019 * kick, HOVER_HEIGHT + bob + 0.034 * braking, 0.0)
	_body.basis = Basis(Vector3.RIGHT, _bank) * Basis(Vector3.BACK, 0.09 * braking - 0.065 * speed + 0.045 * kick)
	for key in _joints:
		var window: Vector2 = FOLD_WINDOWS[key]
		var t := smoothstep(window.x, window.y, p)
		var rest: Transform3D = _flight_pose[key]
		var deployed: Transform3D = _defender_pose[key]
		_joints[key].transform = rest.interpolate_with(deployed, t)
	_yaw.transform = _yaw_rest
	var bearing := _aim
	if _contact.is_finite():
		var mount := to_local(_yaw.global_position)
		var line := _contact - Vector2(mount.x, mount.z)
		if line.length_squared() > 0.0001:
			bearing = line.angle()
	var swivel := clampf(angle_difference(heading, bearing), -0.42, 0.42)
	_yaw.basis = _yaw_rest.basis * Basis(Vector3.UP, -swivel * smoothstep(0.57, 0.90, p))
	_slide.position -= _slide.basis.x.normalized() * (0.055 * _diameter * kick)
	var shimmer := 0.04 * sin(_clock * 26.0)
	var forward_thrust := lerpf(0.48 + speed * 0.56, 0.12, p) * (1.0 + shimmer)
	_effects.sync_exhausts(_exhausts, forward_thrust, _diameter)
	_fan_effects.sync_exhausts(_fan_nozzles, smoothstep(0.08, 0.72, p) * (0.53 + shimmer), _diameter)
	_effects.sync_flashes(_cannon_ports, _rockets, _diameter)

func fire_at(mode: String, target_offset: Vector2, elapsed: float = 0.0, side: int = 0) -> void:
	if wreck != null or mode not in [AIR, CANNON]:
		return
	var age := maxf(0.0, elapsed)
	if mode == CANNON:
		_ground_shot_age = age
		if age < 0.25:
			_contact = target_offset
			_aim = target_offset.angle() if not target_offset.is_zero_approx() else heading
	var index := clampi(side, 0, 1)
	_effects.start(self, index, FlightEffects.AIR if mode == AIR else CANNON, age)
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
	_effects.stop()
	_fan_effects.stop()
	var groups := {"Hull": "Trunk", "CannonPitch": "GunMount", "CannonSlide": "GunBarrel"}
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
	# Extended fans arrest forward speed. A deployed ship sheds its debris
	# closer to the point of failure than an airframe still cruising.
	wreck.airborne = lerpf(0.48, 1.0, maxf(1.0 - deployment_progress, _speed))
	wreck_age = 0.0
	wreck.begin(model_root, roles, _floor_y)

func is_finished() -> bool:
	return wreck_age >= AirWreck.WRECK_DURATION
