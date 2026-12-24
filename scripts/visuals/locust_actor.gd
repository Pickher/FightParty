extends Node3D
## Ground locust. Parent supplies the ejection arc, ground travel and spit.
const Model = preload("res://assets/models/locust/locust_rig.glb")
const Shell = preload("res://scripts/visuals/locust_shell.gdshader")
const DEATH_TIME := .85
const SCALE := .59 / 1.906
const STRIDE := .395
const DUTY := .255
const FEET := [Vector3(-.479,-.569,.335), Vector3(.543,-.575,.269),
	Vector3(-.543,-.550,-.249), Vector3(.486,-.585,-.273)]
const OFFSETS := [.0, .5, .57, .07]

var rig: Skeleton3D
var _model: Node3D
var _coat: ShaderMaterial
var _phase: float
var _joints := {}
var _hips: Array[int] = []
var _knees: Array[int] = []
var _base: Vector3
var _lip: Vector3

func setup(seed_value: int = 0) -> void:
	if rig:
		return
	_phase = fposmod(2.399963*seed_value, TAU)
	_model = Model.instantiate()
	add_child(_model)
	rig = _model.get_node("Skeleton3D")
	var shell: MeshInstance3D = rig.get_node("Carapace")
	shell.extra_cull_margin = 1.45
	var source := shell.get_active_material(0) as BaseMaterial3D
	_coat = ShaderMaterial.new()
	_coat.shader = Shell
	_coat.set_shader_parameter("paint", source.albedo_texture)
	_coat.set_shader_parameter("relief", source.normal_texture)
	_coat.set_shader_parameter("finish", source.roughness_texture)
	_coat.set_shader_parameter("seed_phase", _phase)
	shell.material_override = _coat
	for i in rig.get_bone_count():
		_joints[rig.get_bone_name(i)] = i
	for name_prefix in ["LFore","RFore","LHind","RHind"]:
		_hips.append(_joints[name_prefix+"Hip"])
		_knees.append(_joints[name_prefix+"Knee"])
	_base = rig.get_bone_rest(_joints.Thorax).origin
	_lip = Vector3(0,-.351,.804) - rig.get_bone_global_rest(_joints.Head).origin
	sample(0,0,0,0,0)

func mouth_port() -> Vector3:
	# Use the two local poses directly, even before entering the scene tree.
	var head := rig.get_bone_pose(_joints.Thorax) * rig.get_bone_pose(_joints.Head)
	return _model.transform * (head * _lip)

static func _pulse(age: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start,peak,age)*(1.-smoothstep(peak,end,age))

func _bend(bone: int, pitch: float, yaw: float, roll: float) -> void:
	rig.set_bone_pose_rotation(bone, Quaternion.from_euler(Vector3(pitch,yaw,roll)))

# Four short legs. During contact the foot moves backwards at ground speed.
# Solve both segments in thorax space to compensate for body pitch and roll.
func _foot(i: int, inverse: Transform3D, step_phase: float, run: float,
		turn: float, tuck: float, land: float, wilt: float) -> void:
	var hip := _hips[i]
	var knee := _knees[i]
	var socket := rig.get_bone_rest(hip).origin
	var thigh := rig.get_bone_rest(knee).origin
	var foot: Vector3 = FEET[i]
	var calf := foot - _base - socket - thigh
	var side := signf(foot.x)
	var fore := signf(foot.z)
	var step := fposmod(step_phase + float(OFFSETS[i]), 1.)
	var rise := clampf((step-DUTY)/(1.-DUTY),0.,1.)
	var lift := run*pow(sin(PI*rise),2.)
	var reach := (DUTY*.5-step+smoothstep(0.,1.,rise))*(STRIDE/SCALE)
	var target := Vector3(side*(.49+.094*lift+.05*land), -.573+.151*lift,
		fore*(.257+.05*land)+run*reach-side*.076*turn)
	target = inverse * target - socket
	target = target.lerp(Vector3(-side*.07,-.163,-fore*.085), maxf(tuck,wilt))
	var axis := target.normalized()
	var span := clampf(target.length(), absf(thigh.length()-calf.length())+.0001,
		thigh.length()+calf.length()-.0001)
	var pole := Vector3(side, .32, fore*.17)
	var along := (thigh.length_squared()-calf.length_squared()+span*span)/(2.*span)
	var outward := (pole-axis*pole.dot(axis)).normalized()
	var elbow := axis*along+outward*sqrt(maxf(.0,thigh.length_squared()-along*along))
	var q := Quaternion(thigh.normalized(),elbow.normalized())
	var r := Quaternion(calf.normalized(),(axis*span-elbow).normalized())
	rig.set_bone_pose_rotation(hip,q)
	rig.set_bone_pose_rotation(knee,q.inverse()*r)

