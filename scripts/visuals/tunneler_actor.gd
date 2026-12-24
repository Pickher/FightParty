extends Node3D
## Grounded host. Heading 0 faces +X. All ages are seconds from the event.
const Model = preload("res://assets/models/tunneler/tunneler_rig.glb")
const Coat = preload("res://scripts/visuals/tunneler_shell.gdshader")
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const DEATH_TIME := 1.50
const RELEASE := [.15, .20]
const SIZE := 1.35/1.89
const FLOOR := -.595
const STRIDE := .83
const STANCE := .424
const PHASES := [.0, .5, .62, .12]
const FEET := [Vector3(-.26,-.615,.667), Vector3(.23,-.615,.410),
		Vector3(-.457,-.592,-.271), Vector3(.555,-.579,-.381)]

var rig: Skeleton3D
var shell: MeshInstance3D
var _model: Node3D
var _coat := ShaderMaterial.new()
var _fx := Trails.new()
var _bones := {}
var _root: Vector3
var _hips: Array[int] = []
var _knees: Array[int] = []
var _sacs: Array[int] = []
var _phase: float
static var _bead: SphereMesh
var _sap: MultiMesh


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
	shell.extra_cull_margin = 1.4
	var surface := shell.get_active_material(0) as BaseMaterial3D
	_coat.shader = Coat
	_coat.set_shader_parameter("paint",surface.albedo_texture)
	_coat.set_shader_parameter("finish",surface.roughness_texture)
	_coat.set_shader_parameter("relief",surface.normal_texture)
	_coat.set_shader_parameter("floor_y",FLOOR)
	_coat.set_shader_parameter("phase",_phase)
	shell.material_override = _coat
	for i in rig.get_bone_count():
		_bones[rig.get_bone_name(i)] = i
	_root = rig.get_bone_rest(_bones.Thorax).origin
	for part in ["LFore","RFore","LHind","RHind"]:
		_hips.append(_bones[part])
		_knees.append(_bones[part+"Knee"])
	for sac in ["LPort","RPort","LCyst","RCyst","Crown","Tail"]:
		_sacs.append(_bones[sac])
	_fx.setup(24)
	_model.add_child(_fx)
	sample(.0,.0,.0,.0,.0)


static func _pulse(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start,peak,t)*(1.-smoothstep(peak,end,t))


func _mouth(i: int) -> Vector3:
	return rig.get_bone_global_pose(_sacs[i])*Vector3(-.022 if i == 0 else .022,.133,.0)


## Current world-oriented offset from this actor. Call after sample().
func hatch_port(side: int) -> Vector3:
	return _model.transform*_mouth(0 if side < 0 else 1)


# Preserve the bend of each scanned limb. The two large claws follow a
# longer, higher swing than the short hind feet, which pick up a beat later.
func _leg(i: int, inverse: Transform3D, cycle: float, run: float, turn: float, brace: float) -> void:
	var hip := _hips[i]
	var knee := _knees[i]
	var thigh := rig.get_bone_rest(knee).origin
	var socket := rig.get_bone_rest(hip).origin
	var paw: Vector3 = FEET[i]
	var side := signf(paw.x)
	var fore := i < 2
	var t := fposmod(cycle+float(PHASES[i]),1.)
	var step := clampf((t-STANCE)/(1.-STANCE),.0,1.)
	var lift := pow(sin(PI*step),2.)*run
	var p := Vector3(paw.x,FLOOR,paw.z)
	p.x += side*((.091 if fore else .043)*lift+.056*brace)
	p.y += (.168 if fore else .105)*lift
	p.z = lerpf(p.z,.554 if fore else -.325,run)
	p.z += (1.-side*.24*turn)*STRIDE/SIZE*run*(STANCE*.5-t+smoothstep(.0,1.,step))
	p.z += (.062 if fore else -.036)*brace
	var delta := inverse*p-socket
	var shin := paw-_root-socket-thigh
	var axis := delta.normalized()
	var pole := (thigh-thigh.dot(axis)*axis).normalized()
	var reach := clampf(delta.length(),absf(thigh.length()-shin.length())+.002,
			thigh.length()+shin.length()-.002)
	var along := (thigh.length_squared()-shin.length_squared()+reach*reach)/(2.*reach)
	var joint := axis*along+pole*sqrt(maxf(.0,thigh.length_squared()-along*along))
	var upper := Quaternion(thigh.normalized(),joint.normalized())
	var lower := Quaternion(shin.normalized(),(axis*reach-joint).normalized())
	rig.set_bone_pose_rotation(hip,upper)
	rig.set_bone_pose_rotation(knee,upper.inverse()*lower)
	if fore and t < .22:
		var dust := (1.-t/.22)*run
		_fx.glow(p,Vector3(.18,.079,.19),Color(.45,.29,.18,.34*dust))


