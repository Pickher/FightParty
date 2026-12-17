extends Node3D
## Fold around the belly before tumbling. Travel is measured in grid cells.
const Model = preload("res://assets/models/baneling/baneling_rig.glb")
const Coat = preload("res://scripts/visuals/baneling_shell.gdshader")
const DEATH_TIME := 1.08
const LENGTH := 1.8952
const ROLL_RADIUS := .34
const CENTER := Vector3(0.,.462,0.)
const FEET := [Vector3(-.678,.011,.537), Vector3(-.744,0,-.409),
	Vector3(.674,.019,.951), Vector3(.744,0,-.410)]

var rig: Skeleton3D
var shell: MeshInstance3D
var _model: Node3D
var _coat := ShaderMaterial.new()
var _bones := {}
var _hips: Array[int] = []
var _knees: Array[int] = []
var _base: Vector3
var _phase: float

func setup(seed_value: int = 0) -> void:
	if rig:
		return
	_model = Model.instantiate()
	add_child(_model)
	_model.scale = Vector3.ONE/LENGTH
	rig = _model.get_node("Skeleton3D")
	shell = rig.get_node("Carapace")
	shell.extra_cull_margin = 1.6
	_phase = fposmod(seed_value*2.399963, TAU)
	var mat := shell.get_active_material(0) as BaseMaterial3D
	_coat.shader = Coat
	_coat.set_shader_parameter("paint", mat.albedo_texture)
	_coat.set_shader_parameter("relief", mat.normal_texture)
	_coat.set_shader_parameter("finish", mat.roughness_texture)
	_coat.set_shader_parameter("phase", _phase)
	shell.material_override = _coat
	for i in rig.get_bone_count():
		_bones[rig.get_bone_name(i)] = i
	_base = rig.get_bone_rest(_bones.Thorax).origin
	for limb in ["LFore","LHind","RFore","RHind"]:
		_hips.append(_bones[limb+"Hip"])
		_knees.append(_bones[limb+"Knee"])
	sample(0,0,0,0)

# Keep only the current signed arc, in cells. When braking, settle along
# the shorter arc while the shell is still closed. A mid-stop restart
# continues from that pose, even across the +/- PI boundary.
static func advance(distance: float, travel: float, previous: float, moving: float) -> float:
	if moving <= .0:
		return .0
	if moving < previous:
		var remaining := smoothstep(.43,1.,moving)
		return distance*remaining/maxf(.00001,smoothstep(.43,1.,previous))
	var arc := distance+travel*smoothstep(.16,.69,moving)
	return wrapf(arc,-PI*ROLL_RADIUS,PI*ROLL_RADIUS)

# Plant while resting, then bring each hook in under its own shoulder.
# Solve in the unrolled thorax frame so the toes stay folded upside-down.
func _fold(i: int, tuck: float, spring: float, brace: float, inverse: Transform3D) -> void:
	var hip := _base + rig.get_bone_rest(_hips[i]).origin
	var upper := rig.get_bone_rest(_knees[i]).origin
	var toe: Vector3 = FEET[i]
	var lower := toe - hip - upper
	var fore := i % 2 == 0
	var s := signf(toe.x)
	var foot := Vector3(toe.x+.075*s*brace,0.,toe.z)
	var bent := Vector3(s*(.235+.022*spring),.106+.025*spring,-.024 if fore else .108)
	var delta := (inverse*foot+_base).lerp(bent,tuck)-hip
	var size := clampf(delta.length(),absf(upper.length()-lower.length())+.001,upper.length()+lower.length()-.001)
	var axis := delta.normalized()
	var rest := (toe-hip).normalized()
	var pole := upper-rest*upper.dot(rest)
	var radial := (pole-axis*axis.dot(pole)).normalized()
	var along := (upper.length_squared()-lower.length_squared()+size*size)/(2.*size)
	var knee := axis*along+radial*sqrt(maxf(0.,upper.length_squared()-along*along))
	var q := Quaternion(upper.normalized(),knee.normalized())
	var r := Quaternion(lower.normalized(),(axis*size-knee).normalized())
	rig.set_bone_pose_rotation(_hips[i],q)
	rig.set_bone_pose_rotation(_knees[i],q.inverse()*r)