func sample(time: float, heading: float, distance: float, moving: float, turn: float,
		birth_age: float = INF, attack_age: float = INF, death_age: float = INF,
		expired: bool = false) -> void:
	if not rig:
		setup()
	var dead := is_finite(death_age) and death_age >= .0
	_model.visible = not dead or death_age < DEATH_TIME
	if not _model.visible:
		return
	var age := death_age if dead else -1.
	var wilt := smoothstep(.012,.484,age) if expired else .0
	var spasm := sin(age*48.+_phase)*_pulse(age,.0,.135,.42) if expired else .0
	var vanish := smoothstep(.432,DEATH_TIME,age) if expired else .0
	var tuck := 1.-smoothstep(.012,.218,birth_age)
	var land := _pulse(birth_age,.17,.242,.345)
	var unfold := _pulse(birth_age,.055,.155,.278)
	# Damage has zero windup. The jaws are open on the event frame, then the
	# sac contracts and the shock travels back through the head and guards.
	var firing := not dead and attack_age >= .0
	var spit := 1.-smoothstep(.025,.127,attack_age) if firing else .0
	var kick := _pulse(attack_age,.014,.090,.248) if firing else .0
	var settle := _pulse(attack_age,.133,.227,.362) if firing else .0
	var run := .0 if dead else clampf(moving,0.,1.)*smoothstep(.127,.26,birth_age)
	var steer := .0 if dead else clampf(turn,-1.,1.)
	var phase := distance/STRIDE + _phase/TAU
	var pulse := sin(time*4.81+_phase)*(1.-wilt)
	var sway := sin(TAU*phase)*run
	var bounce := -cos(TAU*(phase-.135)*2.)*run
	var size := SCALE*(1.-.43*tuck)*(1.-.25*wilt)*(1.-.99*vanish)
	_model.scale = Vector3.ONE * size
	_model.rotation.y = PI*.5-heading
	_model.position.y = .577*size
	var shift := Vector3(.026*sway,
		-.027+.014*pulse+.029*bounce-.071*land+.034*kick-.134*wilt,
		.049*spit-.072*kick+.016*settle)
	var tilt := Vector3(-.33*tuck+.32*unfold+.097*land-.122*spit+.059*settle+.094*wilt,
		.073*sway-.127*steer, .043*sway+.15*steer+.064*spasm)
	var root := Transform3D(Basis.from_euler(tilt),_base+shift)
	rig.set_bone_pose_position(_joints.Thorax,root.origin)
	rig.set_bone_pose_rotation(_joints.Thorax,root.basis.get_rotation_quaternion())
	var inverse := root.inverse()
	for i in 4:
		_foot(i,inverse,phase,run,steer,tuck,land,wilt)
	_bend(_joints.Head, -.097-.115*spit-.154*kick+.211*tuck+.189*wilt,
		-.078*sway-.091*steer+.039*sin(time*3.+_phase), -.035*sway-.083*spasm)
	_bend(_joints.Jaw, .024+.207*spit+.082*kick+.017*pulse,0.,0.)
	_bend(_joints.Sac, .057*pulse-.057*bounce-.19*spit+.18*kick-.38*tuck-.31*wilt,
		-.115*sway+.225*steer,0.)
	var swell := .025*pulse-.121*spit+.056*settle-.322*wilt
	rig.set_bone_pose_scale(_joints.Sac,Vector3.ONE*(1.+swell))
	for i in 2:
		var side := -1. if i == 0 else 1.
		var open := .061+.318*spit+.227*kick-.076*settle+.10*land+.19*unfold+.053*spasm
		open += side*.091*sway+.046*sin(time*5.3+side+_phase)-.287*tuck-.266*wilt
		_bend(_joints.LSickle if i == 0 else _joints.RSickle,
			-.207-.119*side*sway-.24*kick-.13*spit+.191*land+.195*wilt,
			side*open,side*(.37*tuck+.24*wilt+.123*spit))
	_coat.set_shader_parameter("spit",spit+.37*kick)
	_coat.set_shader_parameter("burst",age if not expired else -1.)
	_coat.set_shader_parameter("wilt",wilt+.55*vanish)
