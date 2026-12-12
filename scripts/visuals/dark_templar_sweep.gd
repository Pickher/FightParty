extends MeshInstance3D
## The shaft and the curved blade define a full wrist frame, including roll.
## The trail is sampled analytically so pauses, seeks and the atlas all agree.
const SAMPLES := 8
const ARC_SECONDS := 0.085
var _joint: Dictionary
var _grip_rest: Basis
var _ribbon := ImmediateMesh.new()
static var _light: StandardMaterial3D

func setup(joints: Dictionary) -> void:
	_joint = joints
	name = "TwinCrescents"
	mesh = _ribbon
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shaft: Vector3 = _joint.BladeBaseA.position - _joint.BladeBaseB.position
	_grip_rest = _grip_frame(shaft.normalized(), _joint.BladeMidA.position).inverse()
	if not _light:
		_light = StandardMaterial3D.new()
		_light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_light.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_light.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		_light.cull_mode = BaseMaterial3D.CULL_DISABLED
		_light.vertex_color_use_as_albedo = true
		_light.render_priority = 2
	hide()

static func _grip_frame(axis: Vector3, edge: Vector3) -> Basis:
	var normal := edge.cross(axis).normalized()
	return Basis(axis, normal, axis.cross(normal))

# Let the weight settle after the cut, then retract along the outside of
# the shoulder. A direct bind-pose blend would pass through the forward leg.
static func reach_time(age: float) -> float:
	if age < 0.205:
		return age
	return 0.205 - 0.196 * smoothstep(0.233, 0.44, age)

static func drive(t: float) -> float:
	return smoothstep(0.005, 0.147, t)

static func twist(t: float) -> float:
	return -0.40 + 1.89 * smoothstep(0.0, 0.178, t)

static func _align(v: Vector3, goal: Vector3) -> Basis:
	return Basis(Quaternion(v.normalized(), goal.normalized()))

# Absolute arm directions in the attack plane. The shoulder leads, then the
# elbow straightens, then the outside blade overtakes the fist.
func _arm(t: float, aim: float, chest: Basis, weight: float, recovery: float = 0.0) -> Transform3D:
	var swing := smoothstep(0.014, 0.201, t)
	var azimuth := 0.48 - 2.41 * smoothstep(0.009, 0.201, t)
	var slope := 0.08 - 0.36 * smoothstep(0.023, 0.138, t)
	var shaft := Vector3(cos(azimuth), slope, sin(azimuth)).normalized()
	var blade := Basis(shaft, 1.13 - 0.08 * swing - 0.33 * smoothstep(0.131, 0.217, t)) * Vector3(-sin(azimuth), 0, cos(azimuth))
	var rotation := Basis(Vector3.UP, aim)
	var upper := rotation * Vector3(cos(2.35 - 3.27 * swing), -0.31 - 0.28 * swing - 0.22 * recovery, sin(2.35 - 3.27 * swing)).normalized()
	var lower := rotation * Vector3(cos(1.19 - 2.42 * swing), 0.42 - 0.79 * swing - 0.19 * recovery, sin(1.19 - 2.42 * swing)).normalized()
	var palm := rotation * _grip_frame(shaft, blade) * _grip_rest
	var elbow: Vector3 = _joint.ElbowR.position
	var wrist: Vector3 = _joint.WristR.position
	if weight > 0.0:
		var shoulder_basis := _align(elbow, chest.inverse() * upper)
		var forearm_basis := _align(wrist, chest.inverse() * lower)
		_joint.ShoulderR.basis = _joint.ShoulderR.basis.slerp(shoulder_basis, weight)
		_joint.ElbowR.basis = _joint.ElbowR.basis.slerp(shoulder_basis.inverse() * forearm_basis, weight)
		var parent_frame: Basis = chest * _joint.ShoulderR.basis * _joint.ElbowR.basis
		_joint.WristR.basis = parent_frame.inverse() * (parent_frame * _joint.WristR.basis).slerp(palm, weight)
	var pivot: Vector3 = _joint.Chest.position + chest * _joint.ShoulderR.position
	return Transform3D(palm, pivot + upper * elbow.length() + lower * wrist.length() + palm * _joint.Scythe.position)

