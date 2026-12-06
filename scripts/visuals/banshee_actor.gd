extends Node3D
## A rigid airframe with two independently driven lift fans and recoil on each launch pack.
const RIG_PATH := "res://assets/models/banshee/banshee_rig.glb"
const ROCKETS := "backlash_rockets"
const Ignition = preload("res://scripts/visuals/viking_effects.gd")
const HOVER_HEIGHT := 0.26
const HOVER_HZ := 3.125
const FLIGHT_HZ := 5.0
const DRIVE_ACCEL := 4.7
# The atlas takes its first frame after 24 ticks of fan and hinge warm-up.
const ATLAS_WARMUP_STEPS := 24
const ATLAS_STEP := 1.0 / 60.0

var heading := 0.0
var _projection := Node3D.new()
var _facing := Node3D.new()
var _body := Node3D.new()
var _centered := Node3D.new()
var _ducts: Array[Node3D] = []
var _rotors: Array[Node3D] = []
var _launchers: Array[Node3D] = []
var _muzzles: Array[Node3D] = []
var _rotor_rest: Array[Basis] = []
var _launcher_rest: Array[Transform3D] = []
var _surfaces: Array[MeshInstance3D] = []
var _effects := Ignition.new()
var _diameter := 1.0
var _time := 0.0
var _drive := 0.0
var _bank := 0.0
var _tilt := 0.0
var _tilt_rate := 0.0
var _phase := 0.0
var _aim := 0.0
var _cloaked := false
static var _cloak: StandardMaterial3D
static var _flight_atlas_origin := _atlas_phase_origin()

func setup(model: PackedScene, bounds: AABB, initial_heading: float) -> bool:
	if model == null:
		return false
	var rig := model.instantiate() as Node3D
	if rig == null:
		return false
	add_child(_projection)
	_projection.add_child(_facing)
	_facing.add_child(_body)
	_body.add_child(_centered)
	_centered.add_child(rig)
	for suffix in ["P","N"]:
		var duct := rig.find_child("Duct" + suffix, true, false) as Node3D
		var rotor := rig.find_child("Rotor" + suffix, true, false) as Node3D
		var launcher := rig.find_child("Launcher" + suffix, true, false) as Node3D
		var muzzle := rig.find_child("Muzzle" + suffix, true, false) as Node3D
		if duct == null or rotor == null or launcher == null or muzzle == null:
			return false
		_ducts.append(duct)
		_rotors.append(rotor)
		_rotor_rest.append(rotor.basis)
		_launchers.append(launcher)
		_launcher_rest.append(launcher.transform)
		_muzzles.append(muzzle)
	for node in rig.find_children("*", "MeshInstance3D", true, false):
		_surfaces.append(node as MeshInstance3D)
	_diameter = maxf(0.001, maxf(bounds.size.x, bounds.size.z))
	_centered.scale = Vector3.ONE / _diameter
	_centered.position = -bounds.get_center() / _diameter
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var shear := 0.32 * smoothstep(0.86, 0.995, camera.global_basis.z.normalized().dot(Vector3.UP))
		_projection.basis = Basis(Vector3.RIGHT, Vector3(0, 1, -shear), Vector3.BACK)
		_projection.position.z = HOVER_HEIGHT * shear
	heading = initial_heading
	_aim = heading
	_pose()
	return true

func set_cloaked(value: bool) -> void:
	if _cloaked == value:
		return
	_cloaked = value
	if value and _cloak == null:
		_cloak = StandardMaterial3D.new()
		_cloak.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_cloak.albedo_color = Color(0.29, 0.49, 0.60, 0.36)
		_cloak.metallic = 0.42
		_cloak.roughness = 0.24
		_cloak.rim_enabled = true
		_cloak.rim = 0.82
		_cloak.rim_tint = 0.58
	for mesh in _surfaces:
		mesh.material_override = _cloak if value else null

