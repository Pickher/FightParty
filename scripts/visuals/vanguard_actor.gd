extends Node3D
## Articulated zealot. Distances are signed unit footprints and angles are map headings.
const RIG_PATH := "res://assets/models/vanguard/vanguard_rig.glb"
const Stride = preload("res://scripts/visuals/viking_stride.gd")
const Dissolve = preload("res://scripts/visuals/vanguard_phase.gdshader")
const STRIDE := 0.88
const CHARGE_STRIDE := 1.10
const PREP_DURATION := 0.24
const SLASH_DURATION := 0.38
const WRECK_DURATION := 0.95

# Paired forearm cuts. Forward is +X, the right shoulder is +Z. Each row
# has the body's turn / forward weight / sideways weight, then shoulder-to-
# elbow, elbow-to-wrist and edge directions in chest space for both arms.
const CUT_TIMES := [0.00, 0.06, 0.105, 0.16, 0.25, 0.32, 0.39, 0.45, 0.51, 0.60, 0.70, 0.86]
const CUT_POSES := [
	[Vector3(-0.24, 0.00, 0.00), Vector3(-0.36,-0.84,0.40), Vector3(0.52,-0.48,0.68), Vector3(0.69,-0.42,0.54),
		Vector3(0.06,-0.88,-0.48), Vector3(0.91,-0.38,-0.17), Vector3(0.94,-0.32,-0.12)],
	[Vector3(-0.62,-0.055,0.018), Vector3(-0.77,-0.40,0.49), Vector3(0.42,-0.10,0.90), Vector3(0.49,-0.15,0.86),
		Vector3(-0.14,-0.83,-0.54), Vector3(0.90,-0.26,-0.36), Vector3(0.96,-0.27,-0.10)],
	[Vector3(-0.28,-0.034,0.012), Vector3(-0.33,-0.66,0.68), Vector3(0.83,0.00,0.56), Vector3(0.93,-0.03,0.36),
		Vector3(-0.38,-0.75,-0.54), Vector3(0.78,-0.44,-0.45), Vector3(0.88,-0.44,-0.18)],
	[Vector3(0.36,0.085,-0.014), Vector3(0.56,-0.59,0.58), Vector3(0.98,-0.04,-0.19), Vector3(0.93,-0.15,-0.34),
		Vector3(-0.63,-0.50,-0.60), Vector3(0.58,-0.43,-0.69), Vector3(0.68,-0.50,-0.52)],
	[Vector3(0.72,0.139,-0.025), Vector3(0.73,-0.54,0.40), Vector3(0.94,-0.13,-0.32), Vector3(0.80,-0.14,-0.58),
		Vector3(-0.79,-0.30,-0.53), Vector3(0.22,0.11,-0.97), Vector3(0.32,-0.05,-0.95)],
	[Vector3(0.71,0.142,-0.020), Vector3(0.57,-0.74,0.35), Vector3(0.93,-0.07,-0.37), Vector3(0.82,-0.04,-0.57),
		Vector3(-0.78,-0.33,-0.53), Vector3(0.25,0.47,-0.85), Vector3(0.38,0.41,-0.83)],
	[Vector3(0.42,0.144,-0.012), Vector3(0.21,-0.93,0.29), Vector3(0.99,0.00,-0.15), Vector3(0.94,0.04,-0.34),
		Vector3(-0.50,-0.48,-0.72), Vector3(0.67,0.40,-0.62), Vector3(0.73,0.28,-0.63)],
	[Vector3(-0.18,0.145,0.000), Vector3(-0.11,-0.91,0.39), Vector3(0.92,-0.10,0.38), Vector3(0.98,-0.06,0.19),
		Vector3(0.20,-0.47,-0.86), Vector3(0.94,0.03,-0.33), Vector3(0.98,-0.06,-0.20)],
	[Vector3(-0.61,0.145,0.016), Vector3(-0.29,-0.85,0.44), Vector3(0.88,-0.16,0.46), Vector3(0.95,-0.14,0.29),
		Vector3(0.66,-0.49,-0.57), Vector3(0.97,-0.23,0.10), Vector3(0.93,-0.29,0.24)],
	[Vector3(-0.73,0.139,0.024), Vector3(-0.48,-0.76,0.43), Vector3(0.74,-0.23,0.64), Vector3(0.82,-0.27,0.51),
		Vector3(0.75,-0.56,-0.33), Vector3(0.90,-0.22,0.39), Vector3(0.78,-0.27,0.57)],
	[Vector3(-0.64,0.094,0.019), Vector3(-0.49,-0.77,0.40), Vector3(0.69,-0.33,0.64), Vector3(0.82,-0.37,0.43),
		Vector3(0.66,-0.66,-0.36), Vector3(0.93,-0.19,0.32), Vector3(0.82,-0.22,0.53)],
	[Vector3(-0.39,0.010,0.006), Vector3(-0.41,-0.81,0.42), Vector3(0.63,-0.39,0.67), Vector3(0.75,-0.34,0.57),
		Vector3(0.26,-0.86,-0.44), Vector3(0.99,-0.07,0.16), Vector3(0.90,-0.13,0.41)]
]

