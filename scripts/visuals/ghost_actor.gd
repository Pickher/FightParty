extends Node3D
## Distance-driven Ghost gait and one shouldered-rifle action shared by all three releases.
const RIG_PATH := "res://assets/models/ghost/ghost_rig.glb"
const Cloak = preload("res://scripts/visuals/ghost_cloak.gdshader")
const WALK_CYCLE := 0.94
const MAX_WALK_RATE := 1.32 # Full strides per second at a brisk march.
const FIRE_DURATION := 0.32
const AIM_RAISE_TIME := 0.40
const STANCE := 0.59

var heading := 0.0
var aim_weight := 0.0
var cloak_amount := 0.0
var shot_age := INF
var model_root: Node3D

var _projection := Node3D.new()
var _facing := Node3D.new()
var _joint: Dictionary = {}
var _rest: Dictionary = {}
var _grip_offsets: Array[Vector3] = []
var _surfaces: Array[MeshInstance3D] = []
var _cloak_material: ShaderMaterial
var _last_field := Vector3(INF, INF, INF)
var _height := 1.0
var _footprint := 1.0
var _floor := 0.0
var _time := 0.0
var _phase := 0.0
var _movement := 0.0
var _turn := 0.0
var _direction := 1.0
var _aim_heading := 0.0
var _aiming := false

func setup(model: PackedScene, bounds: AABB, initial_heading: float) -> bool:
	if model == null or bounds.size.y < 0.001:
		return false
	model_root = model.instantiate() as Node3D
	if model_root == null:
		return false
	add_child(_projection)
	_projection.add_child(_facing)
	_facing.add_child(model_root)
	for key in ["Pelvis","Chest","Head","Rifle","Grip","ForeGrip","Muzzle",
			"HipL","KneeL","AnkleL","SoleL","HipR","KneeR","AnkleR","SoleR",
			"ShoulderL","ElbowL","WristL","ShoulderR","ElbowR","WristR"]:
		var part := model_root.find_child(key, true, false) as Node3D
		if part == null:
			return false
		_joint[key] = part
		_rest[key] = part.transform
	# The hands can use slightly different wrist-to-handle offsets on a new
	# scan. Bind once to the rigid weapon, in the weapon's coordinate system.
	for side in ["L", "R"]:
		var handle: Node3D = _joint.ForeGrip if side == "L" else _joint.Grip
		var wrist: Node3D = _joint["Wrist" + side]
		_grip_offsets.append(_joint.Rifle.to_local(wrist.global_position) - handle.position)
	for mesh in model_root.find_children("*", "MeshInstance3D", true, false):
		_surfaces.append(mesh as MeshInstance3D)
	_height = bounds.size.y
	_footprint = _height / 1.40
	_floor = bounds.position.y
	var pelvis := model_root.to_local(_joint.Pelvis.global_position)
	model_root.scale = Vector3.ONE / _footprint
	# Anchor the human to the map at the hips; the front-heavy rifle changes
	# its bounding box every time the hands raise it.
	model_root.position = -Vector3(pelvis.x, _floor + _height * 0.43, pelvis.z) / _footprint
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var shear := 0.62 * smoothstep(0.86, 0.995, camera.global_basis.z.normalized().dot(Vector3.UP))
		_projection.basis = Basis(Vector3.RIGHT, Vector3(0, 1, -shear), Vector3.BACK)
	heading = initial_heading
	_aim_heading = heading
	_pose()
	return true

func set_aiming(active: bool) -> void:
	_aiming = active

func fire_at(target_offset: Vector2, elapsed: float = 0.0) -> void:
	if elapsed >= FIRE_DURATION:
		return
	if not target_offset.is_zero_approx():
		_aim_heading = target_offset.angle()
		var turn := angle_difference(heading, _aim_heading)
		heading = _aim_heading - clampf(turn, -0.74, 0.74)
	shot_age = maxf(0.0, elapsed)
	_pose()