func _brood(time: float, age: float, death: float) -> void:
	var charge := Vector2.ZERO
	var open := Vector2.ZERO
	for i in _sacs.size():
		var scale_y := 1.+.087*sin(3.8*time+_phase-i*.97)
		var wide := .98+.037*scale_y
		if i < 2:
			var t := age-float(RELEASE[i])
			var swell := _pulse(t,-.15,-.012,.057)
			var empty := _pulse(t,-.014,.066,.487)
			var side := -1. if i == 0 else 1.
			charge[i] = swell
			open[i] = empty
			wide += .45*swell+.19*empty
			scale_y += .83*swell-.83*empty
			rig.set_bone_pose_rotation(_sacs[i],Quaternion(Vector3.BACK,-side*.31*swell))
		else:
			scale_y += .25*_pulse(age,.0,.04+.025*(i%3),.20)-.18*_pulse(age,.17,.24,.61)
		var burst := _pulse(death,.0,.08,.15)
		var drain := smoothstep(.075,.18,death)
		wide *= 1.+.29*burst-.59*drain
		scale_y *= 1.+.67*burst-.87*drain
		rig.set_bone_pose_scale(_sacs[i],Vector3(wide,scale_y,wide))
	_coat.set_shader_parameter("charge",charge)
	_coat.set_shader_parameter("opening",open)
	# Membrane droplets leave the lip of the respective vent with the locust.
	for i in 2:
		var t := age-float(RELEASE[i])
		if t < -.052 or t > .31:
			continue
		var mouth := _mouth(i)
		var side := -1. if i == 0 else 1.
		_fx.glow(mouth,Vector3(.285,.238,.285),Color(1.,.28,.086,.78*_pulse(t,-.052,.0,.115)))
		if t < .0:
			continue
		for j in 8:
			var a := TAU*j/8.+_phase
			var speed := Vector3(side*.85+.6*cos(a),1.21+.49*sin(a*3.),.93*sin(a))
			var p := mouth+Vector3(side*.093,.09,.0)+speed*t+Vector3.DOWN*5.8*t*t
			var tangent := speed+Vector3.DOWN*11.6*t
			_fx.streak(p,p+.042*tangent,.023*(1.-t/.31),Color(1.,.36,.064,.94))


# One lazy batch for wet fragments. A glob flattens where its parabola
# reaches the floor, so a seek to a later frame leaves the same splatter.
func _prepare_sap() -> void:
	if not _bead:
		_bead = SphereMesh.new()
		_bead.radius = 1.
		_bead.height = 2.
		_bead.radial_segments = 8
		_bead.rings = 4
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = .29
		_bead.material = mat
	_sap = MultiMesh.new()
	_sap.transform_format = MultiMesh.TRANSFORM_3D
	_sap.use_colors = true
	_sap.mesh = _bead
	_sap.instance_count = 5*_sacs.size()
	var particles := MultiMeshInstance3D.new()
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.multimesh = _sap
	_model.add_child(particles)


