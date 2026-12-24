extends Node3D
## Heading zero is +X. Strike ages are relative to contact, in seconds.
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const Model = preload("res://assets/models/ultralisk/ultralisk_rig.glb")
const Shell = preload("res://scripts/visuals/ultralisk_shell.gdshader")
const DEATH_TIME := 1.55
# The mesh includes the blades. Its 3-cell length overhangs the 2.5-cell footprint.
const DISPLAY_LENGTH := 3.0
const SIZE := DISPLAY_LENGTH/1.90
const TIP_REACH := .98 # local forward distance at the centre of a cut
const TIP_OVERLAP := .12 # cells past the target's leading edge
const STRIDE := 1.30
const FLOOR := -.565
const STANCE := .44
const PHASES := [.0,.5,.59,.09]
const FEET := [Vector3(-.28,-.54,.061),Vector3(.28,-.549,-.01),
		Vector3(-.292,-.57,-.684),Vector3(.292,-.573,-.68)]

var rig: Skeleton3D
var shell: MeshInstance3D
var _model: Node3D
var _coat := ShaderMaterial.new()
var _fx := Trails.new()
var _bones := {}
var _hips: Array[int] = []
var _knees: Array[int] = []
var _phase: float
var _base: Vector3


func setup(seed_value: int = 0) -> void:
	if rig:
		return
	_phase = fposmod(seed_value*2.399963,TAU)
	_model = Model.instantiate()
	add_child(_model)
	_model.scale = Vector3.ONE*SIZE
	_model.position.y = -FLOOR*SIZE
	rig = _model.get_node("Skeleton3D")
	shell = rig.get_node("Carapace")
	shell.extra_cull_margin = 1.6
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
	for part in ["LFore","RFore","LHind","RHind"]:
		_hips.append(_bones[part])
		_knees.append(_bones[part+"Knee"])
	_fx.setup(40)
	_model.add_child(_fx)
	sample(0.,0.,0.,0.)


func _dust(origin: Vector3, t: float, force: float, n: int) -> void:
	if t <= .0 or t >= 1. or force < .04:
		return
	for j in n:
		var a := TAU*j/n+_phase+origin.z
		var p := origin+Vector3(cos(a),.21,sin(a))*(.086+.23*t*force)
		var size := (.112+.131*t)*force
		_fx.glow(p,Vector3(size,.46*size,size),Color(.48,.323,.159,.45*(1.-t)))


# Front and rear diagonal pairs strike slightly out of phase. Fit the knee
# around the original bend and keep the armored foot flat through stance.
func _leg(i: int, inverse: Transform3D, cycle: float, run: float, turn: float, brace: float, step_length: float, age: float) -> void:
	var hip := _hips[i]
	var knee := _knees[i]
	var thigh := rig.get_bone_rest(knee).origin
	var socket := _base+rig.get_bone_rest(hip).origin
	var paw: Vector3 = FEET[i]
	var s := signf(paw.x)
	var d := 1. if i < 2 else -1.
	var t := fposmod(cycle+float(PHASES[i]),1.)
	var step := clampf((t-STANCE)/(1.-STANCE),.0,1.)
	var lift := pow(sin(PI*step),2.)*run
	var stroke := STRIDE/SIZE*run*(1.-.22*s*turn)
	var p := Vector3(paw.x+s*(.042*lift+.032*brace),FLOOR+.148*lift,paw.z+.045*d*brace)
	p.z += stroke*(STANCE*.5-t+smoothstep(.0,1.,step))
	# Front feet plant before the cut. Hind legs push, then recover first.
	if step_length > .0 and age > -.23 and age < .32:
		var front := i < 2
		var plant := smoothstep(-.23, -.04, age) if front else smoothstep(-.17, .01, age)
		var recover := smoothstep(.105, .32, age) if front else smoothstep(.065, .26, age)
		var advance := plant - recover
		p.z += step_length * advance * (1. if front else .83)
		p.y += minf(.09, .3 * step_length) * sin(PI * advance)
	_dust(p,t/.36,run,3)
	var relative := inverse*p+_base-socket
	var calf := paw-socket-thigh
	var axis := relative.normalized()
	var pole := Vector3(.32*s,.0,-d)
	var radial := (pole-axis*axis.dot(pole)).normalized()
	var reach := clampf(relative.length(),.133,thigh.length()+calf.length()-.001)
	var along := (thigh.length_squared()-calf.length_squared()+reach*reach)/(2.*reach)
	var joint := axis*along+radial*sqrt(maxf(.0,thigh.length_squared()-along*along))
	var a := Quaternion(thigh.normalized(),joint.normalized())
	var b := Quaternion(calf.normalized(),(axis*reach-joint).normalized())
	rig.set_bone_pose_rotation(hip,a)
	rig.set_bone_pose_rotation(knee,a.inverse()*b)


static func _pulse(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start,peak,t)*(1.-smoothstep(peak,end,t))


# Left and right sweeps lift the far blade clear. For the pincer both
# tips snap inwards on adjacent planes, then relax back into guard.
func _blade(s: float, side: float, t: float) -> Basis:
	var wind := _pulse(t,-.35,-.133,.012)
	var cut := _pulse(t,-.133,.043,.266)
	var lift := _pulse(t,-.24,-.026,.227)
	if side == .0:
		return Basis.from_euler(Vector3(-.223*wind+s*.171*cut,s*(.747*wind-.337*cut),s*.139*lift))
	if side == s:
		return Basis.from_euler(Vector3(-.182*wind+.157*cut,s*(.648*wind-.778*cut),-.276*s*lift))
	return Basis.from_euler(Vector3(-.534*lift,s*(.241*wind+.415*cut),s*.249*lift))


