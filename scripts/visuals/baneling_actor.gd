extends Node3D
## Four-legged surface gait. Travel is measured in cells, not elapsed seconds.
const Model = preload("res://assets/models/baneling/baneling_rig.glb")
const Coat = preload("res://scripts/visuals/baneling_shell.gdshader")
const DEATH_TIME := 1.08
const LENGTH := 1.8952
const STRIDE := .68
const FEET := [Vector3(-.678,.011,.537), Vector3(-.744,0,-.409),
	Vector3(.674,.019,.951), Vector3(.744,0,-.410)]
const PHASES := [.0, .56, .5, .06]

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

# Solve the two links back from the claw. The four tips in the scanned
# resting pose aren't mirrored, so each has a separate reach and bend plane.
func _step(i: int, cycle: float, gait: float, turn: float, brace: float, inverse: Transform3D) -> void:
	var hip := _base + rig.get_bone_rest(_hips[i]).origin
	var upper := rig.get_bone_rest(_knees[i]).origin
	var toe: Vector3 = FEET[i]
	var lower := toe - hip - upper
	var fore := i % 2 == 0
	var s := signf(toe.x)
	var t := fposmod(cycle + float(PHASES[i]), 1.)
	var duty := .392
	var recover := clampf((t-duty)/(1.-duty), 0, 1)
	var lift := sin(PI*recover)
	var travel := (.5*duty-t+smoothstep(0,1,recover))*LENGTH*STRIDE
	var target := Vector3(s*(.6+.052*lift),.0,(.577+.067*s) if fore else -.286)
	target.z += travel*(1.+s*.23*turn)
	target.y = (.198 if fore else .156)*lift*lift
	target.x += .046*turn*(1. if fore else -.75)
	target = toe.lerp(target, gait)
	target.y -= toe.y*(1.-gait)
	target.x += .075*s*brace
	var delta := inverse*target + _base-hip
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
# back into walking. Only the death clock can actually fracture the model.
func sample(time: float, heading: float, distance: float, moving: float,
		attack_age: float = INF, death_age: float = INF, turn: float = 0., _side: int = 0) -> void:
	var age := death_age if is_finite(death_age) and death_age >= 0. else -1.
	shell.visible = age < DEATH_TIME
	if not shell.visible:
		return
	time -= maxf(.0, age)
	var pressure := smoothstep(-.20,.0,attack_age) if is_finite(attack_age) else .0
	var swell := pressure+(1.-pressure)*smoothstep(.0,.05,age)
	var gait := clampf(moving,0,1)*(1.-.35*pressure)
	var cycle := distance/STRIDE+_phase/TAU
	var stride := gait*sin(TAU*cycle)
	var bob := gait*sin(TAU*(cycle*2.-.18))
	var inhale := sin(4.5*time+_phase)
	var heave := sin(4.5*time+_phase-.64)
	var twitch := smoothstep(.49,.95,sin(time*3.3+_phase))*sin(time*16.+_phase)
	var pitch := .026*inhale-.056*bob+.113*pressure
	var roll := .019*heave+.082*stride+.135*turn
	var root := _base+Vector3(.04*stride-.04*turn,.017*inhale+.037*bob-.021*pressure,.032*bob+.11*pressure)
	var torso := Transform3D(Basis.from_euler(Vector3(pitch,.081*stride,roll)),root)
	_model.rotation.y = PI*.5-heading
	rig.set_bone_pose_position(_bones.Thorax,root)
	rig.set_bone_pose_rotation(_bones.Thorax,torso.basis.get_rotation_quaternion())
	var inverse := torso.inverse()
	for i in 4:
		_step(i,cycle,gait,turn,pressure,inverse)
	_turn(_bones.Head, -.06*inhale+.032*bob+.085*pressure,
		-.06*stride-.21*turn+.117*heave*(1.-gait),-.039*stride)
	var gape := .07+.043*heave+.097*twitch+.12*gait+.36*swell
	_turn(_bones.LHook, .069*twitch,-gape,-.085*inhale)
	_turn(_bones.RHook,-.069*twitch, gape, .085*inhale)
	_turn(_bones.Bladder, .093*heave-.081*bob,.115*stride+.23*turn,-.074*stride)
	var pulse := .051*heave-.046*bob
	rig.set_bone_pose_scale(_bones.Bladder, Vector3(1.+pulse+.43*swell,
		1.+.69*pulse+.245*swell,1.-.54*pulse+.19*swell))
	_coat.set_shader_parameter("pressure",swell)
	_coat.set_shader_parameter("age",age)