func pose(wave: float, t: float, weight: float, aim: float, age: float) -> void:
	var chest: Basis = _joint.Chest.basis
	_joint.ShoulderR.basis = Basis(Vector3.BACK, 0.24 * wave)
	_joint.ElbowR.basis = Basis(Vector3.RIGHT, -0.11 * wave)
	_joint.WristR.basis = Basis(Vector3.UP, 0.15 * maxf(0, wave)) * Basis(Vector3.BACK, -0.17 * wave)
	_joint.ShoulderL.basis = Basis(Vector3.BACK, -0.27 * wave)
	_joint.ElbowL.basis = Basis(Vector3.BACK, -0.14 * wave)
	_joint.WristL.basis = Basis.IDENTITY
	if weight > 0.0:
		_arm(t, aim, chest, weight, sin(PI * smoothstep(0.213, 0.46, age)))
		# Pull the empty hand out of the path and counterbalance the follow-through.
		var retract := smoothstep(0.0, 0.14, t)
		_joint.ShoulderL.basis = _joint.ShoulderL.basis.slerp(Basis(Vector3.UP, 0.19 + 0.39 * retract)
			* Basis(Vector3.BACK, 0.13 - 0.55 * retract), weight)
		_joint.ElbowL.basis = _joint.ElbowL.basis.slerp(Basis(Vector3.BACK, 0.31 + 0.33 * retract), weight)
		_joint.WristL.basis = Basis(Vector3.RIGHT, -0.55 * weight)
	for side in ["R", "L"]:
		_joint["Guard"+side].basis = Basis.IDENTITY.slerp(_joint["Shoulder"+side].basis, 0.24)
	if age > 0.024 and age < 0.24:
		_trails(t, aim, age)
	else:
		end_cut()

func end_cut() -> void:
	if visible:
		_ribbon.clear_surfaces()
		hide()

func _trails(t: float, aim: float, elapsed: float) -> void:
	var now: Vector3 = _joint.Pelvis.position
	var fade := smoothstep(0.024, 0.075, t) * (1.0 - smoothstep(0.155, 0.24, elapsed))
	_ribbon.clear_surfaces()
	show()
	var samples: Array[Transform3D] = []
	for i in SAMPLES + 1:
		var age := maxf(0.0, t - ARC_SECONDS * i / SAMPLES)
		var delta := drive(age) - drive(t)
		var chest := Basis(Vector3.UP, twist(age) + aim) * Basis(Vector3.BACK, -0.15 * drive(age))
		var grip := _arm(age, aim, chest, 0.0)
		grip.origin += now + Vector3(0.19, -0.046, -0.038) * delta
		samples.append(grip)
	for side in ["A", "B"]:
		var mid: Vector3 = _joint["BladeMid" + side].position
		var tip: Vector3 = _joint["BladeTip" + side].position
		var base: Vector3 = _joint["BladeBase" + side].position
		var outer := mid.lerp(tip, 0.18)
		var inner := base.lerp(mid, 0.46)
		_ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _light)
		for i in SAMPLES + 1:
			var life := 1.0 - float(i) / SAMPLES
			_ribbon.surface_set_color(Color(0.06, 0.91, 0.64, fade * life * 0.12))
			_ribbon.surface_add_vertex(samples[i] * outer.lerp(inner, life))
			_ribbon.surface_set_color(Color(0.15, 1.0, 0.63, fade * life * 0.78))
			_ribbon.surface_add_vertex(samples[i] * outer)
		_ribbon.surface_end()
		_ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _light)
		for i in SAMPLES + 1:
			var life := 1.0 - float(i) / SAMPLES
			_ribbon.surface_set_color(Color(0.58, 1.0, 0.87, fade * sqrt(life)))
			_ribbon.surface_add_vertex(samples[i] * outer.lerp(inner, -0.084 * life))
			_ribbon.surface_add_vertex(samples[i] * outer)
		_ribbon.surface_end()
