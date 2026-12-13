extends Node3D
## The source is a side-on guard. Solve both ankle targets from the scanned
## joints, and keep the two crescents in a single rigid frame at the right palm.
const RIG_PATH := "res://assets/models/dark_templar/dark_templar_rig.glb"
const MODE := "warp_blades"
const PREP_DURATION := 0.217
const SLASH_DURATION := 0.676
const BLINK_DURATION := 0.36
const WRECK_DURATION := 0.95
const STRIDE := 1.19
const WALK_RATE := 1.86
const STANCE := 0.52
const TURN_RATE := 8.9
const BREATH_RATE := 2.75
const Phase = preload("res://scripts/visuals/dark_templar_phase.gdshader")
const Dissolve = preload("res://scripts/visuals/vanguard_phase.gdshader")
const Sweep = preload("res://scripts/visuals/dark_templar_sweep.gd")

const Cut = Sweep.Cut
const CUT_COUNT := Cut.DROP + 1

var attack_style: int = Cut.SWEEP
var heading := 0.0
var slash_age := INF
var blink_age := INF
var death_age := -1.0
var model_root: Node3D
var _projection := Node3D.new()
var _facing := Node3D.new()
var _joint := {}
var _bind := {}
var _dying := {}
var _height := 0.0
var _floor := 0.0
var _diameter := 1.0
var _surfaces: Array[MeshInstance3D] = []
var _phase := {}
var _dissolve := {}
var _material_shader: Shader
var _sweep := Sweep.new()
var _clock := 0.0
var _stride := 0.0
var _moving := 0.0
var _turn := 0.0
var _direction := 1.0
var _look := 0.0
var _aim := 0.0
var _windup := 0.0
var _preparing := false
var _cloaked := false
var _merge_progress := -1.0
var _merge_heading := 0.0

func setup(model: PackedScene, bounds: AABB, initial_heading: float) -> bool:
	if not model or bounds.size.y <= 0.0:
		return false
	add_child(_projection)
	_projection.add_child(_facing)
	model_root = model.instantiate() as Node3D
	_facing.add_child(model_root)
	var names := PackedStringArray(["Pelvis", "Chest", "Head", "Cape", "CapeStreamer", "Veil", "Scythe", "WristLShell", "GripL"])
	for side in ["L", "R"]:
		for joint in ["Hip", "Knee", "Ankle", "Sole", "Shoulder", "Elbow", "Wrist", "Guard"]:
			names.append(joint + side)
	for side in ["A", "B"]:
		for point in ["BladeBase", "BladeMid", "BladeTip"]:
			names.append(point + side)
	for key in names:
		var part := model_root.find_child(key, true, false) as Node3D
		if not part:
			push_error("Dark Templar rig is missing " + key)
			return false
		_joint[key] = part
		_bind[key] = part.transform
	for surface in model_root.find_children("*", "MeshInstance3D", true, false):
		_surfaces.append(surface)
	_height = bounds.size.y
	_diameter = _height / 1.38
	_floor = bounds.position.y
	var hips: Vector3 = _joint.Pelvis.position
	model_root.scale = Vector3.ONE / _diameter
	model_root.position = -Vector3(hips.x, _floor + 0.45 * _height, hips.z) / _diameter
	var camera := get_viewport().get_camera_3d()
	if camera:
		var overhead := smoothstep(0.86, 0.995, camera.global_basis.z.normalized().dot(Vector3.UP))
		_projection.basis = Basis(Vector3.RIGHT, Vector3(0, 1, -0.59 * overhead), Vector3.BACK)
	model_root.add_child(_sweep)
	_sweep.setup(_joint)
	heading = initial_heading
	_aim = heading
	_pose()
	return true

func set_cloaked(active: bool) -> void:
	if active != _cloaked and death_age < 0.0:
		_cloaked = active
		_materials()

func travel_phase() -> float:
	return _stride

func set_attack_preparation(strike: int, offset: Vector2, seconds: float, style: int = Cut.SWEEP) -> void:
	_preparing = strike == 0 and seconds >= 0.0 and seconds <= PREP_DURATION and slash_age >= SLASH_DURATION
	if _preparing:
		attack_style = style
		_windup = 1.0 - seconds / PREP_DURATION
		if not offset.is_zero_approx():
			_aim = offset.angle()

func fire_at(side: int, offset: Vector2, age: float = 0.0, style: int = Cut.SWEEP) -> void:
	if side != 0 or death_age >= 0.0 or age >= SLASH_DURATION or _merge_progress >= 0.0:
		return
	attack_style = style
	_aim = offset.angle() if not offset.is_zero_approx() else heading
	heading = _aim - clampf(angle_difference(heading, _aim), -0.48, 0.48)
	_preparing = false
	_windup = 0.0
	slash_age = maxf(0.0, age)
	_pose()

