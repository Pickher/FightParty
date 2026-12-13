extends MeshInstance3D
## The shaft and the curved blade define a full wrist frame, including roll.
## The trail is sampled analytically so pauses, seeks and the atlas all agree.
enum Cut { SWEEP, RISE, DROP }
const LUNGE := Vector3(0.36, -0.085, -0.073)
const LEAN := -0.24
const SAMPLES := 12
const ARC_SECONDS := 0.116
# The scan is turned in guard. Aim the wrists in its squared shoulder frame.
const SHOULDER_FRAME := Basis(Vector3.UP, -0.397)
const LEFT_SOCKET := Vector3(0.226, -0.117, 0.157) # In Scythe space.
const GRASP := Vector3(0.110, 0, 0) # In the closed glove's palm.

var style: int = Cut.SWEEP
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

# The hips and shoulders start the turn ahead of the weapon. The grip
# follows through to the far side before the elbow draws it back underneath.
static func drive(t: float) -> float:
	return smoothstep(0.0, 0.168, t) * (1.0 - smoothstep(0.266, 0.562, t))

# A low draw opens upward, while the overhead pose folds into the landing.
# Sample these curves again for the light trails so the edges stay attached.
func lunge(t: float) -> Vector3:
	match style:
		Cut.RISE:
			return Vector3(0.31, 0.084, -0.055) * drive(t) + Vector3(0.012, -0.122, 0.025)
		Cut.DROP:
			return Vector3(0.31, -0.145, -0.02) * drive(t) + Vector3(0.034, 0, 0)
	return LUNGE * drive(t)

func lean(t: float) -> float:
	match style:
		Cut.RISE: return -0.23 + 0.37 * drive(t)
		Cut.DROP: return 0.18 - 0.66 * drive(t)
	return LEAN * drive(t)

func hip_turn(t: float) -> float:
	match style:
		Cut.RISE: return -0.16 + 0.68 * drive(t)
		Cut.DROP: return 0.12 + 0.44 * drive(t)
	return 0.77 * drive(t) - 0.11

func twist(t: float) -> float:
	match style:
		Cut.RISE: return -0.36 + 1.57 * drive(t)
		Cut.DROP: return 0.13 + 0.99 * drive(t)
	return -1.09 + 3.23 * smoothstep(0.0, 0.211, t) * (1.0 - smoothstep(0.325, 0.578, t))

static func _align(v: Vector3, goal: Vector3) -> Basis:
	return Basis(Quaternion(v.normalized(), goal.normalized()))

# Drive one rigid handle, then solve both arms against the same pose.
# A zero weight only samples the blade for the trail, without changing the rig.
func _paired(t: float, chest: Basis, weight: float) -> Transform3D:
	var turn := smoothstep(0.015, 0.252, t) * (1.0 - smoothstep(0.315, 0.592, t))
	var extension := sin(PI * turn)
	var recovery := sin(PI * smoothstep(0.265, 0.60, t))
	var yaw: float
	var pitch: float
	var roll: float
	var reach: Vector3
	if style == Cut.SWEEP:
		yaw = 0.90 + 0.27 * turn
		pitch = 0.23 - 0.42 * turn
		roll = 1.00 - 0.21 * turn
		reach = Vector3(0.275 + 0.017 * extension, -0.10 - 0.052 * turn - 0.018 * recovery, -0.080 - 0.024 * turn)
	else:
		yaw = 0.96 + 0.07 * turn
		pitch = -0.57 + 1.45 * turn
		roll = 0.9 + 0.28 * turn
		reach = Vector3(0.283 + 0.034 * extension, -0.138 + 0.220 * turn - 0.022 * recovery, -0.059 - 0.036 * recovery)
	var shaft := SHOULDER_FRAME * Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, pitch) * Basis(Vector3.RIGHT, roll)
	var blade := shaft * _grip_rest
	var wrist_r := SHOULDER_FRAME * reach.limit_length(0.324)
	var weapon := Transform3D(blade, _joint.ShoulderR.position + wrist_r + blade * _joint.Scythe.position)
	if weight > 0.0:
		_solve("R", wrist_r, blade, SHOULDER_FRAME * Vector3(-0.3, -1.0, 0.82), weight)
		var contact := weapon * LEFT_SOCKET
		var line: Vector3 = contact - _joint.ShoulderL.position
		# The glove curls around local Z. Roll its knuckles with the forearm.
		var across := -shaft.x
		var forward := (line + Vector3.UP * 0.15).slide(across).normalized()
		var glove := Basis(forward, across.cross(forward), across)
		var wrist_l := line - glove * GRASP
		_solve("L", wrist_l, glove, SHOULDER_FRAME * Vector3(0.90, -0.10, -1.2), weight)
	return Transform3D(chest, _joint.Chest.position) * weapon

