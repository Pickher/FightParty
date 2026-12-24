extends Node3D
## Sampled in seconds. Ports include the bank, yaw and heave, in parent axes.
const Model = preload("res://assets/models/mothership/mothership_rig.glb")
const Hull = preload("res://scripts/visuals/mothership_hull.gdshader")
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const DEATH_TIME := 1.85
const SIZE := 3.5 / 2.17
const CENTER := Vector3(-.01, 0., -.135)
const CROWN := CENTER + Vector3.UP * .298
const VENT := CENTER + Vector3.DOWN * .249
# Cycle around the three decks before firing the other member of each pair.
const PORTS := [
	Vector3(-.249,.136,.343), Vector3(-.276,.133,-.565), Vector3(.49,.136,-.162),
	Vector3(.219,.136,.343), Vector3(-.511,.136,-.162), Vector3(.257,.133,-.565)
]
const ICE := Color(.19,.69,1.)
const WHITE := Color(.82,.97,1.)
const GOLD := Color(1.,.54,.09)

var _model: Node3D
var _skeleton: Skeleton3D
var _discs: Array[int] = []
var _skin := ShaderMaterial.new()
var _fx := Trails.new()
var _phase: float


func setup(id: int = 0) -> void:
	if _model:
		return
	_phase = fposmod(id * 2.399963, TAU)
	_model = Model.instantiate()
	add_child(_model)
	_skeleton = _model.get_node("Skeleton3D")
	for i in 4:
		_discs.append(_skeleton.find_bone("Disc%d" % (i + 1)))
	var shell: MeshInstance3D = _skeleton.get_node("Carapace")
	shell.extra_cull_margin = 2.8
	var pbr := shell.get_active_material(0) as BaseMaterial3D
	_skin.shader = Hull
	_skin.set_shader_parameter("paint", pbr.albedo_texture)
	_skin.set_shader_parameter("finish", pbr.roughness_texture)
	_skin.set_shader_parameter("relief", pbr.normal_texture)
	shell.material_override = _skin
	_fx.setup(128)
	_model.add_child(_fx)
	sample(0., 0., 0., 0.)


func beam_port(index: int) -> Vector3:
	var a := index * PI * .5
	return _model.transform * (VENT + Vector3(cos(a), 0., sin(a)) * .012)


func salvo_port(index: int) -> Vector3:
	return _model.transform * (PORTS[posmod(index, PORTS.size())] as Vector3)


func _radius(angle: float, inner: bool) -> float:
	# Match the three-point hull. Allow a full disc radius at each tip.
	return .619 if inner else 1.095-.14*sin(3.*angle)


func _orbit(clock: float, moving: float, death: float) -> void:
	# The three large plates escort the wingtips. The smallest scanner
	# counter-rotates on a higher track, clear of the rising gold arches.
	var t := maxf(0., death - .35)
	var contract := .088 * smoothstep(.05, .35, death)
	for i in 4:
		var inner := i == 3
		var rate := -1.12 if inner else .52
		var a := (clock-t)*rate + TAU*i/3. + .32
		var radial := Vector3(cos(a),0.,sin(a))
		var tangent := Vector3(-radial.z,0.,radial.x)
		var lift := (.353 if inner else .112) + .04*sin(2.8*(clock-t)+i*1.5)
		var radius := _radius(a,inner) - contract
		var hub := CENTER + radial*radius + Vector3.UP*lift
		hub += t*(radial*(.64+.12*i) + tangent*radius*rate)
		hub.y += t*(.75-.17*i) - 1.85*t*t
		var axis := Quaternion(radial, .16*sin(clock*2.+i) + t*(2.8+i))
		axis *= Quaternion(Vector3.UP, clock*rate*2.)
		_skeleton.set_bone_pose_position(_discs[i],hub)
		_skeleton.set_bone_pose_rotation(_discs[i],axis)
		var light := hub + Vector3.UP*.027
		var power := 1.-smoothstep(.05,.35,death)
		if power > .0:
			_fx.glow(light,Vector3.ONE*.063,Color(ICE,.57*power))
			# Trace a short curved path behind each satellite.
			var start := light
			for j in 6:
				var fade := 1.-float(j)/6.
				var b := a - signf(rate)*(.061+.028*moving)*(j+1)
				var path := _radius(b,inner) - contract
				var end := CENTER + Vector3(cos(b)*path,lift+.027,sin(b)*path)
				_fx.streak(start,end,.011+.009*fade,Color(ICE,.57*power*fade))
				start = end