func blink(age: float = 0.0) -> void:
	if death_age >= 0.0 or age >= BLINK_DURATION or _merge_progress >= 0.0:
		return
	blink_age = maxf(0.0, age)
	_turn = 0.0
	_moving = 0.0
	_pose()

# A future pair controller owns partner selection, the shared clock and the
# Archon spawn. Only the actor's facing and a world-space socket live here.
func set_merge_pose(partner_kind: String, target_offset: Vector2, progress: float) -> bool:
	if partner_kind not in ["dark_templar", "high_templar"] or death_age >= 0.0:
		return false
	if not is_finite(progress) or not target_offset.is_finite():
		return false
	_merge_progress = clampf(progress, 0.0, 1.0)
	_merge_heading = heading if target_offset.is_zero_approx() else target_offset.angle()
	_pose()
	return true

func clear_merge_pose() -> void:
	_merge_progress = -1.0
	if death_age < 0.0:
		_pose()

func merge_anchor() -> Vector3:
	return _joint.Chest.to_global(Vector3(0.0, 0.11 * _height, 0.0))

func advance(dt: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	if dt <= 0.0:
		return
	if death_age >= 0.0:
		death_age += dt
		_death_pose()
		return
	var old := heading
	var target := desired_heading
	if slash_age < 0.345 or _preparing:
		target = _aim
	elif is_finite(aim_heading) and absf(distance) < 0.00001:
		target = aim_heading
	heading = rotate_toward(heading, target, dt * TURN_RATE)
	_look = move_toward(_look, clampf(angle_difference(heading, target), -0.48, 0.48), dt * 6.0)
	var turn := angle_difference(old, heading) * 0.22
	var travel := absf(distance) + absf(turn)
	_stride = fposmod(_stride + minf(travel / STRIDE, dt * WALK_RATE), 1.0)
	_moving = move_toward(_moving, float(travel > 0.00001), dt * 7.0)
	if absf(distance) > 0.00001:
		_direction = signf(distance)
	_turn = move_toward(_turn, turn / maxf(travel, 0.00001), dt * 8.0)
	_clock = fmod(_clock + dt, 160.0)
	if not _preparing:
		_windup = move_toward(_windup, 0.0, dt * 9.0)
	blink_age += dt
	slash_age += dt
	_pose()

func set_sprite_pose(facing: float, action: StringName, phase: float, style: int = Cut.SWEEP) -> void:
	attack_style = style
	var t := clampf(phase, 0.0, 1.0)
	death_age = -1.0
	model_root.show()
	_merge_progress = -1.0
	heading = facing
	_aim = facing
	_turn = 0.0
	_direction = 1.0
	_look = 0.0
	_moving = float(action == &"move")
	_stride = fposmod(t, 1.0)
	_clock = _stride * TAU / BREATH_RATE if action == &"idle" else 0.0
	_preparing = action == &"prepare"
	_windup = t if _preparing else 0.0
	slash_age = t * SLASH_DURATION if action == &"attack" else INF
	blink_age = t * BLINK_DURATION if action == &"blink" else INF
	_pose()
	if action == &"death":
		destroy()
		death_age = t * WRECK_DURATION
		_death_pose()

func _pose() -> void:
	var merging := _merge_progress >= 0.0
	_facing.rotation.y = -lerp_angle(heading, _merge_heading, smoothstep(0.0, 0.3, _merge_progress)) if merging else -heading
	var cut := 0.0 if merging else maxf(smoothstep(0.0, 1.0, _windup), 1.0 - smoothstep(0.486, SLASH_DURATION, slash_age))
	var travel := 0.0 if merging else _moving * (1.0 - cut)
	var arrival := 1.0 - smoothstep(0.10, BLINK_DURATION, blink_age)
	var wave := sin(TAU * _stride) * travel
	# Phase zero is left heel strike. Counter-rotate the shoulders and
	# pelvis about their own squared stance, not the sculpt's guard.
	var lead := cos(TAU * _stride) * _direction
	var breath := sin(_clock * BREATH_RATE) * (1.0 - travel)
	var turn := -clampf(angle_difference(heading, _aim), -0.48, 0.48) * cut
	var sample := slash_age if not merging and slash_age < SLASH_DURATION else 0.0
	_sweep.style = attack_style
	var drive := Sweep.drive(sample) * cut
	var lunge := _sweep.lunge(sample) * cut
	var twist := (0.397 + 0.195 * lead) * travel + _sweep.twist(sample) * cut
	var pitch := -0.105 * travel - 0.16 * arrival + _sweep.lean(sample) * cut + 0.018 * breath
	var shift := Vector3(0.018 * travel + 0.065 * arrival + lunge.x - 0.076 * cut,
		-0.084 * arrival + lunge.y + 0.008 * breath - travel * (0.041 + 0.032 * cos(2 * TAU * _stride)), -0.027 * wave + lunge.z)
	_joint.Pelvis.basis = Basis(Vector3.UP, (1.10 - 0.29 * lead) * travel + _sweep.hip_turn(sample) * cut)
	_plant(shift, travel, drive)
	_joint.Chest.basis = Basis(Vector3.UP, twist + turn) * Basis(Vector3.BACK, pitch)
	_joint.Head.basis = Basis(Vector3.UP, -twist + 0.24 * cut * twist + 0.065 * travel - _look) * Basis(Vector3.BACK, -0.83 * pitch + 0.028 * travel * sin(TAU * _stride * 2.0))
	# The long cloth lags the shoulders and lifts as the stride accelerates.
	var flutter := sin(TAU * _stride - 0.78) * travel
	_joint.Veil.basis = Basis(Vector3.BACK, 0.074 * flutter + 0.07 * arrival + 0.028 * breath)
	_joint.Cape.basis = Basis(Vector3.UP, -0.52 * twist) * Basis(Vector3.BACK, -0.16 * travel - 0.24 * arrival + 0.047 * flutter)
	_joint.CapeStreamer.basis = Basis(Vector3.UP, -0.59 * twist + 0.11 * flutter) * Basis(Vector3.BACK, -0.27 * travel - 0.33 * arrival + 0.046 * breath)
	_sweep.pose(travel, lead, sample, cut, turn)
	_joint.Chest.basis = _joint.Pelvis.basis.inverse() * _joint.Chest.basis
	_materials()

func _foot(side: String, phase: float, travel: float, sign_side: float, lunge: float) -> Transform3D:
	var swing := clampf((phase - STANCE) / (1.0 - STANCE), 0.0, 1.0)
	var drive := lerpf(_direction, -sign_side * _turn, absf(_turn))
	var progress := 0.5 * STANCE - phase + smoothstep(0.0, 1.0, swing)
	var stride := STRIDE * _diameter * progress * drive
	var roll := (0.08 * (1.0 - smoothstep(0.0, 0.14, phase)) - 0.36 * smoothstep(0.25, STANCE, phase)
		+ 0.44 * smoothstep(0.10, 0.84, swing)) * drive * travel
	if side == "R":
		roll -= 0.25 * lunge
	var basis := Basis(Vector3.BACK, roll) * Basis(Vector3.UP, 1.03 * travel if side == "R" else 0.0)
	var sole: Vector3 = _bind["Sole" + side].origin
	var hip: Vector3 = _joint.Pelvis.basis * _bind["Hip" + side].origin
	var ankle: Vector3 = _bind["Knee" + side].origin + _bind["Ankle" + side].origin
	# During the cut the back foot pivots in place as the forward boot steps out.
	ankle += _bind["Hip" + side].origin - hip
	if side == "L":
		ankle += Vector3(0.14, 0.0, -0.05) * lunge
	# Both boots roll over a fixed contact point. The turned-out rear foot
	# is shorter, so compensate its toe offset separately.
	var toe := 0.136 if side == "L" else 0.067
	var aim_x := lerpf(ankle.x, stride + toe - hip.x - sole.x, travel)
	var aim_z := lerpf(ankle.z, sign_side * 0.164 - hip.z - sole.z, travel)
	var lift := 0.166 * sin(PI * swing) * travel
	if side == "L":
		lift += 0.044 * sin(PI * lunge)
	var y: float = _floor - _bind.Pelvis.origin.y - hip.y - sole.y + lift
	return Transform3D(basis, Vector3(aim_x, y, aim_z) + sole - basis * sole)

func _plant(shift: Vector3, travel: float, drive: float) -> void:
	var goals := [_foot("L", _stride, travel, -1.0, drive), _foot("R", fposmod(_stride + 0.5, 1.0), travel, 1.0, drive)]
	var rise := INF
	for i in 2:
		var side := "L" if i == 0 else "R"
		var reach: float = (_bind["Knee" + side].origin.length() + _bind["Ankle" + side].origin.length()) * 0.993
		var delta: Vector3 = goals[i].origin - shift
		rise = minf(rise, delta.y + sqrt(maxf(0.0, reach * reach - delta.x * delta.x - delta.z * delta.z)))
	shift.y += minf(0.0, rise)
	_joint.Pelvis.position = _bind.Pelvis.origin + shift
	for i in 2:
		var side := "L" if i == 0 else "R"
		var upper: Vector3 = _bind["Knee" + side].origin
		var lower: Vector3 = _bind["Ankle" + side].origin
		var aim: Vector3 = goals[i].origin - shift
		var axis := aim.normalized()
		var a := upper.length()
		var b := lower.length()
		var dist := clampf(aim.length(), absf(a-b) + 0.0001, a+b - 0.0001)
		var along := (a*a - b*b + dist*dist) / (2.0 * dist)
		var pole := Vector3(1, 0, -0.21 if i == 0 else 0.39 - 0.21 * travel)
		var knee := axis * along + pole.slide(axis).normalized() * sqrt(maxf(0.0, a*a - along*along))
		var forward := Basis(Vector3.UP, 1.02 * travel if i == 1 else 0.0)
		var thigh := Basis(Quaternion(forward * upper.normalized(), knee.normalized())) * forward
		var calf := Basis(Quaternion(forward * lower.normalized(), (aim - knee).normalized())) * forward
		_joint["Hip" + side].basis = _joint.Pelvis.basis.inverse() * thigh
		_joint["Knee" + side].basis = thigh.inverse() * calf
		_joint["Ankle" + side].basis = calf.inverse() * goals[i].basis

func destroy() -> void:
	if death_age >= 0.0:
		return
	_merge_progress = -1.0
	death_age = 0.0
	_sweep.end_cut()
	for key in _joint:
		_dying[key] = _joint[key].transform
	_death_pose()

func _death_pose() -> void:
	if is_finished():
		model_root.hide()
		return
	var stagger := smoothstep(0.0, 0.12, death_age)
	var sink := smoothstep(0.09, 0.54, death_age)
	if sink > 0.0:
		_sweep.set_gripping(false)
	_joint.Pelvis.position = _dying.Pelvis.origin + Vector3(-0.07 * stagger, -0.21 * sink, 0.062 * sink)
	_joint.Chest.basis = _dying.Chest.basis * Basis(Vector3.BACK, 0.29 * stagger - 0.85 * sink) * Basis(Vector3.RIGHT, 0.26 * sink)
	_joint.Head.basis = _dying.Head.basis * Basis(Vector3.BACK, 0.18 * stagger - 0.56 * sink)
	for side in ["L", "R"]:
		var bend := sink * (0.65 if side == "L" else 0.34)
		_joint["Hip"+side].basis = _dying["Hip"+side].basis * Basis(Vector3.BACK, bend)
		_joint["Knee"+side].basis = _dying["Knee"+side].basis * Basis(Vector3.BACK, -1.8 * bend)
		_joint["Ankle"+side].basis = _dying["Ankle"+side].basis * Basis(Vector3.BACK, 0.8 * bend)
		_joint["Shoulder"+side].basis = _dying["Shoulder"+side].basis * Basis(Vector3.BACK, -0.38 * sink)
	_joint.CapeStreamer.basis = _dying.CapeStreamer.basis * Basis(Vector3.BACK, -0.55 * sink)
	_materials()

func is_finished() -> bool:
	return death_age >= WRECK_DURATION

func _materials() -> void:
	var dying := death_age >= 0.0
	var shader: Shader = Dissolve if dying else Phase if _cloaked or blink_age < BLINK_DURATION else null
	var cache := _dissolve if dying else _phase
	if shader != _material_shader:
		_material_shader = shader
		for mesh in _surfaces:
			for i in mesh.mesh.get_surface_count():
				var source := mesh.mesh.surface_get_material(i) as BaseMaterial3D
				if not shader or not source:
					mesh.set_surface_override_material(i, null)
					continue
				if not cache.has(source):
					var mat := ShaderMaterial.new()
					mat.shader = shader
					mat.set_shader_parameter("paint", source.albedo_texture)
					mat.set_shader_parameter("tint", source.albedo_color)
					if dying:
						mat.set_shader_parameter("glow", source.emission_texture)
						mat.set_shader_parameter("finish", source.metallic_texture)
					cache[source] = mat
				mesh.set_surface_override_material(i, cache[source])
	if not shader:
		return
	var floor_y := model_root.to_global(Vector3(0, _floor, 0)).y
	var height := model_root.to_global(Vector3(0, _floor + _height, 0)).y - floor_y
	for mat: ShaderMaterial in cache.values():
		if dying:
			mat.set_shader_parameter("floor_height", floor_y)
			mat.set_shader_parameter("body_height", maxf(height, 0.001))
			mat.set_shader_parameter("cutoff", lerpf(-0.11, 1.20, smoothstep(0.20, 0.86, death_age)))
		else:
			mat.set_shader_parameter("floor_y", floor_y)
			mat.set_shader_parameter("height", height)
			mat.set_shader_parameter("cloak", 1.0 if _cloaked else 0.0)
			mat.set_shader_parameter("arrival", smoothstep(0.012, 0.195, blink_age))
