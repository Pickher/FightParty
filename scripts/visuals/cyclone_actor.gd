extends Node3D
## One tracked gun carriage. +X forward, +Z starboard. The turret tracks in world space.
const RIG_PATH := "res://assets/models/cyclone/cyclone_rig.glb"
const GROUND := "rapid_pod"
const AIR := "typhoon_air"
const TreadBank = preload("res://scripts/visuals/tank_treads.gd")
const MuzzleEffects = preload("res://scripts/visuals/viking_effects.gd")

var heading := 0.0
var turret_heading := 0.0
var model_root: Node3D
var _projection := Node3D.new()
var _body := Node3D.new()
var _rocker := Node3D.new()
var _centered := Node3D.new()
var _turret: Node3D
var _pods: Array[Node3D] = []
var _rest: Array[Transform3D] = []
var _rapid: Array[Node3D] = []
var _typhoon: Array[Node3D] = []
var _firing_ports: Array[Node3D] = []
var _banks: Array[TreadBank] = []
var _hubs: Array[Node3D] = []
var _travel := PackedFloat64Array([0.0, 0.0])
var _sprite_phase := 0.0
var _shot_age := PackedFloat32Array([2.0, 2.0])
var _last_modes := [GROUND, GROUND]
var _effects := MuzzleEffects.new()
var _diameter := 1.0
var _speed := 0.0
var _bank := 0.0
var _gun_pitch := 0.0
var _saved_aim := 0.0
var _aim_hold := 0.0

func setup(model: PackedScene, bounds: AABB, initial_heading: float) -> bool:
	if model == null:
		return false
	model_root = model.instantiate() as Node3D
	if model_root == null:
		return false
	add_child(_projection)
	_projection.add_child(_body)
	_body.add_child(_rocker)
	_rocker.add_child(_centered)
	_centered.add_child(model_root)
	_diameter = maxf(0.001, maxf(bounds.size.x, bounds.size.z))
	_centered.scale = Vector3.ONE / _diameter
	_centered.position = -bounds.get_center() / _diameter
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var shear := 0.48 * smoothstep(0.86, 0.998, camera.global_basis.z.normalized().dot(Vector3.UP))
		_projection.basis = Basis(Vector3.RIGHT, Vector3(0, 1, -shear), Vector3.BACK)
		_projection.position.z = -0.5 * bounds.size.y / _diameter * shear
	_turret = model_root.find_child("Turret", true, false)
	if _turret == null:
		return false
	for suffix in ["P", "N"]:
		var pod := model_root.find_child("Pod" + suffix, true, false) as Node3D
		var rapid := model_root.find_child("Rapid" + suffix, true, false) as Node3D
		var typhoon := model_root.find_child("Typhoon" + suffix, true, false) as Node3D
		if pod == null or rapid == null or typhoon == null:
			return false
		_pods.append(pod)
		_rest.append(pod.transform)
		_rapid.append(rapid)
		_typhoon.append(typhoon)
		_firing_ports.append(rapid)
		for section in ["Front", "Rear"]:
			var carrier := model_root.find_child("CycloneTrack" + section + suffix, true, false) as Node3D
			var hub := model_root.find_child("Hub" + section + suffix, true, false) as Node3D
			var belt := TreadBank.new()
			if carrier == null or hub == null or not belt.setup(carrier):
				belt.renderer.free()
				return false
			_banks.append(belt)
			_hubs.append(hub)
	heading = initial_heading
	turret_heading = heading
	_saved_aim = heading
	_pose()
	return true

func set_sprite_pose(hull_heading: float, aim_heading: float, phase: float) -> void:
	heading = hull_heading
	turret_heading = aim_heading if is_finite(aim_heading) else heading
	_saved_aim = turret_heading
	_sprite_phase = fposmod(phase, 1.0)
	# The atlas samples both banks over half a hull length per cycle.
	for side in 2:
		_set_bank_travel(side, _sprite_phase * 0.5 * _diameter)
	_pose()

func travel_phase() -> float:
	return _sprite_phase

func _set_bank_travel(side: int, travel: float) -> void:
	_travel[side] = travel
	for index in range(side * 2, side * 2 + 2):
		_banks[index].material.set_shader_parameter("distance_traveled", travel)
		_hubs[index].rotation.z = -travel / (0.27 if index % 2 == 0 else 0.235)

