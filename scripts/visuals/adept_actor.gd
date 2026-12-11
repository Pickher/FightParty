extends Node3D
## The resonating glaive is part of the left gauntlet on the uploaded model.
const RIG_PATH := "res://assets/models/adept/adept_rig.glb"
const MODE := "resonating_glaive"
const Dissolve = preload("res://scripts/visuals/vanguard_phase.gdshader")
const Shade = preload("res://scripts/visuals/adept_shade.gdshader")
const ATTACK_DURATION := 0.46
const RELEASE_TIME := 0.115
const PREP_DURATION := RELEASE_TIME
const CAST_DURATION := 0.60
const WRECK_DURATION := 0.95
const STRIDE := 0.85
const WALK_RATE := 1.35
const STANCE := 0.60

enum Surface { SOLID, SHADE, PHASE }
var heading := 0.0
var shot_age := INF
var cast_age := INF
var death_age := -1.0
var model_root: Node3D
var _projection := Node3D.new()
var _facing := Node3D.new()
var _joint := {}
var _bind := {}
var _pose_at_death := {}
var _surfaces: Array[MeshInstance3D] = []
var _shade_materials := {}
var _phase_materials := {}
var _surface := Surface.SOLID
var _shade := false
var _phase := 0.0
var _clock := 0.0
var _moving := 0.0
var _direction := 1.0
var _turn := 0.0
var _look_lead := 0.0
var _face_to_forward := Basis.IDENTITY
var _prepare := 0.0
var _aim := 0.0
var _height := 1.0
var _diameter := 1.0
var _floor := 0.0
var _sole_height := PackedFloat32Array([0.0,0.0])
var _barrel_axis := Vector3.DOWN
var _crest: Node3D
var _skirts: Array[Node3D] = []

func setup(model: PackedScene, bounds: AABB, initial_heading: float) -> bool:
	if model == null or bounds.size.y <= 0.0:
		return false
	add_child(_projection)
	_projection.add_child(_facing)
	model_root = model.instantiate() as Node3D
	_facing.add_child(model_root)
	var names := PackedStringArray(["Pelvis","Chest","Head","Muzzle","MuzzleBase"])
	for side in ["L","R"]:
		for name_part in ["Hip","Knee","Ankle","Sole","Shoulder","Elbow","Wrist"]:
			names.append(name_part+side)
		_skirts.append(model_root.find_child("Skirt"+side,true,false) as Node3D)
	for joint_name in names:
		var node := model_root.find_child(joint_name,true,false) as Node3D
		if node == null:
			return false
		_joint[joint_name] = node
		_bind[joint_name] = node.transform
	var eyes := model_root.find_child("EyeLine", true, false) as Node3D
	if eyes == null:
		return false
	_face_to_forward = eyes.basis.inverse()
	_crest = model_root.find_child("Crest",true,false) as Node3D
	_height = bounds.size.y
	_diameter = _height / 1.43
	_floor = bounds.position.y
	var pelvis: Vector3 = model_root.to_local(_joint.Pelvis.global_position)
	for i in 2:
		var sole: Node3D = _joint.SoleL if i == 0 else _joint.SoleR
		_sole_height[i] = model_root.to_local(sole.global_position).y - _floor
	var wrist: Node3D = _joint.WristL
	_barrel_axis = (wrist.to_local(_joint.Muzzle.global_position) - wrist.to_local(_joint.MuzzleBase.global_position)).normalized()
	if _barrel_axis.is_zero_approx():
		return false
	model_root.scale = Vector3.ONE / _diameter
	model_root.position = -Vector3(pelvis.x,_floor+_height*0.43,pelvis.z)/_diameter
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var overhead := smoothstep(0.86,0.995,camera.global_basis.z.normalized().dot(Vector3.UP))
		_projection.basis = Basis(Vector3.RIGHT,Vector3(0,1,-0.59*overhead),Vector3.BACK)
	for mesh in model_root.find_children("*","MeshInstance3D",true,false):
		_surfaces.append(mesh as MeshInstance3D)
	heading = initial_heading
	_aim = heading
	_pose()
	return true