func advance(delta: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	if delta <= 0.0:
		return
	var previous := heading
	heading = rotate_toward(heading, desired_heading, delta * 3.9)
	_bank = lerpf(_bank, clampf(angle_difference(previous, heading) / delta * 0.13, -0.31, 0.31),
			1.0 - exp(-7.0 * delta))
	_advance_flight(delta, clampf(absf(distance) / delta, 0.0, 1.0))
	_aim = rotate_toward(_aim, aim_heading if is_finite(aim_heading) else heading, 5.5 * delta)
	_effects.advance(delta)
	_pose()

static func _spin_turns(dt: float, old_drive: float, new_drive: float) -> float:
	return dt * lerpf(HOVER_HZ, FLIGHT_HZ, (old_drive + new_drive) * 0.5)

static func _atlas_phase_origin() -> float:
	var turns := 0.0
	var speed := 0.0
	for step in ATLAS_WARMUP_STEPS:
		var next := move_toward(speed, 1.0, ATLAS_STEP * DRIVE_ACCEL)
		turns += _spin_turns(ATLAS_STEP, speed, next)
		speed = next
	return fposmod(turns, 1.0)

func travel_phase(moving: bool = false) -> float:
	var origin := _flight_atlas_origin if moving else fposmod(ATLAS_WARMUP_STEPS * ATLAS_STEP * HOVER_HZ, 1.0)
	return fposmod(_phase / TAU - origin, 1.0)

func set_sprite_pose(hull_heading: float, aim_heading: float, phase: float, moving: bool = false) -> void:
	heading = hull_heading
	_aim = aim_heading if is_finite(aim_heading) else heading
	_bank = 0.0
	_drive = 0.0
	_tilt = 0.0
	_tilt_rate = 0.0
	_phase = 0.0
	_time = 0.0
	var target := 1.0 if moving else 0.0
	for step in ATLAS_WARMUP_STEPS:
		_advance_flight(ATLAS_STEP, target)
	_advance_flight(fposmod(phase, 1.0) / (FLIGHT_HZ if moving else HOVER_HZ), target)
	_pose()

func _advance_flight(delta: float, drive_target: float) -> void:
	var previous_drive := _drive
	_drive = move_toward(_drive, drive_target, delta * DRIVE_ACCEL)
	# A damped hinge transfers thrust into forward flight; on braking the cowls
	# cross neutral slightly before settling. Closed-form spring is independent of frame rate.
	var target := deg_to_rad(-26.0) * _drive
	var displacement := _tilt - target
	var decay := exp(-6.4 * delta)
	var c := cos(8.8 * delta)
	var s := sin(8.8 * delta)
	var velocity := (_tilt_rate + 6.4 * displacement) / 8.8
	_tilt = target + decay * (displacement * c + velocity * s)
	_tilt_rate = decay * (_tilt_rate * c - (6.4 * velocity + 8.8 * displacement) * s)
	_phase = fposmod(_phase + TAU * _spin_turns(delta, previous_drive, _drive), TAU)
	_time = fmod(_time + delta, 360.0)

func _pose() -> void:
	_facing.rotation.y = -heading
	var bob := sin(2.2 * _time) * lerpf(0.011, 0.005, _drive)
	_body.position.y = HOVER_HEIGHT + bob
	_body.basis = Basis(Vector3.RIGHT, _bank) * Basis(Vector3.BACK, deg_to_rad(-8.0) * _drive)
	var yaw := -clampf(angle_difference(heading, _aim), -0.28, 0.28)
	for side in 2:
		var hand := 1.0 if side == 0 else -1.0
		_ducts[side].rotation.z = _tilt + hand * _bank * 0.18
		_rotors[side].basis = _rotor_rest[side] * Basis(Vector3.UP, hand * _phase)
		var age := float(_effects.ages[side])
		var kick := (1.0 - smoothstep(0.010, 0.105, age)) * 0.035
		var pose := _launcher_rest[side]
		pose.basis *= Basis(Vector3.UP, yaw)
		_launchers[side].transform = pose.translated_local(Vector3(-kick, 0, 0))
	_effects.sync_flashes(_muzzles, _muzzles, _diameter)

func fire_at(mode: String, target_offset: Vector2, elapsed: float = 0.0, side: int = 0) -> void:
	if mode != ROCKETS:
		return
	if not target_offset.is_zero_approx() and elapsed < Ignition.AIR_LIFE:
		_aim = target_offset.angle()
	_effects.start(self, clampi(side, 0, 1), Ignition.AIR, elapsed)
	_pose()

func muzzle_screen_offset(_mode: String, side: int = 0) -> Vector2:
	var p := to_local(_muzzles[clampi(side, 0, 1)].global_position)
	return Vector2(p.x, p.z)

func muzzle_direction_world(_mode: String, side: int = 0) -> Vector3:
	return _muzzles[clampi(side, 0, 1)].global_basis.x.normalized()
