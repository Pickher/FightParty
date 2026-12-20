extends Node3D
## Cell-space actor. Heading zero points along +X. Attack time zero is the
## release of one native glob. Burrow is a reversible surface-to-soil fraction.
const Model = preload("res://assets/models/roach/roach_rig.glb")
const Shell = preload("res://scripts/visuals/roach_shell.gdshader")
const DEATH_TIME := 1.32
const BURROW_TIME := .80
const LENGTH := 1.90
const FLOOR := -.678
const STRIDE := .664
const STANCE := .48
const FEET := [Vector3(-.623,-.688,.842),Vector3(.485,-.691,.933),
		Vector3(-.780,-.722,.234),Vector3(.759,-.759,.0),
		Vector3(-.544,-.689,-.951),Vector3(.240,-.647,-.518)]
const PHASES := [.00,.50,.56,.06,.105,.605]
const OUTLET := Vector3(.013,-.084,.516)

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
	_phase = fposmod(seed_value*2.399963,TAU)
	_model = Model.instantiate()
	add_child(_model)
	_model.scale = Vector3.ONE/LENGTH
	_model.position.y = -FLOOR/LENGTH
	rig = _model.get_node("Skeleton3D")
	shell = rig.get_node("Carapace")
	shell.extra_cull_margin = 2.15
	var mat := shell.get_active_material(0) as BaseMaterial3D
	_coat.shader = Shell
	_coat.set_shader_parameter("paint",mat.albedo_texture)
	_coat.set_shader_parameter("finish",mat.roughness_texture)
	_coat.set_shader_parameter("relief",mat.normal_texture)
	_coat.set_shader_parameter("phase",_phase)
	_coat.set_shader_parameter("floor_y",FLOOR)
	shell.material_override = _coat
	for i in rig.get_bone_count():
		_bones[rig.get_bone_name(i)] = i
	_base = rig.get_bone_rest(_bones.Thorax).origin
	for limb in ["LFore","RFore","LMid","RMid","LHind","RHind"]:
		_hips.append(_bones[limb+"Hip"])
		_knees.append(_bones[limb+"Knee"])
	sample(0.,0.,0.,0.)


func muzzle() -> Vector3:
	return _model.transform*(rig.get_bone_global_pose(_bones.Head)*OUTLET)


func _rotate(joint: int, pitch: float, yaw: float, roll: float) -> void:
	rig.set_bone_pose_rotation(joint,Quaternion.from_euler(Vector3(pitch,yaw,roll)))


# Two offset tripods sweep backwards at ground speed. Solve each tibia
# against a planted toe, compensating for the rocking upper body.
func _leg(i: int, inverse: Transform3D, cycle: float, run: float, turn: float,
		brace: float, dig: float, burrow: float, tuck: float) -> void:
	var hip := _hips[i]
	var knee := _knees[i]
	var socket := _base + rig.get_bone_rest(hip).origin
	var thigh := rig.get_bone_rest(knee).origin
	var toe: Vector3 = FEET[i]
	var calf := toe-socket-thigh
	var s := signf(toe.x)
	var fore := i < 2
	var d := 1. if fore else (-1. if i >= 4 else .0)
	var t := fposmod(cycle+float(PHASES[i]),1.)
	var swing := clampf((t-STANCE)/(1.-STANCE),0.,1.)
	var lift := pow(sin(PI*swing),2.)*run
	var sweep := (STANCE*.5-t+smoothstep(0.,1.,swing))*run*STRIDE*LENGTH
	var side := .74 if d == 0. else .554
	var p := Vector3(s*(side+.078*lift+.048*brace),FLOOR+.003+.188*lift,.657*d+.042)
	p.z += sweep*(1.-.27*turn*s)+d*.108*brace
	# Forelegs scoop alternately as the rear pair pushes down. Pull the
	# feet under the body as the shell passes through the surface.
	var rake := burrow*TAU*3.1+PI*(i%2)-.74*absf(d-1.)
	p.z += dig*(.319 if fore else .118)*cos(rake)
	p.y += dig*(.225 if fore else .106)*sin(rake)
	p.x += s*.096*dig
	var local := (inverse*p+_base).lerp(Vector3(.19*s,-.42,d*.308),tuck)
	var v := local-socket
	var reach := clampf(v.length(),absf(thigh.length()-calf.length())+.001,thigh.length()+calf.length()-.001)
	var axis := v.normalized()
	var pole := Vector3(.71*s,1.,.68*d)
	var radial := (pole-axis*pole.dot(axis)).normalized()
	var along := (thigh.length_squared()-calf.length_squared()+reach*reach)/(2.*reach)
	var joint := axis*along + radial*sqrt(maxf(0.,thigh.length_squared()-along*along))
	var a := Quaternion(thigh.normalized(),joint.normalized())
	var b := Quaternion(calf.normalized(),(axis*reach-joint).normalized())
	rig.set_bone_pose_rotation(hip,a)
	rig.set_bone_pose_rotation(knee,a.inverse()*b)