func travel_phase() -> float:
	return _phase

func set_shade(active: bool) -> void:
	_shade = active
	if death_age < 0.0:
		_set_surface(Surface.SHADE if active else Surface.SOLID)

func cast_shade(elapsed: float = 0.0) -> void:
	if death_age < 0.0 and not _shade and elapsed < CAST_DURATION:
		cast_age = maxf(0.0,elapsed)
		_pose()

func set_attack_preparation(amount: float) -> void:
	_prepare = clampf(amount,0.0,1.0)

func fire_at(mode: String, target_offset: Vector2, elapsed: float = 0.0, _side: int = 0) -> void:
	if death_age >= 0.0 or _shade or mode != MODE or elapsed >= ATTACK_DURATION:
		return
	_aim = target_offset.angle() if not target_offset.is_zero_approx() else heading
	# The hips carry the part of the turn beyond the shoulder's aiming arc.
	heading = _aim - clampf(angle_difference(heading,_aim),-0.82,0.82)
	shot_age = maxf(0.0,elapsed)
	_prepare = 0.0
	_pose()

func advance(dt: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	if dt <= 0.0:
		return
	if death_age >= 0.0:
		death_age += dt
		_death_pose()
		return
	var old := heading
	var target := desired_heading
	if absf(distance) < 0.00001:
		if shot_age < 0.22:
			target = _aim
		elif is_finite(aim_heading):
			target = aim_heading
	heading = rotate_toward(heading,target,dt*7.8)
	# Look into a corner as the hips follow the new travel vector.
	var lead := clampf(angle_difference(heading, target), -0.52, 0.52)
	_look_lead = move_toward(_look_lead, lead, dt * 6.0)
	var turn_distance := angle_difference(old,heading)*0.22
	var total := absf(distance)+absf(turn_distance)
	_phase = fposmod(_phase + minf(total/STRIDE,dt*WALK_RATE),1.0)
	_moving = move_toward(_moving,float(total>0.00001),dt*7.0)
	if absf(distance)>0.00001:
		_direction = signf(distance)
	_turn = move_toward(_turn,turn_distance/maxf(0.00001,total),dt*8.0)
	if shot_age >= ATTACK_DURATION:
		_aim = aim_heading if is_finite(aim_heading) else heading
	_clock = fmod(_clock+dt,128.0)
	shot_age += dt
	cast_age += dt
	_pose()

func muzzle_position() -> Vector3:
	return _joint.Muzzle.global_position

func muzzle_direction_world(_mode: String = MODE, _side: int = 0) -> Vector3:
	return (muzzle_position() - Vector3(_joint.MuzzleBase.global_position)).normalized()

func muzzle_screen_offset(_mode: String = MODE, _side: int = 0) -> Vector2:
	var point := to_local(muzzle_position())
	return Vector2(point.x,point.z)

# The battle atlas and art preview sample the same feet, weapon socket and materials.
func set_sprite_pose(facing: float, action: StringName, phase: float) -> void:
	var t := clampf(phase,0.0,1.0)
	death_age = -1.0
	model_root.show()
	heading = facing
	_aim = facing
	_turn = 0.0
	_look_lead = 0.0
	_direction = 1.0
	_phase = fposmod(t,1.0)
	_clock = _phase*2.3
	_moving = float(action == &"move" or action == &"shade")
	_prepare = t if action == &"prepare" else 0.0
	shot_age = t*ATTACK_DURATION if action == &"attack" else INF
	cast_age = t*CAST_DURATION if action == &"cast" else INF
	set_shade(action == &"shade")
	_pose()
	if action == &"death":
		destroy()
		death_age = t*WRECK_DURATION
		_death_pose()

func _pose() -> void:
	_facing.rotation.y = -heading
	var wave := sin(_phase*TAU)*_moving
	var breath := sin(_clock*2.7)*(1.0-_moving)
	var cast := smoothstep(0.0,0.17,cast_age)*(1.0-smoothstep(0.34,CAST_DURATION,cast_age))
	var thrust := smoothstep(0.14,0.275,cast_age)
	var raise := maxf(smoothstep(0.0,RELEASE_TIME,shot_age)*(1.0-smoothstep(0.205,ATTACK_DURATION,shot_age)),smoothstep(0.0,1.0,_prepare))
	var recoil := smoothstep(RELEASE_TIME,0.15,shot_age)*(1.0-smoothstep(0.15,0.24,shot_age))
	var left := _foot_frame("L",_phase,0)
	var right := _foot_frame("R",fposmod(_phase+0.5,1.0),1)
	var shift := Vector3((0.015*raise+0.010*cast)*_height,0.0,-0.012*wave*_height)
	var rise := minf(_leg_clearance("L",left,shift),_leg_clearance("R",right,shift))
	shift.y = lerpf(0.0,rise,_moving)
	if _shade:
		shift.y += (0.025+0.012*sin(TAU*2.0*_phase))*_height
	_joint.Pelvis.position = _bind.Pelvis.origin + shift
	_leg("L",left,shift)
	_leg("R",right,shift)
	var aim_yaw := -clampf(angle_difference(heading,_aim),-0.82,0.82)*raise
	_joint.Chest.basis = Basis(Vector3.UP,-wave*0.075+aim_yaw+0.12*raise-0.13*cast) * Basis(Vector3.BACK,0.013*breath-0.045*raise+0.060*recoil+0.025*cast)
	var resting_head := Basis(Vector3.UP, -0.085*raise + 0.10*cast) * Basis(Vector3.BACK, -0.015*breath)
	# Level the brow in the travel frame, independently of the shoulders. Keep
	# a small lateral weight shift and a soft nod at each of the two footfalls.
	var gait := _phase * TAU
	var gaze := Basis(Vector3.UP, -_look_lead + 0.021*sin(gait))
	gaze *= Basis(Vector3.BACK, 0.023*sin(2.0*gait - 0.6)) * Basis(Vector3.RIGHT, 0.017*cos(gait))
	var walking_head: Basis = _joint.Chest.basis.inverse() * gaze * _face_to_forward
	_joint.Head.basis = resting_head.slerp(walking_head, smoothstep(0.0, 1.0, _moving))
	_arm("L",-1.0,wave,raise,recoil,cast,thrust)
	_arm("R",1.0,wave,raise,recoil,cast,thrust)
	for i in 2:
		if _skirts[i] != null:
			var leg: Node3D = _joint.HipL if i == 0 else _joint.HipR
			_skirts[i].basis = Basis.IDENTITY.slerp(leg.basis,0.40)
	if _crest != null:
		_crest.basis = Basis(Vector3.RIGHT,0.035*wave) * Basis(Vector3.BACK,-0.025*cos(_phase*TAU)*_moving-0.045*recoil)

func _foot_frame(side: String, t: float, index: int) -> Transform3D:
	var swing := clampf((t-STANCE)/(1.0-STANCE),0.0,1.0)
	var drive := lerpf(_direction,_turn*(1.0 if index==0 else -1.0),absf(_turn))
	var stride := STRIDE*(0.5*STANCE-t+smoothstep(0.0,1.0,swing))*drive
	var ankle: Vector3 = _bind["Knee"+side].origin+_bind["Ankle"+side].origin
	var fore := stride*_diameter-ankle.x
	var lane := (-0.025 if index==0 else 0.025)*_diameter-ankle.z
	var roll := 0.13*(1.0-smoothstep(0.0,0.13,t))-0.24*smoothstep(0.35,STANCE,t)+0.37*smoothstep(0.10,0.90,swing)
	var angle := roll*drive*_moving
	var lift := (0.073*sin(PI*swing)+0.06*absf(sin(angle)))*_diameter - _sole_height[index]
	if _shade:
		lift += 0.034*_height
	return Transform3D(Basis(Vector3.BACK,angle),Vector3(fore,lift,lane)*_moving)

func _ankle_goal(side: String, foot: Transform3D) -> Vector3:
	var sole: Vector3 = _bind["Sole"+side].origin
	return _bind["Knee"+side].origin+_bind["Ankle"+side].origin+foot.origin+sole-foot.basis*sole

func _leg_clearance(side: String, foot: Transform3D, shift: Vector3) -> float:
	var length: float = (_bind["Knee"+side].origin.length()+_bind["Ankle"+side].origin.length())*0.987
	var point := _ankle_goal(side,foot)-shift
	return point.y+sqrt(maxf(0.0,length*length-point.x*point.x-point.z*point.z))

func _leg(side: String, foot: Transform3D, shift: Vector3) -> void:
	var hip: Node3D = _joint["Hip"+side]
	var knee: Node3D = _joint["Knee"+side]
	var ankle: Node3D = _joint["Ankle"+side]
	var target := _ankle_goal(side,foot)-shift
	var axis := target.normalized()
	var a := knee.position.length()
	var b := ankle.position.length()
	var distance := clampf(target.length(),absf(a-b)+0.0001,a+b-0.0001)
	var along := (distance*distance+a*a-b*b)/(2.0*distance)
	var pole := (Vector3.RIGHT-axis*axis.x).normalized()
	var thigh := axis*along+pole*sqrt(maxf(0.0,a*a-along*along))
	# The standing source has its own slight outward knee bend. Blend from it on takeoff.
	var weight := maxf(_moving,clampf(shift.length()/_height*10.0,0.0,1.0))
	var hip_basis := _align(knee.position,thigh)
	var shin_basis := _align(ankle.position,axis*distance-thigh)
	hip.basis = Basis.IDENTITY.slerp(hip_basis,weight)
	knee.basis = Basis.IDENTITY.slerp(hip_basis.inverse()*shin_basis,weight)
	ankle.basis = Basis.IDENTITY.slerp(shin_basis.inverse()*foot.basis,weight)

static func _align(from: Vector3, to: Vector3) -> Basis:
	return Basis(Quaternion(from.normalized(),to.normalized()))

func _arm(side: String, sign_side: float, wave: float, raise: float, recoil: float, cast: float, thrust: float) -> void:
	var shoulder: Node3D = _joint["Shoulder"+side]
	var elbow: Node3D = _joint["Elbow"+side]
	var wrist: Node3D = _joint["Wrist"+side]
	var shoulder_basis := Basis(Vector3.BACK,sign_side*wave*(0.15 if side=="L" else 0.37))
	var elbow_basis := Basis(Vector3.BACK,0.12+maxf(0.0,sign_side*wave)*0.10)
	var wrist_basis := Basis.IDENTITY
	if side == "L":
		# Lift the entire heavy gauntlet; leave only the last few degrees of aim to the wrist.
		var upper := Vector3(0.55-0.21*recoil,-0.73+0.09*recoil,-0.30)
		var lower := Vector3(0.94-0.08*recoil,0.29+0.23*recoil,0.03)
		var aimed_upper := _align(elbow.position,upper)
		var aimed_lower := _align(wrist.position,lower)
		var target: Vector3 = _joint.Chest.basis.inverse() * Basis(Vector3.UP,-angle_difference(heading,_aim)) * Vector3.RIGHT
		var bore := _align(aimed_lower*_barrel_axis,target) * aimed_lower
		shoulder_basis = shoulder_basis.slerp(aimed_upper,raise)
		elbow_basis = elbow_basis.slerp(aimed_upper.inverse()*aimed_lower,raise)
		wrist_basis = wrist_basis.slerp(aimed_lower.inverse()*bore,raise)
	else:
		# The empty palm gathers the shade at the breastplate, then opens towards the projection.
		var upper := Vector3(0.25,-0.78,0.47).lerp(Vector3(0.64,-0.40,0.50),thrust)
		var lower := Vector3(0.16,0.74,-0.64).lerp(Vector3(0.86,0.45,-0.10),thrust)
		var cast_upper := _align(elbow.position,upper)
		var cast_lower := _align(wrist.position,lower)
		shoulder_basis = shoulder_basis.slerp(cast_upper,cast)*Basis(Vector3.BACK,-0.10*raise)
		elbow_basis = elbow_basis.slerp(cast_upper.inverse()*cast_lower,cast)
		wrist_basis = Basis(Vector3.RIGHT,0.45*cast)
	shoulder.basis = shoulder_basis
	elbow.basis = elbow_basis
	wrist.basis = wrist_basis

func destroy() -> void:
	if death_age >= 0.0:
		return
	death_age = 0.0
	for key in _joint:
		_pose_at_death[key] = _joint[key].transform
	_set_surface(Surface.PHASE)
	_death_pose()

func _death_pose() -> void:
	if is_finished():
		model_root.hide()
		return
	var stagger := smoothstep(0.0,0.13,death_age)
	var fold := smoothstep(0.12,0.52,death_age)
	_joint.Pelvis.position = _pose_at_death.Pelvis.origin+Vector3(-0.035*stagger,-0.12*fold,0.055*fold)*_height
	_joint.Chest.basis = _pose_at_death.Chest.basis * Basis(Vector3.BACK,0.25*stagger-0.54*fold) * Basis(Vector3.RIGHT,0.25*fold)
	_joint.Head.basis = _pose_at_death.Head.basis * Basis(Vector3.BACK,0.26*stagger-0.42*fold)
	for side in ["L","R"]:
		var buckle := fold * (0.59 if side=="R" else 0.31)
		_joint["Hip"+side].basis = _pose_at_death["Hip"+side].basis * Basis(Vector3.BACK,buckle)
		_joint["Knee"+side].basis = _pose_at_death["Knee"+side].basis * Basis(Vector3.BACK,-1.8*buckle)
		_joint["Ankle"+side].basis = _pose_at_death["Ankle"+side].basis * Basis(Vector3.BACK,0.8*buckle)
		_joint["Shoulder"+side].basis = _pose_at_death["Shoulder"+side].basis * Basis(Vector3.BACK,-0.33*fold)
	var floor_y := model_root.to_global(Vector3(0,_floor,0)).y
	var size_y := model_root.to_global(Vector3(0,_floor+_height,0)).y-floor_y
	for material in _phase_materials.values():
		material.set_shader_parameter("floor_height",floor_y)
		material.set_shader_parameter("body_height",maxf(0.001,size_y))
		material.set_shader_parameter("cutoff",lerpf(-0.1,1.07,smoothstep(0.22,0.87,death_age)))

func is_finished() -> bool:
	return death_age >= WRECK_DURATION

func _set_surface(kind: Surface) -> void:
	if _surface == kind:
		return
	_surface = kind
	for piece in _surfaces:
		for i in piece.mesh.get_surface_count():
			if kind == Surface.SOLID:
				piece.set_surface_override_material(i,null)
				continue
			var original := piece.mesh.surface_get_material(i) as BaseMaterial3D
			if original == null:
				continue
			var materials := _shade_materials if kind==Surface.SHADE else _phase_materials
			if not materials.has(original):
				var material := ShaderMaterial.new()
				material.shader = Shade if kind==Surface.SHADE else Dissolve
				material.set_shader_parameter("paint",original.albedo_texture)
				material.set_shader_parameter("tint",original.albedo_color)
				if kind==Surface.PHASE:
					material.set_shader_parameter("glow",original.emission_texture)
					var finish := original.metallic_texture
					if finish == null:
						# The source stores roughness/metalness as constants, not a packed map.
						var pixel := Image.create(1,1,false,Image.FORMAT_RGB8)
						pixel.set_pixel(0,0,Color(1.0,original.roughness,original.metallic))
						finish = ImageTexture.create_from_image(pixel)
					material.set_shader_parameter("finish",finish)
				materials[original] = material
			piece.set_surface_override_material(i,materials[original])