# Two-bone IK. The pole indicates which way each elbow bends.
func _solve(side: String, reach: Vector3, palm: Basis, pole: Vector3, weight: float) -> void:
	var shoulder: Node3D = _joint["Shoulder" + side]
	var elbow: Node3D = _joint["Elbow" + side]
	var hand: Node3D = _joint["Wrist" + side]
	var a := elbow.position.length()
	var b := hand.position.length()
	var axis := reach.normalized()
	var d := clampf(reach.length(), absf(a-b) + 0.00001, a+b - 0.00001)
	var along := (a*a + d*d - b*b) / (2.0 * d)
	var joint := along * axis + pole.slide(axis).normalized() * sqrt(maxf(0.0, a*a - along*along))
	var upper := _align(elbow.position, joint)
	var lower := _align(hand.position, reach - joint)
	var rest := shoulder.basis * elbow.basis * hand.basis
	shoulder.basis = shoulder.basis.slerp(upper, weight)
	elbow.basis = elbow.basis.slerp(upper.inverse() * lower, weight)
	var grip := rest.slerp(palm, weight)
	if side == "R":
		# Clear the hood with the rear crescent on the way in and out.
		var lift := weight * (1.0 - weight)
		shoulder.basis = Basis(Vector3.UP, -1.4 * lift) * shoulder.basis
		grip = Basis(Vector3.UP, 1.60 * lift) * grip
	hand.basis = (shoulder.basis * elbow.basis).inverse() * grip

func _arm(t: float, aim: float, chest: Basis, weight: float) -> Transform3D:
	if style != Cut.DROP:
		return _paired(t, chest, weight)
	var swing := smoothstep(0.015, 0.237, t) * (1.0 - smoothstep(0.303, 0.583, t))
	var spin := smoothstep(0.022, 0.252, t) * (1.0 - smoothstep(0.324, 0.599, t))
	var rotation := Basis(Vector3.UP, aim)
	var settle := smoothstep(0.27, 0.57, t)
	# Finish low and retract at hip height, so recovery never repeats the overhead windup.
	var upper := Vector3(-0.13 + 1.19 * swing, 0.86 - 1.27 * swing, 1.09 - 0.38 * swing).lerp(Vector3(-0.73, -0.4, 1.0), settle)
	var lower := Vector3(0.29 + 0.71 * swing, 0.79 - 1.12 * swing, 1.13 - 0.42 * swing).lerp(Vector3(0.1, -0.26, 0.89), settle)
	var arc := (Basis(Vector3.UP, lerpf(0.16 + 0.67 * spin, 0.0, settle))
		* Basis(Vector3.RIGHT, -0.36 + 0.19 * spin)
		* Basis(Vector3.BACK, lerpf(2.33 - 3.02 * spin, -0.52, settle)))
	upper = rotation * upper.normalized()
	lower = rotation * lower.normalized()
	var palm := rotation * arc * _grip_frame(Vector3.RIGHT, Vector3.DOWN) * _grip_rest
	var elbow: Vector3 = _joint.ElbowR.position
	var wrist: Vector3 = _joint.WristR.position
	if weight > 0.0:
		var original: Basis = chest * _joint.ShoulderR.basis * _joint.ElbowR.basis * _joint.WristR.basis
		var shoulder_basis := _align(elbow, chest.inverse() * upper)
		var forearm_basis := _align(wrist, chest.inverse() * lower)
		_joint.ShoulderR.basis = _joint.ShoulderR.basis.slerp(shoulder_basis, weight)
		_joint.ElbowR.basis = _joint.ElbowR.basis.slerp(shoulder_basis.inverse() * forearm_basis, weight)
		var parent_frame: Basis = chest * _joint.ShoulderR.basis * _joint.ElbowR.basis
		var grip: Basis
		if weight < 1.0 and t < 0.27:
			# The intermediate grip keeps the rear blade clear of the hood.
			var carry := rotation * _grip_frame(Vector3.RIGHT, Vector3.DOWN) * _grip_rest
			grip = original.slerp(carry, weight).slerp(carry.slerp(palm, weight), weight)
		else:
			grip = original.slerp(palm, weight)
		_joint.WristR.basis = parent_frame.inverse() * grip
	var pivot: Vector3 = _joint.Chest.position + chest * _joint.ShoulderR.position
	return Transform3D(palm, pivot + upper * elbow.length() + lower * wrist.length() + palm * _joint.Scythe.position)

# The empty arm is extended in the scan, and the grip rests behind the hip.
# Swing around a relaxed carry so the hand opposite the lead foot moves first.
func _carry(chest: Basis, travel: float, lead: float) -> void:
	var upper := Vector3(-0.21 + 0.69 * lead, -0.65, 0.77)
	var lower := Vector3(0.34 + 0.79 * lead, -0.40 + 0.21 * lead, 0.58)
	var inverse := chest.inverse()
	var shoulder := _align(_joint.ElbowR.position, inverse * upper)
	var forearm := _align(_joint.WristR.position, inverse * lower)
	_joint.ShoulderR.basis = Basis.IDENTITY.slerp(shoulder, travel)
	_joint.ElbowR.basis = Basis.IDENTITY.slerp(shoulder.inverse() * forearm, travel)
	var shaft := Vector3(1.0, -0.31 + 0.10 * lead, -0.095 * lead).normalized()
	var palm := _grip_frame(shaft, Vector3(-0.5, -1.0, 0.13)) * _grip_rest
	var frame: Basis = chest * _joint.ShoulderR.basis * _joint.ElbowR.basis
	_joint.WristR.basis = frame.inverse() * chest.slerp(palm, travel)
	var swing := Basis(Vector3.RIGHT, 0.68 - 0.24 * lead * lead) * Basis(Vector3.BACK, -0.997 - 0.61 * lead)
	_joint.ShoulderL.basis = Basis.IDENTITY.slerp(inverse * swing, travel)
	_joint.ElbowL.basis = Basis(Vector3.BACK, (0.29 - 0.25 * lead) * travel)
	_joint.WristL.basis = Basis(Vector3.RIGHT, -0.58 * travel)