func _turn(joint: int, pitch: float, yaw: float, roll: float) -> void:
	rig.set_bone_pose_rotation(joint, Quaternion.from_euler(Vector3(pitch,yaw,roll)))

# attack_age counts up to contact at zero. An interrupted charge can ease
# back into rolling. Only the death clock can actually fracture the model.
func sample(time: float, heading: float, distance: float, moving: float,
		attack_age: float = INF, death_age: float = INF, turn: float = 0., _side: int = 0) -> void:
	var age := death_age if is_finite(death_age) and death_age >= 0. else -1.
	shell.visible = age < DEATH_TIME
	if not shell.visible:
		return
	time -= maxf(.0, age)
	var pressure := smoothstep(-.20,.0,attack_age) if is_finite(attack_age) else .0
	var swell := pressure+(1.-pressure)*smoothstep(.0,.05,age)
	var curl := smoothstep(.08,.86,moving)
	var tucked := smoothstep(.0,.69,moving)
	var angle := distance/ROLL_RADIUS if moving > .0 else .0
	var press := cos(angle)*curl
	var inhale := sin(4.5*time+_phase)
	var heave := sin(4.5*time+_phase-.64)
	var twitch := smoothstep(.49,.95,sin(time*3.3+_phase))*sin(time*16.+_phase)
	var pitch := .026*inhale+.113*pressure
	var lean := .019*heave+.135*turn
	var rest := _base+Vector3(-.04*turn,.017*inhale-.021*pressure,.11*pressure)
	var torso := Transform3D(Basis.from_euler(Vector3(pitch,0.,lean)),rest)
	# Positive local X pitch sends the top of the shell forward (+Z).
	var tilt := Basis.from_euler(Vector3(pitch*(1.-curl),0.,lerpf(lean,.19*turn,curl)))
	var ball := tilt*Basis(Vector3.RIGHT,angle)
	var height := LENGTH*ROLL_RADIUS+.012*cos(3.*angle)+.055*swell
	var root := Vector3(0.,height,0.)+ball*(_base-CENTER)
	_model.rotation.y = PI*.5-heading
	rig.set_bone_pose_position(_bones.Thorax,rest.lerp(root,curl))
	rig.set_bone_pose_rotation(_bones.Thorax,ball.get_rotation_quaternion())
	var inverse := torso.inverse()
	for i in 4:
		var fold := smoothstep(.10,.73,moving) if i%2==0 else smoothstep(.22,.85,moving)
		_fold(i,fold,press,pressure,inverse)
	var neck: int = _bones.Head
	rig.set_bone_pose_position(neck,rig.get_bone_rest(neck).origin+Vector3(0.,.026,-.127)*tucked)
	_turn(neck, lerpf(-.06*inhale+.085*pressure,1.38,tucked),
		(-.21*turn+.117*heave)*(1.-tucked),0.)
	var gape := lerpf(.07+.043*heave+.097*twitch+.36*swell,.037,tucked)
	_turn(_bones.LHook, .069*twitch*(1.-tucked)+.58*tucked,-gape,-.085*inhale)
	_turn(_bones.RHook,-.069*twitch*(1.-tucked)+.58*tucked, gape, .085*inhale)
	var sac: int = _bones.Bladder
	rig.set_bone_pose_position(sac,rig.get_bone_rest(sac).origin+Vector3(0.,-.114,.166)*curl)
	_turn(sac,lerpf(.093*heave,-.49,curl),.23*turn*(1.-curl),0.)
	var pulse := .051*heave*(1.-curl)
	rig.set_bone_pose_scale(sac,Vector3(1.+pulse+.43*swell,
		1.+.69*pulse+.245*swell,1.-.54*pulse+.19*swell-.13*curl))
	_coat.set_shader_parameter("roll",Vector3(curl,height,angle))
	_coat.set_shader_parameter("pressure",swell)
	_coat.set_shader_parameter("age",age)