func advance(delta: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	if delta <= 0.0:
		return
	var old_heading := heading
	var facing := desired_heading
	if (_aiming or shot_age < 0.15) and absf(distance) < 0.0001:
		facing = aim_heading if is_finite(aim_heading) else _aim_heading
	heading = rotate_toward(heading, facing, delta * 6.8)
	var yaw := angle_difference(old_heading, heading)
	var turn_distance := absf(yaw) * 0.21
	var travel := absf(distance) + turn_distance
	if travel > 0.00001:
		_phase = next_walk_phase(_phase, travel, delta)
		if absf(distance) > 0.00001:
			_direction = signf(distance)
	_turn = move_toward(_turn, signf(yaw) * turn_distance / maxf(travel, 0.00001), delta * 9.0)
	_movement = move_toward(_movement, 1.0 if travel > 0.00001 else 0.0, delta * 8.0)
	if shot_age >= 0.15:
		_aim_heading = rotate_toward(_aim_heading, aim_heading if is_finite(aim_heading) else heading, delta * 8.0)
	aim_weight = move_toward(aim_weight, float(_aiming), delta / (AIM_RAISE_TIME if _aiming else 0.26))
	shot_age += delta
	_time = fmod(_time + delta, 120.0)
	_pose()

# Movement uses map units and can cover several figure widths per second.
# Use distance for a slow step, and limit cadence to what the figure can perform.
static func next_walk_phase(phase: float, travel: float, delta: float) -> float:
	return fposmod(phase + minf(travel / WALK_CYCLE, delta * MAX_WALK_RATE), 1.0)

func travel_phase() -> float:
	return _phase

func muzzle_position() -> Vector3:
	return _joint.Muzzle.global_position

# The atlas and fixed art previews sample exactly the same joint and material poses.
func set_sprite_pose(facing: float, gait_phase: float, moving: bool, aiming: float = 0.0,
		recoil_age: float = INF, cloak: float = 0.0) -> void:
	heading = facing
	_aim_heading = facing
	_phase = fposmod(gait_phase, 1.0)
	_time = _phase
	_turn = 0.0
	_direction = 1.0
	_movement = float(moving)
	aim_weight = clampf(aiming, 0.0, 1.0)
	_aiming = aim_weight > 0.0
	shot_age = maxf(0.0, recoil_age)
	set_cloak_amount(cloak)
	_pose()

func _pose() -> void:
	_facing.rotation.y = -heading
	var sight := smoothstep(0.0, 1.0, aim_weight)
	var ready := maxf(sight, 1.0 - smoothstep(0.14, FIRE_DURATION, shot_age))
	var kick := smoothstep(0.0, 0.043, shot_age) * (1.0 - smoothstep(0.043, 0.145, shot_age))
	var step_wave := sin(_phase * TAU) * _movement
	var breath := sin(_time * 2.4) * (1.0 - _movement) * (1.0 - sight)
	var walk := _movement * (1.0 - sight)
	var left := _foot_pose("L", walk, sight)
	var right := _foot_pose("R", walk, sight)
	var pelvis_offset := Vector3(0.018 * sight, -0.045 - 0.187 * sight, -0.018 * step_wave * (1.0 - sight)) * _height
	if walk > 0.0:
		# Rise over the supporting foot; descend as the feet separate at contact.
		# Both leg lengths matter because this scan has an asymmetric bind pose.
		var lift := minf(_hip_lift("L", left, pelvis_offset), _hip_lift("R", right, pelvis_offset))
		pelvis_offset.y = lerpf(pelvis_offset.y, lift, walk)
	_joint.Pelvis.position = _rest.Pelvis.origin + pelvis_offset
	_leg("L", pelvis_offset, left)
	_leg("R", pelvis_offset, right)
	var yaw := -clampf(angle_difference(heading, _aim_heading), -0.75, 0.75) * ready
	_joint.Chest.basis = Basis(Vector3.UP, yaw + (1.0-ready)*0.11*step_wave) * Basis(Vector3.BACK,
			-0.095 + 0.073 * walk - 0.165 * sight + 0.12 * kick + 0.014 * breath)
	_joint.Head.position = _rest.Head.origin + Vector3(0.051 * sight, -0.037 * sight, 0.035 * sight) * _height
	_joint.Head.basis = Basis(Vector3.UP, -0.05 * step_wave * (1.0-ready)) * Basis(Vector3.RIGHT,
			-0.17 * sight) * Basis(Vector3.BACK, 0.09 + 0.02 * sight - 0.085 * kick)
	var carry := 1.0 - ready
	var gun_yaw := carry * (0.54 + 0.08 * step_wave)
	# The rifle's bind pose is shouldered. Counter the chest lean to keep
	# the barrel level on release, and let the stock compress into the coat.
	# At rest the Ghost carries the long rifle high. On the march it
	# comes down across the torso, away from the forward swing of the legs.
	var carry_pitch := lerpf(0.86, -0.49, _movement)
	var pitch := carry_pitch * carry + 0.095 + 0.165 * sight + 0.07 * kick + 0.032 * step_wave * carry
	_joint.Rifle.basis = Basis(Vector3.UP, gun_yaw) * Basis(Vector3.BACK, pitch)
	_joint.Rifle.position = _rest.Rifle.origin + Vector3(-0.066*kick-0.015*carry,
			-0.081*carry + 0.012*breath - 0.01*kick, -0.028*carry) * _height
	for i in 2:
		var side := "L" if i == 0 else "R"
		var handle: Node3D = _joint.ForeGrip if i == 0 else _joint.Grip
		var target: Vector3 = _joint.Rifle.transform * (handle.position + _grip_offsets[i])
		var upper: Node3D = _joint["Shoulder"+side]
		var elbow: Node3D = _joint["Elbow"+side]
		var hand: Node3D = _joint["Wrist"+side]
		_reach(upper, elbow, hand, target - upper.position, elbow.position, _joint.Rifle.basis)

func _foot_pose(side: String, walk: float, sight: float) -> Transform3D:
	var right := side == "R"
	var t := fposmod(_phase + (0.5 if right else 0.0), 1.0)
	var swing := clampf((t - STANCE) / (1.0 - STANCE), 0.0, 1.0)
	var travel := WALK_CYCLE * (0.5 * STANCE - t + smoothstep(0.0, 1.0, swing))
	var drive := lerpf(_direction, _turn * (-1.0 if right else 1.0), absf(_turn))
	var ankle_rest: Vector3 = _joint["Knee" + side].position + _joint["Ankle" + side].position
	# Draw the feet in under their hips as the wide combat stance opens into a walk.
	var lane := 0.033 if right else -0.033
	var shift := (Vector3(travel * drive, 0.0, lane) * _footprint - Vector3(ankle_rest.x, 0.0, ankle_rest.z)) * walk
	# Roll from the heel to the toe during support and clear the ground on the return.
	var roll := 0.16 * (1.0 - smoothstep(0.0, 0.13, t)) - 0.28 * smoothstep(0.35, STANCE, t)
	roll += 0.44 * smoothstep(0.09, 0.92, swing)
	var tip := roll * drive * walk
	shift.y = (0.064 * sin(PI * swing) * walk + 0.09 * absf(sin(tip))) * _footprint
	# The aimed stance still uses its own stagger and raised back heel.
	var plant := smoothstep(0.14, 0.96, sight) if right else smoothstep(0.0, 0.74, sight)
	shift.x += (-0.152 if right else 0.091) * plant * _height
	shift.y += (0.026 * sin(plant * PI) + (0.024 * plant if right else 0.0)) * _height
	tip -= 0.36 * plant if right else 0.0
	return Transform3D(Basis(Vector3.BACK, tip), shift)

func _hip_lift(side: String, step: Transform3D, pelvis_offset: Vector3) -> float:
	var thigh: Vector3 = _joint["Knee" + side].position
	var shin: Vector3 = _joint["Ankle" + side].position
	var sole: Vector3 = _joint["Sole" + side].position
	var ankle := thigh + shin + step.origin + sole - step.basis * sole
	var horizontal := Vector2(ankle.x - pelvis_offset.x, ankle.z - pelvis_offset.z)
	# Leave a little spring in the knee even at the top of single support.
	var reach := (thigh.length() + shin.length()) * 0.987
	return ankle.y + sqrt(maxf(0.0, reach * reach - horizontal.length_squared()))

func _leg(side: String, pelvis_offset: Vector3, step: Transform3D) -> void:
	var hip: Node3D = _joint["Hip"+side]
	var knee: Node3D = _joint["Knee"+side]
	var foot: Node3D = _joint["Ankle"+side]
	var sole: Node3D = _joint["Sole"+side]
	var goal: Vector3 = knee.position + foot.position + step.origin - pelvis_offset + sole.position - step.basis * sole.position
	_reach(hip, knee, foot, goal, Vector3.RIGHT, step.basis)

# Solve both rigid segments in their parent's frame. Keeping the end basis
# independent leaves a planted sole level and a glove on the rolling handle.
func _reach(upper: Node3D, lower: Node3D, end: Node3D, goal: Vector3, pole: Vector3, end_basis: Basis) -> void:
	var a := lower.position.length()
	var b := end.position.length()
	var axis := goal.normalized()
	var distance := clampf(goal.length(), absf(a-b)+0.0001, a+b-0.0001)
	var along := (distance*distance + a*a - b*b)/(2.0*distance)
	var bend := pole - axis*axis.dot(pole)
	if bend.length_squared() < 0.00001:
		bend = axis.cross(Vector3.BACK)
	var elbow := axis*along + bend.normalized()*sqrt(maxf(0.0, a*a-along*along))
	var first := Basis(Quaternion(lower.position.normalized(), elbow.normalized()))
	var second := Basis(Quaternion(end.position.normalized(), (axis*distance-elbow).normalized()))
	upper.basis = first
	lower.basis = first.inverse() * second
	end.basis = second.inverse() * end_basis

func set_cloak_amount(phase: float) -> void:
	var next := clampf(phase, 0.0, 1.0)
	if is_equal_approx(cloak_amount, next):
		if next > 0.0:
			_cloak_params()
		return
	var toggle := (cloak_amount == 0.0) != (next == 0.0)
	cloak_amount = next
	if toggle:
		if _cloak_material == null and not _surfaces.is_empty():
			var original := _surfaces[0].get_active_material(0) as BaseMaterial3D
			if original != null:
				_cloak_material = ShaderMaterial.new()
				_cloak_material.shader = Cloak
				_cloak_material.set_shader_parameter("paint", original.albedo_texture)
				_cloak_material.set_shader_parameter("glow", original.emission_texture)
				var finish := original.get_texture(BaseMaterial3D.TEXTURE_ORM)
				if finish == null:
					finish = original.metallic_texture
				_cloak_material.set_shader_parameter("finish", finish)
		for piece in _surfaces:
			piece.material_override = _cloak_material if cloak_amount > 0.0 else null
	if cloak_amount > 0.0:
		_cloak_params()

func _cloak_params() -> void:
	if _cloak_material == null:
		return
	var floor_y := model_root.to_global(Vector3(0, _floor, 0)).y
	var height := model_root.to_global(Vector3(0, _floor + _height, 0)).y - floor_y
	var field := Vector3(floor_y, height, cloak_amount)
	if _last_field == field:
		return
	_last_field = field
	_cloak_material.set_shader_parameter("floor_y", floor_y)
	_cloak_material.set_shader_parameter("body_height", maxf(height, 0.001))
	_cloak_material.set_shader_parameter("phase", cloak_amount)