static func _pulse(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start,peak,t)*(1.-smoothstep(peak,end,t))


func sample(time: float, heading: float, distance: float, moving: float,
		attack_age: float = INF, death_age: float = INF, turn: float = 0.,
		burrow: float = 0., elevation: float = 0.) -> void:
	var age := death_age if is_finite(death_age) and death_age >= 0. else -1.
	shell.visible = burrow < 1. and age < DEATH_TIME
	if not shell.visible:
		return
	time -= maxf(age,0.)
	var live := 1.-smoothstep(.0,.13,age)
	var run := moving*(1.-smoothstep(.0,.24,burrow))
	var cycle := distance/STRIDE+_phase/TAU
	var sway := sin(cycle*TAU)*run
	var bob := sin(cycle*2.*TAU-.64)*run
	var inhale := sin(time*3.93+_phase)
	var twitch := sin(time*2.34+_phase)*(1.-run)
	var shot := attack_age if age < .0 else INF
	var wind := _pulse(shot,-.22,-.078,.0)
	var cast := _pulse(shot,-.078,.0,.183)
	var recoil := _pulse(shot,.0,.086,.367)
	var gape := _pulse(shot,-.155,-.014,.122)
	var brace := _pulse(shot,-.22,-.043,.316)
	var dig := _pulse(burrow,.0,.28,.744)
	var sink := smoothstep(.184,1.,burrow)
	var tuck := smoothstep(.327,.85,burrow)
	var stroke := sin(burrow*TAU*3.1)*dig
	var pitch := .023*inhale-.053*bob-.245*wind+.108*cast-.115*recoil
	pitch += .426*dig-.093*stroke-.19*elevation
	var roll := .022*twitch+.10*sway+.173*turn-.129*stroke
	var root := _base+Vector3(.045*sway,.014*inhale+.044*bob,.031*bob)
	root += Vector3(.05*stroke,.104*wind-.046*cast-.085*dig-1.71*sink,.19*cast-.106*wind-.108*recoil+.114*dig)
	var torso := Transform3D(Basis.from_euler(Vector3(pitch,.061*sway,roll)),root)
	_model.rotation.y = PI*.5-heading
	rig.set_bone_pose_position(_bones.Thorax,root)
	rig.set_bone_pose_rotation(_bones.Thorax,torso.basis.get_rotation_quaternion())
	var inverse := torso.inverse()
	for i in 6:
		_leg(i,inverse,cycle,run,turn,brace,dig,burrow,tuck)
	_rotate(_bones.Abdomen,-.092*inhale+.046*bob+.204*wind-.163*cast,-.14*sway+.23*turn,.076*twitch)
	_rotate(_bones.Head,-.062*inhale+.046*bob-.268*wind-.153*cast+.19*recoil-.31*elevation+.37*dig,
			(.11*twitch-.062*sway)*(1.-brace)-.27*turn,.073*sway)
	_rotate(_bones.Jaw,.054+.045*inhale+.649*gape+.17*dig,.0,.0)
	var head_growth := .132*wind+.047*inhale+.062*gape
	rig.set_bone_pose_scale(_bones.Head,Vector3(1.+head_growth,1.+head_growth*.58,1.+.22*cast))
	for i in 2:
		var s := -1. if i == 0 else 1.
		var scoop := dig*sin(burrow*3.1*TAU+s*1.57)
		_rotate(_bones.LBlade if i==0 else _bones.RBlade,
				-.54*wind+.32*cast-.155*recoil+.085*inhale-.121*s*sway+1.07*dig+.42*scoop-.42*tuck,
				s*(.384*wind+.141*cast+.13*scoop+.027*twitch),
				-s*(.18*brace+.067*inhale+.114*dig))
	_coat.set_shader_parameter("depth",burrow)
	if gape > 0. or wind > 0.:
		_coat.set_shader_parameter("outlet",rig.get_bone_global_pose(_bones.Head)*(OUTLET-Vector3(.0,.023,.143)))
	_coat.set_shader_parameter("charge",live*(.86*gape+.17*wind))
	_coat.set_shader_parameter("age",age)
