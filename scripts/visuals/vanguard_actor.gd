extends Node3D
## Articulated zealot. Distances are signed unit footprints and angles are map headings.
const RIG_PATH := "res://assets/models/vanguard/vanguard_rig.glb"
const Stride = preload("res://scripts/visuals/viking_stride.gd")
const Dissolve = preload("res://scripts/visuals/vanguard_phase.gdshader")
const STRIDE := 0.88
const CHARGE_STRIDE := 1.10
const SLASH_DURATION := 0.38
const WRECK_DURATION := 0.95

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

func advance(delta: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	if delta <= 0.0:
		return
	if death_age >= 0.0:
		death_age += delta
		_death_pose()
		return
	var before := heading
	var desired := desired_heading
	if minf(_ages[0], _ages[1]) < 0.22:
		desired = _contact_angle
	elif is_finite(aim_heading) and absf(distance) < 0.0001:
		desired = aim_heading
	heading = rotate_toward(heading, desired, delta*8.5)
	_clock = fmod(_clock+delta, 500.0)
	_charge = move_toward(_charge, float(_charge_target), delta*7.0)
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
	_ages[strike] = maxf(0.0, elapsed)
	_pose()

func _pose() -> void:
	_facing.rotation.y = -heading
	_joints.Pelvis.transform = _rests.Pelvis
	for i in 2:
		_hips[i].basis = Basis.IDENTITY
		_knees[i].basis = Basis.IDENTITY
		_feet[i].basis = Basis.IDENTITY
	_stride.pose(_joints.Pelvis, _hips, _knees, _feet, 1.0)
	var gait := sin(_stride.phase*TAU)*_stride.weight
	var first := _follow_through(_ages[0])
	var second := _follow_through(_ages[1])
	var attack := maxf(first, second)
	var twist := first - second
	if attack > 0.0:
		_combat_step()
	var aim := -clampf(angle_difference(heading,_contact_angle),-0.75,0.75)*attack
	var breath := sin(_clock*2.6)*(1.0-_stride.weight)
	_joints.Chest.basis = Basis(Vector3.UP, aim+0.53*twist-0.15*gait) * Basis(Vector3.BACK, -0.27*_charge-0.18*attack+0.018*breath) * Basis(Vector3.RIGHT,-0.08*twist)
	_joints.Head.basis = Basis(Vector3.UP,-0.30*twist+0.09*gait) * Basis(Vector3.BACK,0.17*_charge+0.10*attack)
	for i in 2:
		_arm_pose(i, _ages[i], gait)
	_blade_light(gait)

# The first contact grazes the near side; the chest carries the edge through
# the centre and rolls to a stop. The second cut unwinds in the other direction.
func _follow_through(age: float) -> float:
	return (0.28+0.72*smoothstep(0.0,0.085,age)) * (1.0-smoothstep(0.16,SLASH_DURATION,age))

func _combat_step() -> void:
	var reach := PackedFloat32Array()
	var lift := PackedFloat32Array()
	for i in 2:
		var age := _ages[i]
		var step_out := smoothstep(0.0,0.105,age)
		var step_back := smoothstep(0.17,0.28,age) if i == 0 else smoothstep(0.225,SLASH_DURATION,age)
		reach.append(step_out*(1.0-step_back))
		lift.append(sin(PI*step_out)+0.70*sin(PI*step_back))
	# Shift weight over the leading boot. Moving the body and solving the
	# legs separately leaves the supporting sole where it was planted.
	var weight := maxf(reach[0],reach[1])
	var shift := Vector3(0.105*weight,-0.048*weight,0.025*(reach[0]-reach[1]))*_diameter
	_joints.Pelvis.position += shift
	for i in 2:
		var step := Vector3(0.18*reach[i],0.048*lift[i],0.0)*_diameter
		_plant_leg(i, step-shift)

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

# Poses describe directions of the upper arm and forearm in chest space.
# X is forward. The signed Z axis is outboard for the arm making this cut.
# Mirroring only the lateral axis preserves the descending first cut and the
# ascending second cut. The blades stay rigidly attached to their bracers.
func _arm_pose(i: int, age: float, gait: float) -> void:
	var suffix := "P" if i == 0 else "N"
	var side := 1.0 if i == 0 else -1.0
	var walk := side*gait
	var shoulder := Basis(Vector3.UP,side*0.06) * Basis(Vector3.RIGHT,-side*(0.10+0.07*_charge)) * Basis(Vector3.BACK,0.14+0.48*walk-0.48*_charge)
	var elbow := Basis(Vector3.BACK,0.15+0.14*maxf(0.0,walk))
	var wrist := Basis(Vector3.UP,side*0.08)
	var load_upper := Vector3(-0.68,0.05,0.73) if i == 0 else Vector3(-0.76,-0.31,0.57)
	var load_lower := Vector3(-0.46,0.85,0.26) if i == 0 else Vector3(-0.52,-0.33,0.79)
	var upper := load_upper
	var lower := load_lower
	var stroke := 0.0
	# While the leading hand clears the centre line the other elbow goes
	# behind the ribs. An interrupted combo only draws this hand back to guard.
	if i == 1:
		stroke = smoothstep(0.025,0.19,_ages[0])*(1.0-smoothstep(0.23,SLASH_DURATION,_ages[0]))
	if age < SLASH_DURATION:
		var entry_upper := Vector3(0.12,0.34,0.93) if i == 0 else Vector3(0.21,-0.38,0.90)
		var entry_lower := Vector3(0.81,0.41,0.46) if i == 0 else Vector3(0.81,-0.23,0.54)
		var cut_upper := Vector3(0.91,0.14,0.39) if i == 0 else Vector3(0.87,0.23,0.44)
		var cut_lower := Vector3(0.96,-0.15,-0.25) if i == 0 else Vector3(0.90,0.34,-0.27)
		var finish_upper := Vector3(0.98,0.18,-0.12) if i == 0 else Vector3(0.91,0.40,-0.11)
		var finish_lower := Vector3(0.80,-0.35,-0.49) if i == 0 else Vector3(0.65,0.57,-0.50)
		if age < 0.0:
			var approach := smoothstep(-0.10,0.0,age)
			upper = upper.lerp(entry_upper,approach)
			lower = lower.lerp(entry_lower,approach)
		elif age < 0.056:
			var extension := smoothstep(0.0,0.056,age)
			upper = entry_upper.lerp(cut_upper,extension)
			lower = entry_lower.lerp(cut_lower,extension)
		else:
			var carry := smoothstep(0.056,0.127,age)
			upper = cut_upper.lerp(finish_upper,carry)
			lower = cut_lower.lerp(finish_lower,carry)
		# Arrest the edge in front of the opposing shoulder. Then draw the
		# elbow back along the outside of the armour to make room for the
		# returning blade; a direct blend to rest cuts through the waist.
		var recoil := smoothstep(0.187,0.292,age)
		upper = upper.normalized().slerp(Vector3(-0.68,-0.30,0.67).normalized(),recoil)
		lower = lower.normalized().slerp(Vector3(-0.12,0.17,0.98).normalized(),recoil)
		stroke = 1.0-smoothstep(0.27,SLASH_DURATION,age)
	if stroke > 0.0:
		upper.z *= side
		lower.z *= side
		var aimed_shoulder := Basis(Quaternion(_joints["Elbow"+suffix].position.normalized(),upper.normalized()))
		var aimed_elbow := Basis(Quaternion(_joints["Wrist"+suffix].position.normalized(),(aimed_shoulder.inverse()*lower).normalized()))
		shoulder = shoulder.slerp(aimed_shoulder,stroke)
		elbow = elbow.slerp(aimed_elbow,stroke)
		wrist = wrist.slerp(Basis.IDENTITY,stroke)
	_joints["Shoulder"+suffix].basis = shoulder
	if _guards[i] != null:
		_guards[i].basis = Basis.IDENTITY.slerp(shoulder,0.25)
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

func _blade_light(gait: float) -> void:
	_trail.clear_surfaces()
	var active := false
	for i in 2:
		var suffix := "P" if i == 0 else "N"
		var age := _ages[i]
		if age < 0.19:
			if not active:
				_begin_light()
				active = true
			var tip: Node3D = _joints["BladeTip"+suffix]
			var hilt: Node3D = _joints["BladeBase"+suffix]
			var previous := Vector3.ZERO
			var previous_inner := Vector3.ZERO
			for j in range(6):
				var t := float(j)/5.0
				_arm_pose(i,age-0.056*(1.0-t),gait)
				var edge := to_local(tip.global_position)
				var inner := to_local(hilt.global_position).lerp(edge,0.50)
				if j > 0:
					var fade := (1.0-smoothstep(0.115,0.19,age))*t
					_strip(previous_inner, previous, inner, edge, 0.46*fade)
				previous = edge
				previous_inner = inner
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