func _trail(joint: int, s: float, side: float, t: float) -> void:
	if t <= -.124 or t >= .168 or (side != .0 and s != side):
		return
	var pivot := rig.get_bone_global_pose(_bones.Neck)*rig.get_bone_rest(joint)
	var tip := Vector3(-.194*s,.228,.821)
	var a := rig.get_bone_global_pose(joint)*tip
	for i in 9:
		var u := t-.012*(i+1)
		if u < -.135:
			break
		var b := pivot*(_blade(s,side,u)*tip)
		var delta := a-b
		if delta.length() > .006:
			var fade := (1.-i/9.)*_pulse(u,-.135,-.022,.071)
			_fx.streak(a+.31*delta,b-.31*delta,.04*fade+.006,
					Color(1.,.48+.33*fade,.13+.31*fade,.79*fade))
		a = b


func sample(time: float, heading: float, distance: float, moving: float,
		attack_age: float = INF, death_age: float = INF, turn: float = 0., variant: int = 0,
		target_edge: float = 0.) -> void:
	var age := death_age if is_finite(death_age) and death_age >= .0 else -1.
	shell.visible = age < DEATH_TIME
	_fx.begin()
	if not shell.visible:
		_fx.finish()
		return
	_model.rotation.y = PI*.5-heading
	var contact := attack_age if age < .0 else INF
	var side := -1. if variant == 0 else (1. if variant == 1 else .0)
	# The existing side cuts cross the centre 49 ms before the old pose's
	# time zero. Match each crossing to the strike without delaying windup.
	var lead := .022 if side == .0 else .049
	# Give the blade a little weight as it passes through the target.
	var t := contact * (1. - .65 * _pulse(contact, -.09, .0, .10)) - lead * _pulse(contact, -.35, .0, .29)
	var step_length := clampf((target_edge + TIP_OVERLAP) / SIZE - TIP_REACH, .0, .53)
	var lunge := step_length * _pulse(contact, -.22, .0, .30)
	var wind := _pulse(t,-.35,-.14,.009)
	var thrust := _pulse(t,-.14,.016,.265)
	var follow := _pulse(t,.0,.091,.269)
	var brace := _pulse(t,-.35,-.056,.264)
	var live := 1.-smoothstep(.0,.098,age)
	var run := moving*(1.-brace)*live
	var cycle := distance/STRIDE+_phase/TAU
	var sway := sin(cycle*TAU)*run
	var bob := -cos((cycle-.098)*2.*TAU)*run
	var inhale := sin(time*3.45+_phase)*live
	var look := sin(time*1.89+_phase)*(1.-run)*(1.-brace)*live
	var twist := side*(.228*wind-.214*thrust-.127*follow)
	var stagger := _pulse(age,.0,.051,.18)
	var root := _base+Vector3(.033*sway,.014*inhale+.034*bob-.037*wind-.026*thrust+.035*stagger,
			-.079*wind+.139*thrust+.024*follow+lunge)
	var torso := Transform3D(Basis.from_euler(Vector3(.022*inhale-.048*bob+.086*thrust-.089*wind,
			.069*sway+twist,.064*sway+.158*turn*live+.091*side*brace)),root)
	rig.set_bone_pose_position(_bones.Thorax,root)
	rig.set_bone_pose_rotation(_bones.Thorax,torso.basis.get_rotation_quaternion())
	var inverse := torso.inverse()
	for i in 4:
		_leg(i,inverse,cycle,run,turn,brace,step_length,contact)
	rig.set_bone_pose_rotation(_bones.Haunch,Quaternion.from_euler(Vector3(-.065*inhale+.089*bob,
			-.103*sway+.19*turn*live,-.054*sway)))
	rig.set_bone_pose_rotation(_bones.Neck,Quaternion.from_euler(Vector3(.034*inhale-.077*wind-.094*follow,
			.064*look-.152*turn*live+twist*.65,.116*side*wind-.14*side*thrust)))
	rig.set_bone_pose_rotation(_bones.Jaw,Quaternion(Vector3.RIGHT,.07+.045*inhale+.42*brace))
	for i in 2:
		var s := -1. if i == 0 else 1.
		var joint: int = _bones.LBlade if i == 0 else _bones.RBlade
		var rest := Vector3(.054*inhale+.079*s*sway-.084*stagger,s*.044*look,.017*s*inhale)
		var blade := Basis.from_euler(rest*(1.-brace))*_blade(s,side,t)
		rig.set_bone_pose_rotation(joint,blade.get_rotation_quaternion())
		_trail(joint,s,side,t)
	_dust(Vector3(.0,FLOOR,TIP_REACH+step_length),contact/.21,1.2,6)
	if age > .0:
		# The burst stays inside the split carapace. Most of its weight
		# reaches the ground together, raising a low cloud around the feet.
		var flash := _pulse(age,.037,.119,.25)
		for i in 3:
			var p := Vector3(.32*(i-1),-.012,-.16+.14*(i%2))
			_fx.glow(p,Vector3(.35,.35,.46),Color(1.,.154,.037,.88*flash))
		for i in 6:
			var a := TAU*i/6.
			_dust(Vector3(.53*sin(a),FLOOR,.71*cos(a)-.082),(age-.262-.021*(i%3))/.41,1.42,5)
	_coat.set_shader_parameter("age",age)
	_coat.set_shader_parameter("slash",_pulse(contact,-.107,.0,.094))
	_fx.finish()