func advance(delta: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	var dt := maxf(0.0, delta)
	if dt <= 0.0:
		return
	var previous := heading
	heading = rotate_toward(heading, desired_heading, 3.75 * dt)
	var turn := angle_difference(previous, heading)
	# A pivot turn drives the belts in opposite directions even at zero translation.
	if not is_zero_approx(distance) or not is_zero_approx(turn):
		_sprite_phase = fposmod(_sprite_phase + 2.0 * absf(distance) + 0.56 * absf(turn), 1.0)
		for side in 2:
			var differential := (-1.0 if side == 0 else 1.0) * turn * 0.405
			_set_bank_travel(side, _travel[side] + distance * _diameter + differential)
	_speed = move_toward(_speed, clampf(absf(distance) / dt, 0.0, 1.0), 4.5 * dt)
	_bank = move_toward(_bank, clampf(turn / dt * 0.027, -0.070, 0.070) * _speed, 0.44 * dt)
	_aim_hold = maxf(0.0, _aim_hold - dt)
	if _aim_hold <= 0.0:
		_saved_aim = aim_heading if is_finite(aim_heading) else heading
	turret_heading = rotate_toward(turret_heading, _saved_aim, 6.2 * dt)
	var aiming_high := false
	for side in 2:
		_shot_age[side] += dt
		if _last_modes[side] == AIR and _shot_age[side] < 0.65:
			aiming_high = true
	_gun_pitch = move_toward(_gun_pitch, 0.23 if aiming_high else 0.0, 1.5 * dt)
	_effects.advance(dt)
	_pose()

func _pose() -> void:
	_body.rotation.y = -heading
	var drive_phase := (_travel[0] + _travel[1]) * 10.0
	_rocker.position.y = sin(drive_phase * 1.9) * _speed * 0.004
	_rocker.basis = Basis(Vector3.RIGHT, _bank) * Basis(Vector3.BACK, sin(drive_phase) * _speed * 0.013)
	_turret.rotation.y = -angle_difference(heading, turret_heading)
	for side in 2:
		var air: bool = _last_modes[side] == AIR
		var age: float = _shot_age[side]
		var recoil := 1.0 - smoothstep(0.013, 0.16 if air else 0.083, age)
		var seat := _rest[side]
		_pods[side].transform = Transform3D(
			seat.basis * Basis(Vector3.BACK, _gun_pitch + recoil * (0.044 if air else 0.020)),
			seat.origin - Vector3.RIGHT * recoil * (0.059 if air else 0.032) * _diameter)
	_effects.sync_flashes(_firing_ports, _firing_ports, _diameter)
	for side in 2:
		var flash := _effects.flashes[side]
		if flash != null and flash.visible:
			# A rapid burst can keep a port lit; keep the brass and adjacent doors visible.
			flash.scale *= 0.85 if _last_modes[side] == AIR else 0.48

func fire_at(mode: String, target_offset: Vector2, elapsed: float = 0.0, side: int = 0) -> void:
	if mode not in [AIR, GROUND]:
		return
	var index := clampi(side, 0, 1)
	var age := maxf(0.0, elapsed)
	var hold := (0.28 if mode == AIR else 0.14) - age
	if hold > 0.0:
		var pivot := to_local(_turret.global_position)
		var line := target_offset - Vector2(pivot.x, pivot.z)
		if not line.is_zero_approx():
			_saved_aim = line.angle()
			_aim_hold = hold
	_last_modes[index] = mode
	_shot_age[index] = age
	_firing_ports[index] = _socket(mode, index)
	_effects.start(self, index, MuzzleEffects.AIR, age)
	_pose()

func _socket(mode: String, side: int) -> Node3D:
	var index := clampi(side, 0, 1)
	return _typhoon[index] if mode == AIR else _rapid[index]

func muzzle_world(mode: String, side: int = 0) -> Vector3:
	return _socket(mode, side).global_position

func muzzle_screen_offset(mode: String, side: int = 0) -> Vector2:
	var p := to_local(muzzle_world(mode, side))
	return Vector2(p.x, p.z)

func muzzle_direction_world(mode: String, side: int = 0) -> Vector3:
	return _socket(mode, side).global_basis.x.normalized()