func set_gripping(gripping: bool) -> void:
	_joint.GripL.visible = gripping
	_joint.WristLShell.visible = not gripping

func pose(travel: float, lead: float, t: float, weight: float, aim: float) -> void:
	var chest: Basis = _joint.Chest.basis
	# Roll both shoulders forward from the fixed armour sockets. Close the
	# hand only when it reaches the shaft, before the torso finishes winding up.
	var close := smoothstep(0.0, 0.84, weight) if style != Cut.DROP else 0.0
	_joint.ShoulderR.position = _joint.GuardR.position + SHOULDER_FRAME * Vector3(0.174, 0.0, -0.022) * close
	_joint.ShoulderL.position = _joint.GuardL.position + SHOULDER_FRAME * Vector3(0.14, 0.0, -0.008) * close
	_carry(chest, travel, lead)
	set_gripping(close == 1.0)
	if weight > 0.0:
		_arm(t, aim, chest, weight if style == Cut.DROP else close)
	if style == Cut.DROP and weight > 0.0:
		# Pull the empty hand out of the path and counterbalance the follow-through.
		var retract := drive(t)
		var counter := -0.25 + 0.46 * retract
		_joint.ShoulderL.basis = _joint.ShoulderL.basis.slerp(Basis(Vector3.UP, 0.19 + 0.39 * retract)
			* Basis(Vector3.BACK, 0.13 - 0.55 * retract + counter), weight)
		_joint.ElbowL.basis = _joint.ElbowL.basis.slerp(Basis(Vector3.BACK, 0.31 + 0.33 * retract), weight)
		_joint.WristL.basis = _joint.WristL.basis.slerp(Basis(Vector3.RIGHT, -0.55), weight)
	# Pass around the thigh during the transition from guard to full stride.
	_joint.ShoulderL.basis = Basis(Vector3.RIGHT, 1.6 * travel * (1.0 - travel) * (1.0 - close)) * _joint.ShoulderL.basis
	if travel > 0.0 and close > 0.0 and close < 1.0:
		var passing := 4.0 * close * (1.0 - close) * smoothstep(0.0, 0.38, travel)
		_joint.ShoulderL.basis = Basis(SHOULDER_FRAME * Vector3(0.8, 0.0, 0.6), 0.81 * passing) * _joint.ShoulderL.basis
		_joint.ShoulderR.basis = Basis(SHOULDER_FRAME.z, 0.27 * passing) * _joint.ShoulderR.basis
	for side in ["R", "L"]:
		_joint["Guard"+side].basis = Basis.IDENTITY.slerp(_joint["Shoulder"+side].basis, 0.24)
	if style == Cut.DROP:
		_joint.GuardR.basis = Basis(Vector3.UP, 0.98 * (1.0 - drive(t)) * weight) * _joint.GuardR.basis
	if t > 0.024 and t < 0.322:
		_trails(t, aim)
	else:
		end_cut()

func end_cut() -> void:
	if visible:
		_ribbon.clear_surfaces()
		hide()

func _trails(t: float, aim: float) -> void:
	var now: Vector3 = _joint.Pelvis.position
	var fade := smoothstep(0.024, 0.075, t) * (1.0 - smoothstep(0.231, 0.322, t))
	_ribbon.clear_surfaces()
	show()
	var samples: Array[Transform3D] = []
	for i in SAMPLES + 1:
		var age := maxf(0.0, t - ARC_SECONDS * i / SAMPLES)
		var delta := lunge(age) - lunge(t)
		var chest := Basis(Vector3.UP, twist(age) + aim) * Basis(Vector3.BACK, lean(age))
		var grip := _arm(age, aim, chest, 0.0)
		grip.origin += now + delta
		samples.append(grip)
	for side in ["A", "B"]:
		var mid: Vector3 = _joint["BladeMid" + side].position
		var tip: Vector3 = _joint["BladeTip" + side].position
		var base: Vector3 = _joint["BladeBase" + side].position
		var outer := mid.lerp(tip, 0.18)
		var inner := base.lerp(mid, 0.23) if style == Cut.SWEEP else outer * 0.75
		_ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _light)
		for i in SAMPLES + 1:
			var life := 1.0 - float(i) / SAMPLES
			_ribbon.surface_set_color(Color(0.06, 0.91, 0.64, fade * life * 0.12))
			_ribbon.surface_add_vertex(samples[i] * outer.lerp(inner, sqrt(life)))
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