func _rupture(age: float) -> void:
	if not _sap:
		_prepare_sap()
	_sap.visible_instance_count = _sap.instance_count
	var t := age-.071
	var fade := 1.-smoothstep(.89,DEATH_TIME,age)
	var base := _root+rig.get_bone_rest(_bones.Mantle).origin
	for i in _sacs.size():
		var p := base+rig.get_bone_rest(_sacs[i]).origin
		_fx.glow(p,Vector3.ONE*.25,Color(.83,.113,.045,.58*_pulse(t,.0,.04,.17)))
		for j in 5:
			var a := TAU*(i*.39+.2*j)+_phase
			var spray := .96+.78*cos(1.63*j+.69*i)
			var velocity := Vector3(cos(a)*spray,1.42+.91*sin(3.*a),sin(a)*spray)
			var speed := velocity.y
			var impact := (speed+sqrt(speed*speed+31.2*(p.y-FLOOR)))/15.6
			var u := minf(impact,t)
			var at := p+velocity*u+Vector3.DOWN*7.8*u*u
			var radius := .044-.011*spray+.01*cos(2.*a)
			var shape: Basis
			if t < impact:
				var tangent := velocity+Vector3.DOWN*15.6*t
				shape = Basis(Quaternion(Vector3.UP,tangent.normalized()))
				shape = shape.scaled_local(Vector3(1.,1.+.49*tangent.length(),1.)*radius)
			else:
				at.y = FLOOR+.006
				var spread := radius*fade*(1.+(5.65-2.38*spray)*smoothstep(impact,impact+.138,t))
				shape = Basis(Vector3.UP,-a).scaled_local(Vector3(1.6*spread,.015*fade,spread))
			var tint := Color(.38,.014,.043).lerp(Color(.105,.004,.023),smoothstep(.11,.54,t))
			_sap.set_instance_transform(5*i+j,Transform3D(shape,at))
			_sap.set_instance_color(5*i+j,tint)


func sample(time: float, heading: float, distance: float, moving: float, turn: float,
		summon_age: float = INF, death_age: float = INF) -> void:
	var age := death_age if is_finite(death_age) and death_age >= .0 else -1.
	shell.visible = age < DEATH_TIME
	_fx.begin()
	if _sap:
		_sap.visible_instance_count = 0
	if not shell.visible:
		_fx.finish()
		return
	_model.rotation.y = PI*.5-heading
	var t := summon_age if age < .0 else INF
	var brace := _pulse(t,.0,.131,.465)
	var press := _pulse(t,.0,.097,.185)
	var eject := _pulse(t,.089,.174,.336)
	var recoil := _pulse(t,.184,.271,.51)
	var hit := _pulse(age,.0,.073,.21)
	var fall := smoothstep(.066,.309,age)
	var live := 1.-smoothstep(.0,.11,age)
	var run := clampf(moving,.0,1.)*live
	var cycle := distance/STRIDE+_phase/TAU
	var sway := sin(TAU*cycle)*run
	var bob := -cos(2.*TAU*(cycle-.047))*run
	var breathe := sin(3.1*time+_phase)*live
	var look := sin(1.92*time+_phase)*(1.-run)*live
	var lean := clampf(turn,-1.,1.)*live
	var root := _root+Vector3(.032*sway,.013*breathe+.023*bob-.05*press+.03*eject
			-.029*recoil+.024*hit-.064*fall,.026*press-.037*eject)
	var rot := Vector3(-.042*bob+.063*eject+.059*fall,.058*sway,.06*sway+.11*lean)
	var body := Transform3D(Basis.from_euler(rot),root)
	rig.set_bone_pose_position(_bones.Thorax,root)
	rig.set_bone_pose_rotation(_bones.Thorax,body.basis.get_rotation_quaternion())
	var inverse := body.inverse()
	for i in 4:
		_leg(i,inverse,cycle,run,lean,brace+.81*fall)
	rig.set_bone_pose_rotation(_bones.Mantle,Quaternion.from_euler(Vector3(
			.039*breathe+.041*bob-.121*press+.157*eject-.11*recoil-.14*fall,
			-.094*sway+.18*lean,-.109*sway+.072*look+.127*hit)))
	rig.set_bone_pose_rotation(_bones.Head,Quaternion.from_euler(Vector3(
			-.041*breathe+.029*bob-.155*brace+.25*fall,.114*look-.29*lean-.086*sway,.055*look)))
	var gape := .047+.041*breathe+.25*eject+.325*hit
	rig.set_bone_pose_rotation(_bones.LJaw,Quaternion(Vector3.UP,-gape))
	rig.set_bone_pose_rotation(_bones.RJaw,Quaternion(Vector3.UP,gape))
	_brood(time,t,age)
	if age >= .071:
		_rupture(age)
	_coat.set_shader_parameter("age",age)
	_coat.set_shader_parameter("pulse",breathe)
	_fx.finish()