var heading := 0.0
var death_age := -1.0
var model_root: Node3D
var _projection := Node3D.new()
var _facing := Node3D.new()
var _joints: Dictionary = {}
var _rests: Dictionary = {}
var _hips: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _feet: Array[Node3D] = []
var _guards: Array[Node3D] = []
var _stride := Stride.new()
var _diameter := 1.0
var _bounds: AABB
var _charge_target := false
var _charge := 0.0
var _clock := 0.0
var _contact_angle := 0.0
var _ages := PackedFloat32Array([1.0, 1.0])
var _preparing := -1
var _preparation_age := -PREP_DURATION
var _preparation_weight := 0.0
var _preparation_time := 0.0
var _cancel_preparation := false
var _cancel_time := 0.0
var _handoff_age := 1.0
var _handoff_duration := 0.07
var _handoff: Dictionary = {}
var _edge_samples: Array = [[], []]
var _edge_time := 0.0
var _trail := ImmediateMesh.new()
var _trail_instance := MeshInstance3D.new()
static var _light: StandardMaterial3D
var _phase_materials: Array[ShaderMaterial] = []
var _dying_pose: Dictionary = {}

func setup(model: PackedScene, bounds: AABB, initial_heading: float) -> bool:
	if model == null:
		return false
	_bounds = bounds
	_diameter = maxf(0.001, maxf(bounds.size.x, bounds.size.z))
	heading = initial_heading
	add_child(_projection)
	_projection.add_child(_facing)
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var overhead := smoothstep(0.86, 0.995, camera.global_basis.z.normalized().dot(Vector3.UP))
		_projection.basis = Basis(Vector3.RIGHT, Vector3(0,1,-0.57*overhead), Vector3.BACK)
	_facing.rotation.y = -heading
	var centered := Node3D.new()
	_facing.add_child(centered)
	centered.scale = Vector3.ONE / _diameter
	centered.position = -bounds.get_center() / _diameter
	model_root = model.instantiate() as Node3D
	centered.add_child(model_root)
	for family in ["Pelvis", "Chest", "Head", "Hip", "Knee", "Ankle", "Sole", "Shoulder", "Elbow", "Wrist", "BladeBase", "BladeTip", "BladeShell"]:
		var suffixes := [""] if family in ["Pelvis","Chest","Head"] else ["P","N"]
		for suffix in suffixes:
			var key: String = family + suffix
			var joint := model_root.find_child(key, true, false) as Node3D
			if joint == null:
				return false
			_joints[key] = joint
			_rests[key] = joint.transform
	for suffix in ["P","N"]:
		_hips.append(_joints["Hip"+suffix])
		_knees.append(_joints["Knee"+suffix])
		_feet.append(_joints["Ankle"+suffix])
		_guards.append(model_root.find_child("Guard"+suffix, true, false))
	var soles: Array[Node3D] = [_joints.SoleP, _joints.SoleN]
	_stride.setup(_knees, _feet, soles, model_root, bounds, _diameter, heading)
	_trail_instance.name = "PsiEdgeLight"
	_trail_instance.mesh = _trail
	_trail_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_trail_instance)
	_pose()
	return true

func set_charging(active: bool) -> void:
	_charge_target = active

