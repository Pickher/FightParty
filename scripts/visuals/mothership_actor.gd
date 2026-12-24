extends Node3D
## World clock drives the hull independently of the travel vector and its targets.
## Emitter positions include the axial spin, in parent axes.
const Model = preload("res://assets/models/mothership/mothership_rig.glb")
const Hull = preload("res://scripts/visuals/mothership_hull.gdshader")
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const DEATH_TIME := 1.85
const SPIN := TAU / 24.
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

# One shared surface for the mirrored focusing lenses above and below the
# crystal. Keeping the symbols on the lens planes preserves foreshortening.
const LENS := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform float clock;
uniform float strength;
uniform float flash;

float line(float distance, float width, float aa) {
	return 1.-smoothstep(width-aa,width+aa,abs(distance));
}

void fragment() {
	vec2 p = (UV-.5)*2.;
	float r = length(p);
	float a = atan(p.y,p.x);
	float aa = max(.004,fwidth(r)*.79);
	float alignment = a + 1.73*clock;
	float band = smoothstep(-.42,-.12,cos(6.*alignment));
	float arc = line(r-.584,.014,aa)*band;
	float trim = line(r-.545,.007,aa)*band;
	float inner = line(r-.393,.018,aa)*smoothstep(-.5,.06,sin(3.*a-7.*clock));
	float collar = line(r-.748,.008,aa)*smoothstep(.0,.22,cos(6.*a-7.*clock));
	float t = fract((a-1.17*clock)*.9549297+.5)-.5;
	float d = abs(t)*.8;
	float facet = line(d+abs(r-.755)*.65-.057,.015,aa);
	float dart = line(r-.83+d,.012,aa)*(1.-smoothstep(.0,.105,d));
	float pin = line(r-.636,.024,aa)*line(d,.014,aa);
	float haze = .27*exp(-abs(r-.57)*11.) + flash*.24*exp(-abs(r-.41)*6.);
	float intensity = haze + .84*arc + .45*trim + .81*inner + .5*collar + facet + dart + pin;
	ALBEDO = mix(vec3(.025,.28,1.),vec3(.33,.98,1.),clamp(intensity*1.2,0.,1.));
	ALPHA = clamp(intensity*strength,0.,1.);
}"""

static var _lens_mesh: PlaneMesh
var _lens_shader := ShaderMaterial.new()
var _lenses: Array[MeshInstance3D] = []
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
	if not _lens_mesh:
		_lens_mesh = PlaneMesh.new()
		_lens_mesh.size = Vector2(2.,2.)
		var shader := Shader.new()
		shader.code = LENS
		_lens_mesh.material = ShaderMaterial.new()
		_lens_mesh.material.shader = shader
	_lens_shader.shader = _lens_mesh.material.shader
	for i in 2:
		var lens := MeshInstance3D.new()
		lens.mesh = _lens_mesh
		lens.material_override = _lens_shader
		lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_model.add_child(lens)
		_lenses.append(lens)
	_fx.setup(192)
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


func _orbit(clock: float, death: float) -> void:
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
				var b := a - signf(rate)*(.077)*(j+1)
				var path := _radius(b,inner) - contract
				var end := CENTER + Vector3(cos(b)*path,lift+.027,sin(b)*path)
				_fx.streak(start,end,.011+.009*fade,Color(ICE,.57*power*fade))
				start = end


func _focus(clock: float, pulse: float, age: float, active: float) -> void:
	# The first strike draws motes in from the deck edges. Between successive
	# strikes the aperture stays open and only the combs pulse.
	var charge := smoothstep(-.267,-.014,age)*(1.-smoothstep(.004,.105,age))
	var flash := 1.-smoothstep(.007,.112,age) if age >= .0 else .0
	var power := smoothstep(-.267,-.055,age)*(1.-smoothstep(.162,.34,age))*active
	_skin.set_shader_parameter("charge",(.42*charge+.66*flash+.24*power)*active)
	_fx.glow(CROWN,Vector3.ONE*(.14+.045*pulse+.077*flash),Color(ICE,active*(.42+.23*pulse)))
	_fx.glow(CROWN,Vector3.ONE*.063,Color(WHITE,active*(.41+.45*flash)))
	_fx.glow(VENT,Vector3.ONE*(.13+.19*flash),Color(ICE,active*(.5+.49*flash)))
	_fx.glow(VENT,Vector3.ONE*.116,Color(WHITE,active*flash))
	_fx.streak(VENT+Vector3.UP*.08,VENT-Vector3.UP*.135,.041,Color(WHITE,active*flash))
	for lens in _lenses:
		lens.visible = power > .003
	if power <= .003:
		return
	var radius := .49+.141*charge+.088*(1.-flash)
	_lens_shader.set_shader_parameter("strength",power*(.69+.27*flash))
	_lens_shader.set_shader_parameter("flash",flash)
	_lens_shader.set_shader_parameter("clock",clock)
	_lenses[0].position = CROWN + Vector3.UP*(.04+.074*power)
	_lenses[0].scale = Vector3.ONE*radius
	_lenses[1].position = VENT - Vector3.UP*(.025+.038*power)
	_lenses[1].scale = Vector3.ONE*radius*1.29
	for i in 18:
		var u := fposmod(clock*3.6+i*.618034,1.)
		var a := i*2.4+1.24*clock+u*.41
		var radial := Vector3(cos(a),.0,sin(a))
		var start := radial*(.09+.71*(1.-u)*(1.-u))
		var tip := CROWN+start+Vector3.UP*(.06+.21*sin(u*PI))
		var fade := sin(u*PI)*power
		_fx.streak(tip,tip+radial*(.11-.079*u),.013,Color(ICE,fade))
		_fx.glow(tip,Vector3.ONE*.019,Color(WHITE,fade))
	for i in 6:
		var a := i*TAU/6.+1.17*clock
		var radial := Vector3(cos(a),0.,sin(a))
		var tip := _lenses[0].position + radial*(radius*.755)
		_fx.glow(tip,Vector3.ONE*.046,Color(ICE,power))
		_fx.streak(tip,tip+radial*(.085+flash*.22),.016,Color(ICE,flash*active))
	_fx.streak(CROWN,CROWN+Vector3.UP*(.18+flash*.29),.037,Color(ICE,power))


func _cannons(clock: float, pulse: float, age: float, index: int, active: float) -> void:
	for i in 6:
		var point: Vector3 = PORTS[i]
		var n := posmod(i-index,6)
		var flash := .0
		var heat := .0
		if age >= .0 and age < .18:
			if n == 0:
				flash = 1.-smoothstep(.008,.123,age)
			elif n == 1 and index < 11:
				heat = smoothstep(.0,.085,age)*(1.-smoothstep(.10,.18,age))
			elif n == 5 and index > 0:
				flash = .21*(1.-smoothstep(.0,.045,age))
		var power := .20+.1*sin(clock*3.+i)+.15*pulse
		var strength := flash+.77*heat
		var color := ICE.lerp(GOLD,smoothstep(.0,.27,strength))
		_fx.glow(point,Vector3.ONE*(.074+.138*strength),Color(color,active*(power+.75*strength)))
		if strength <= .002:
			continue
		var radial := (point-CENTER)*Vector3(1.,0.,1.)
		var tangent := radial.cross(Vector3.UP).normalized()
		var hub := point+Vector3.UP*(.035+.086*strength)
		var light := active*strength
		_fx.streak(point,hub,.041,Color(GOLD,light))
		_fx.glow(hub,Vector3.ONE*(.06+.088*flash),Color(GOLD,light))
		_fx.glow(hub,Vector3.ONE*.064,Color(1.,.92,.61,light))
		# Amber energy tracks along the ribs before each shot. Two crossing
		# streaks and a shower of sparks pick out the actual discharge port.
		for side in [-1.,1.]:
			var source: Vector3 = CROWN+radial*.39+Vector3.UP*.01+tangent*side*.064
			_fx.streak(source,hub,.015,Color(GOLD,light))
			_fx.streak(hub,hub+tangent*side*(.11+.14*flash),.017,Color(GOLD,light))
		for k in 5:
			var a := k*TAU/5.+clock*3.
			var dir := Vector3(cos(a),.3+.44*sin(4.*k),sin(a))
			var tip := hub+dir*(.052+.198*(1.-flash))
			_fx.streak(tip,tip+dir*.056,.012,Color(GOLD,flash*active))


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


func sample(time: float, _heading: float, _moving: float, _turn: float, beam_age: float = INF,
		salvo_age: float = INF, salvo_index: int = 0, death_age: float = INF) -> void:
	var age := death_age if is_finite(death_age) else -1.
	_model.visible = age < DEATH_TIME
	if not _model.visible:
		return
	var clock := time + _phase
	var pulse := pow(.5+.5*sin(2.1*clock),3.)
	# Rotate about the crystal rather than the source mesh's bounding box.
	# World translation belongs to the parent. Even reverse travel is level.
	var frame := Basis(Vector3.UP,PI*.5-_phase-SPIN*time)
	var lift := .0
	if age >= .0:
		frame *= Basis(Vector3.RIGHT,.21*smoothstep(.07,.89,age))
		frame *= Basis(Vector3.BACK,-.15*smoothstep(.21,1.2,age))
		lift = .069*sin(age*37.)*(1.-smoothstep(.19,.51,age))
	frame = frame.scaled(Vector3.ONE*SIZE)
	_model.transform = Transform3D(frame,Vector3.UP*lift-frame*CENTER)
	_skin.set_shader_parameter("age",age)
	_skin.set_shader_parameter("clock",clock)
	_skin.set_shader_parameter("pulse",pulse)
	_fx.begin()
	_orbit(clock,age)
	var active := 1.-smoothstep(.0,.21,age)
	_focus(clock,pulse,beam_age,active)
	if active > .0:
		_cannons(clock,pulse,salvo_age,salvo_index,active)
	if age >= .0:
		_collapse(age)
	_fx.finish()