func _reactor(clock: float, pulse: float, fire: float, salvo_age: float, index: int, death: float) -> void:
	var active := 1.-smoothstep(.13, .37, death)
	if active <= .0:
		return
	var width := .166 + .055*pulse + .06*fire
	_fx.glow(CROWN, Vector3.ONE*width, Color(ICE, active*(.58+.36*pulse)))
	_fx.glow(CROWN, Vector3.ONE*.078, Color(WHITE, active*(.39+.6*fire)))
	_fx.glow(VENT, Vector3.ONE*(.13+.19*fire), Color(ICE,active*(.5+.49*fire)))
	_fx.glow(VENT, Vector3.ONE*.123, Color(WHITE, active*fire))
	_fx.streak(VENT+Vector3.UP*.08, VENT-Vector3.UP*.135, .041, Color(WHITE,active*fire))
	for i in 6:
		var point: Vector3 = PORTS[i]
		var flash := 0.
		if i == posmod(index,6) and salvo_age >= .0:
			flash = 1.-smoothstep(.012,.10,salvo_age)
		var power := .23 + .15*sin(clock*3.+i) + .2*pulse
		var color := ICE.lerp(GOLD, smoothstep(.0,.14,flash))
		_fx.glow(point, Vector3.ONE*(.074+.089*flash), Color(color,active*(power+.7*flash)))
		if flash > .0:
			_fx.glow(point, Vector3.ONE*.071, Color(1.,.9,.6,active*flash))
			_fx.streak(point, point + Vector3.UP*.16, .036, Color(GOLD,active*flash))


func _collapse(age: float) -> void:
	# Infall converges on the axial crystal before its light punches out
	# between the decks. The last hot shards follow separate ballistic arcs.
	var t := smoothstep(.0,.36,age)
	var center := CENTER + Vector3.UP*.21
	if age < .37:
		for i in 15:
			var a := TAU*i/15. + .38*t
			var dir := Vector3(cos(a),.195*sin(i*1.8),sin(a))
			var head := center + dir*(1.-t)*(.9+.21*sin(i*7.))
			_fx.streak(head,head + dir*(.21-.15*t),.021,Color(ICE,sin(PI*t)))
		_fx.glow(center,Vector3.ONE*(.32-.22*t),Color(WHITE,t))
	var blast := maxf(0., age-.35)
	if blast <= .0:
		return
	var flash := 1.-smoothstep(.019,.29,blast)
	_fx.glow(center,Vector3.ONE*(.2+3.6*blast),Color(WHITE,.68*flash))
	_fx.glow(center,Vector3.ONE*(.5+3.8*blast),Color(ICE,.48*flash))
	if blast < .57:
		var radius := .24 + 1.3*(1.-exp(-5.*blast))
		for i in 40:
			var a := TAU*i/40.
			var start := center+Vector3(cos(a),.0,sin(a))*radius
			var end := center+Vector3(cos(a+.19),.0,sin(a+.19))*radius
			_fx.streak(start,end,.042,Color(ICE,.8*(1.-smoothstep(.03,.54,blast))))
	for i in 34:
		var a := i*2.39996+_phase
		var seed := fposmod(.6734*i,1.)
		var velocity := Vector3(cos(a),.39*sin(4.3*i)+.22,sin(a))*(1.23+seed*1.35)
		var head := center+velocity*blast-Vector3.UP*1.88*blast*blast
		var tail := head-(velocity-Vector3.UP*3.76*blast)*.072
		var color := ICE.lerp(GOLD,smoothstep(.07,.39,blast+seed*.17))
		_fx.streak(tail,head,.017+.016*seed,Color(color,1.-smoothstep(.17,.71+.59*seed,blast)))


func sample(time: float, heading: float, moving: float, turn: float, beam_age: float = INF,
		salvo_age: float = INF, salvo_index: int = 0, death_age: float = INF) -> void:
	var age := death_age if is_finite(death_age) else -1.
	_model.visible = age < DEATH_TIME
	if not _model.visible:
		return
	var clock := time + _phase
	var pulse := pow(.5+.5*sin(2.1*clock),3.)
	var fire := 1.-smoothstep(.019,.151,beam_age) if beam_age >= .0 else .0
	var drive := clampf(moving,.0,1.)
	var bank := clampf(turn,-1.,1.)
	var tilt := .025*sin(1.5*clock)-.096*drive
	var roll := .024*cos(1.21*clock)+.233*bank
	var lift := .056*sin(2.06*clock)+.055*drive
	if age >= .0:
		tilt -= .15*smoothstep(.21,1.2,age)
		roll += .21*smoothstep(.07,.89,age)
		lift += .069*sin(age*37.)*(1.-smoothstep(.19,.51,age))
	# +Z is the single prow in the scan. Bank about the direction of travel.
	var frame := Basis(Vector3.UP, -heading)*Basis(Vector3.RIGHT, roll)*Basis(Vector3.BACK, tilt)
	frame *= Basis(Vector3.UP, PI*.5+.045*sin(.84*clock))
	frame = frame.scaled(Vector3.ONE*SIZE)
	_model.transform = Transform3D(frame, Vector3.UP*lift-frame*CENTER)
	_skin.set_shader_parameter("age",age)
	_skin.set_shader_parameter("clock",clock)
	_skin.set_shader_parameter("pulse",pulse)
	_skin.set_shader_parameter("charge",fire)
	_fx.begin()
	_orbit(clock,drive,age)
	_reactor(clock,pulse,fire,salvo_age,salvo_index,age)
	if age >= .0:
		_collapse(age)
	_fx.finish()