# An approach or a queued second blade can raise a guard. Only fire_at can
# carry that blade into the target. On cancellation it relaxes from its pose.
func set_attack_preparation(strike: int, target_offset: Vector2, seconds_to_contact: float) -> void:
	if death_age >= 0.0:
		return
	if strike < 0 or strike > 1 or not is_finite(seconds_to_contact) or seconds_to_contact > PREP_DURATION:
		if not _cancel_preparation:
			_cancel_time = _edge_time
		_cancel_preparation = true
		return
	var age := -clampf(seconds_to_contact, 0.001, PREP_DURATION)
	var angle := _contact_angle if target_offset.is_zero_approx() else target_offset.angle()
	if strike == _preparing and not _cancel_preparation and is_equal_approx(age,_preparation_age) and is_equal_approx(angle,_contact_angle):
		return
	# A target can suddenly come into reach or change its closure speed.
	# Enter a late telegraph from the visible pose as well as a late hit.
	var late := strike != _preparing and seconds_to_contact < PREP_DURATION-0.05
	var expected := _preparation_age+_edge_time-_preparation_time
	var rescheduled := strike == _preparing and absf(age-expected) > 0.065
	if late or rescheduled or (_cancel_preparation and strike == _preparing and _preparation_weight < 0.75):
		_take_current_pose(clampf(seconds_to_contact,0.042,0.080))
	_preparing = strike
	_cancel_preparation = false
	_preparation_age = age
	_preparation_time = _edge_time
	_preparation_weight = 1.0
	_contact_angle = angle
	_pose()

func advance(delta: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	if delta <= 0.0:
		return
	if death_age >= 0.0:
		death_age += delta
		_death_pose()
		return
	var before := heading
	var desired := desired_heading
	if minf(_ages[0], _ages[1]) < 0.22 or (_preparing >= 0 and not _cancel_preparation):
		desired = _contact_angle
	elif is_finite(aim_heading) and absf(distance) < 0.0001:
		desired = aim_heading
	heading = rotate_toward(heading, desired, delta*8.5)
	_edge_time += delta
	_handoff_age += delta
	_clock = fmod(_clock+delta, 500.0)
	_charge = move_toward(_charge, float(_charge_target), delta*7.0)
	# During the last display frame the host may clear the plan, advance the
	# actor, then deliver a confirmed contact. Hold the drawn pose through
	# that frame; an actual cancellation can still only lower the blade.
	var awaiting_contact := _preparation_age >= -0.07 and _edge_time-_cancel_time <= 0.045
	if _cancel_preparation and _preparing >= 0 and not awaiting_contact:
		_preparation_weight = move_toward(_preparation_weight, 0.0, delta*12.0)
		if _preparation_weight == 0.0:
			_preparing = -1
	_stride.cycle_length = lerpf(STRIDE, CHARGE_STRIDE, _charge)
	_stride.advance(delta, before, heading, distance, 1.0)
	for i in 2:
		_ages[i] += delta
	_pose()

func fire_at(strike: int, target_offset: Vector2, elapsed: float = 0.0) -> void:
	if death_age >= 0.0 or strike < 0 or strike > 1 or elapsed >= SLASH_DURATION:
		return
	if not target_offset.is_zero_approx():
		_contact_angle = target_offset.angle()
	else:
		_contact_angle = heading
	# When a target is already touching there may be no advance notice. Take
	# up the cut from the pose on screen instead of teleporting the sword.
	var guard_ready := _preparing == strike and _preparation_age >= -0.075 and _preparation_weight >= 0.8
	if elapsed < 0.055 and not guard_ready:
		_take_current_pose(0.070, maxf(elapsed,0.0))
	if _preparing == strike:
		_preparing = -1
		_preparation_weight = 0.0
	_ages[strike] = maxf(0.0, elapsed)
	_pose()

func _take_current_pose(duration: float, elapsed: float = 0.0) -> void:
	_handoff_age = elapsed
	_handoff_duration = duration
	for key in ["Pelvis","Chest","Head","ShoulderP","ShoulderN","ElbowP","ElbowN","WristP","WristN"]:
		_handoff[key] = _joints[key].transform

func _pose() -> void:
	_facing.rotation.y = -heading
	_joints.Pelvis.transform = _rests.Pelvis
	for i in 2:
		_hips[i].basis = Basis.IDENTITY
		_knees[i].basis = Basis.IDENTITY
		_feet[i].basis = Basis.IDENTITY
	_stride.pose(_joints.Pelvis, _hips, _knees, _feet, 1.0)
	var gait := sin(_stride.phase*TAU)*_stride.weight
	var first_age := _preparation_age if _preparing == 0 else _ages[0]
	var second_age := _preparation_age if _preparing == 1 else _ages[1]
	var first := _cut_weight(first_age) * (_preparation_weight if _preparing == 0 else 1.0)
	var second := _cut_weight(second_age) * (_preparation_weight if _preparing == 1 else 1.0)
	var weight := first + (1.0-first)*second
	# The first cut can chamber the left arm but cannot release it. A valid
	# second preparation or an actual second hit continues that same motion.
	var time := clampf(0.156+1.15*first_age, 0.0, 0.38)
	if second > 0.0:
		var counter_time := clampf(0.478+1.15*second_age, 0.21, 0.86)
		time = lerpf(time, counter_time, second/weight)
	var frame := clampi(CUT_TIMES.bsearch(time)-1, 0, CUT_TIMES.size()-2)
	var fraction := inverse_lerp(float(CUT_TIMES[frame]),float(CUT_TIMES[frame+1]),time)
	var body := _cut_vector(frame,fraction,0)*weight
	var breath := sin(_clock*2.6)*(1.0-_stride.weight)
	var aim := -clampf(angle_difference(heading,_contact_angle),-0.75,0.75)*weight
	_joints.Chest.basis = Basis(Vector3.UP, aim+body.x-0.15*gait) * Basis(Vector3.BACK, -0.27*_charge-0.10*weight+0.018*breath)
	_joints.Head.basis = Basis(Vector3.UP,-0.61*body.x+0.09*gait) * Basis(Vector3.BACK,0.17*_charge+0.06*weight)
	for i in 2:
		_arm_pose(i, gait, frame, fraction, weight)
	var stride_origin: Vector3 = _joints.Pelvis.position
	_joints.Pelvis.position += Vector3(body.y, -0.035*weight, body.z)*_diameter
	if not _handoff.is_empty():
		if _handoff_age < _handoff_duration:
			var takeup := smoothstep(0.0,_handoff_duration,_handoff_age)
			for key in _handoff:
				_joints[key].transform = _handoff[key].interpolate_with(_joints[key].transform,takeup)
		else:
			_handoff.clear()
	if weight > 0.0:
		# Both soles brace the lunge. Carry the weight into the next blade
		# without stepping the feet forward and back on each individual hit.
		for i in 2:
			_plant_leg(i,stride_origin-_joints.Pelvis.position)
	for i in 2:
		if _guards[i] != null:
			_guards[i].basis = Basis.IDENTITY.slerp(_joints["Shoulder"+("P" if i == 0 else "N")].basis,0.25)
	_blade_light()

func _cut_weight(age: float) -> float:
	return smoothstep(-PREP_DURATION,-0.133,age)*(1.0-smoothstep(0.158,SLASH_DURATION,age))

func _cut_vector(frame: int, fraction: float, channel: int) -> Vector3:
	var a: Vector3 = CUT_POSES[frame][channel]
	var b: Vector3 = CUT_POSES[frame+1][channel]
	return a.lerp(b,fraction)

func _plant_leg(i: int, delta: Vector3) -> void:
	if delta.length_squared() < 0.0000001:
		return
	var thigh := _hips[i].basis
	var shin := thigh*_knees[i].basis
	var foot := shin*_feet[i].basis
	var upper := thigh*_knees[i].position
	var lower := shin*_feet[i].position
	var ankle := upper+lower+delta
	var axis := ankle.normalized()
	var a := upper.length()
	var b := lower.length()
	var distance := clampf(ankle.length(),absf(a-b)+0.0001,a+b-0.0001)
	var along := (a*a-b*b+distance*distance)/(2.0*distance)
	var knee_plane := upper-axis*upper.dot(axis)
	if knee_plane.length_squared() < 0.000001:
		knee_plane = Vector3.RIGHT-axis*axis.x
	var knee := axis*along+knee_plane.normalized()*sqrt(maxf(0.0,a*a-along*along))
	var knee_to_ankle := axis*distance-knee
	thigh = Basis(Quaternion(upper.normalized(),knee.normalized()))*thigh
	shin = Basis(Quaternion(lower.normalized(),knee_to_ankle.normalized()))*shin
	_hips[i].basis = thigh
	_knees[i].basis = thigh.inverse()*shin
	_feet[i].basis = shin.inverse()*foot

func _arm_pose(i: int, gait: float, frame: int, fraction: float, weight: float) -> void:
	var suffix := "P" if i == 0 else "N"
	var side := 1.0 if i == 0 else -1.0
	var walk := side*gait
	var shoulder := Basis(Vector3.UP,side*0.06) * Basis(Vector3.RIGHT,-side*(0.10+0.07*_charge)) * Basis(Vector3.BACK,0.14+0.48*walk-0.48*_charge)
	var elbow := Basis(Vector3.BACK,0.15+0.14*maxf(0.0,walk))
	var wrist := Basis(Vector3.UP,side*0.08)
	if weight > 0.0:
		var channel := 1+3*i
		var upper := _cut_vector(frame,fraction,channel).normalized()
		var lower := _cut_vector(frame,fraction,channel+1).normalized()
		var edge := _cut_vector(frame,fraction,channel+2).normalized()
		var aimed_shoulder := Basis(Quaternion(_joints["Elbow"+suffix].position.normalized(),upper))
		var aimed_elbow := Basis(Quaternion(_joints["Wrist"+suffix].position.normalized(),aimed_shoulder.inverse()*lower))
		var aimed_wrist := Basis(Quaternion(_joints["BladeTip"+suffix].position.normalized(),(aimed_shoulder*aimed_elbow).inverse()*edge))
		shoulder = shoulder.slerp(aimed_shoulder,weight)
		elbow = elbow.slerp(aimed_elbow,weight)
		wrist = wrist.slerp(aimed_wrist,weight)
	_joints["Shoulder"+suffix].basis = shoulder
	_joints["Elbow"+suffix].basis = elbow
	_joints["Wrist"+suffix].basis = wrist

func _begin_light() -> void:
	if _light == null:
		_light = StandardMaterial3D.new()
		_light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_light.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_light.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_light.cull_mode = BaseMaterial3D.CULL_DISABLED
		_light.vertex_color_use_as_albedo = true
	_trail.surface_begin(Mesh.PRIMITIVE_TRIANGLES,_light)

func _blade_light() -> void:
	_trail.clear_surfaces()
	if _preparing < 0 and minf(_ages[0],_ages[1]) >= 0.17 and _charge <= 0.10:
		_edge_samples[0].clear()
		_edge_samples[1].clear()
		return
	var active := false
	for i in 2:
		var suffix := "P" if i == 0 else "N"
		var age := _ages[i]
		var samples: Array = _edge_samples[i]
		var tip := to_local(_joints["BladeTip"+suffix].global_position)
		var grip := to_local(_joints["BladeBase"+suffix].global_position)
		var inner := grip.lerp(tip,0.60)
		if _preparing == i or age < 0.17:
			while not samples.is_empty() and _edge_time-float(samples.front()[0]) > 0.067:
				samples.pop_front()
			if not samples.is_empty() and float(samples.back()[0]) == _edge_time:
				samples.pop_back()
			samples.append([_edge_time,inner,tip])
		else:
			samples.clear()
		if age < 0.15 and samples.size() > 1:
			if not active:
				_begin_light()
				active = true
			var strength := 0.32*(1.0-smoothstep(0.035,0.15,age))
			for j in range(1,samples.size()):
				var back: Array = samples[j-1]
				var front: Array = samples[j]
				_strip(back[1],back[2],front[1],front[2],strength*(1.0-(_edge_time-float(front[0]))/0.067))
		elif _charge > 0.10:
			if not active:
				_begin_light()
				active = true
			var edge := to_local(_joints["BladeTip"+suffix].global_position)
			var hilt := to_local(_joints["BladeBase"+suffix].global_position)
			var trailing: Vector3 = _projection.basis * _facing.basis * Vector3(-0.30,0.035,0)*_charge
			_strip(edge+trailing, edge+trailing, hilt.lerp(edge,0.73),edge,0.32*_charge)
	if active:
		_trail.surface_end()

func _strip(back_inner: Vector3, back_tip: Vector3, inner: Vector3, tip: Vector3, energy: float) -> void:
	var vertices := PackedVector3Array([back_inner, back_tip, tip, back_inner, tip, inner])
	for i in vertices.size():
		var bright := i == 1 or i == 2 or i == 4
		_trail.surface_set_color(Color(0.29,0.82,1.0,energy if bright else energy*0.23))
		_trail.surface_add_vertex(vertices[i])

func destroy() -> void:
	if death_age >= 0.0:
		return
	death_age = 0.0
	_trail.clear_surfaces()
	for key in _joints:
		_dying_pose[key] = _joints[key].transform
	var cache := {}
	for child in model_root.find_children("*","MeshInstance3D",true,false):
		var piece := child as MeshInstance3D
		for s in piece.mesh.get_surface_count():
			var original := piece.get_active_material(s) as BaseMaterial3D
			if original == null:
				continue
			if not cache.has(original):
				var phase := ShaderMaterial.new()
				phase.shader = Dissolve
				phase.set_shader_parameter("paint",original.albedo_texture)
				phase.set_shader_parameter("tint",original.albedo_color)
				phase.set_shader_parameter("glow",original.emission_texture)
				phase.set_shader_parameter("finish",original.metallic_texture)
				cache[original] = phase
				_phase_materials.append(phase)
			piece.set_surface_override_material(s,cache[original])
	_death_pose()

func _death_pose() -> void:
	if death_age >= WRECK_DURATION:
		model_root.hide()
		_trail_instance.hide()
		return
	var kneel := smoothstep(0.04,0.42,death_age)
	var fall := smoothstep(0.15,0.66,death_age)
	var pelvis: Transform3D = _dying_pose.Pelvis
	_joints.Pelvis.position = pelvis.origin + Vector3(-0.045,-0.135,0.065)*_diameter*kneel
	_joints.Chest.basis = _dying_pose.Chest.basis * Basis(Vector3.BACK,-0.72*fall) * Basis(Vector3.RIGHT,0.39*fall)
	_joints.Head.basis = _dying_pose.Head.basis * Basis(Vector3.BACK,-0.38*fall)
	for i in 2:
		var suffix := "P" if i == 0 else "N"
		var bend := kneel*(0.70 if i == 0 else 0.38)
		_hips[i].basis = _dying_pose["Hip"+suffix].basis * Basis(Vector3.BACK,bend)
		_knees[i].basis = _dying_pose["Knee"+suffix].basis * Basis(Vector3.BACK,-2.0*bend)
		_feet[i].basis = _dying_pose["Ankle"+suffix].basis * Basis(Vector3.BACK,bend)
		_joints["Shoulder"+suffix].basis = _dying_pose["Shoulder"+suffix].basis * Basis(Vector3.BACK,-0.43*fall)
		_joints["BladeShell"+suffix].visible = death_age < 0.14+0.035*i
	var floor_y := model_root.to_global(Vector3(0,_bounds.position.y,0)).y
	var height := maxf(0.001,model_root.to_global(Vector3(0,_bounds.end.y,0)).y-floor_y)
	var cutoff := lerpf(-0.10,1.06,smoothstep(0.21,0.93,death_age))
	for material in _phase_materials:
		material.set_shader_parameter("floor_height",floor_y)
		material.set_shader_parameter("body_height",height)
		material.set_shader_parameter("cutoff",cutoff)

	_phase_motes()

# Pin the light to the dissolving body; as the last armour disappears, a few
# blue slivers lift clear and fade, leaving the floor visible underneath.
func _phase_motes() -> void:
	_trail.clear_surfaces()
	if death_age < 0.24:
		return
	var core := to_local(_joints.Chest.global_position)
	var active := false
	for i in 9:
		var t := (death_age-0.24-0.037*i)/0.40
		if t <= 0.0 or t >= 1.0:
			continue
		if not active:
			_begin_light()
			active = true
		var angle := 2.39996*i
		var outward := Vector3(cos(angle),0,sin(angle))
		var pos := core + _projection.basis*_facing.basis*(outward*(0.10+0.19*t) + Vector3.UP*(-0.32+0.045*i+0.28*t))
		var width := 0.016*sin(PI*t)
		var side := _projection.basis*_facing.basis*Vector3(-outward.z,0,outward.x)*width
		var up := _projection.basis*Vector3.UP
		var glow := Color(0.34,0.77,1.0,sin(PI*t)*0.82)
		for point in [pos-side,pos+side,pos+up*width*2.7,pos+side,pos-side,pos-up*width*1.5]:
			_trail.surface_set_color(glow)
			_trail.surface_add_vertex(point)
	if active:
		_trail.surface_end()

func is_finished() -> bool:
	return death_age >= WRECK_DURATION
