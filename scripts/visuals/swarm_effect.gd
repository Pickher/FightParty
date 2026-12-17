extends Node3D
## Render-only, absolute time in seconds. A hop never produces a contact
## splash until the combat event confirms it.
const GOLDEN := 2.399963
const ACID := Color(.34, .86, .025)
const SAP := Color(.38, .032, .105)
const LIME := Color(.94, 1., .18)
static var _droplet: SphereMesh
static var _haze: QuadMesh
static var _shell: ArrayMesh
static var _pool: PlaneMesh
var _film: ShaderMaterial
var _beads: MultiMesh
var _mist: MultiMesh
var _blade: MeshInstance3D
var _acid := false
var _air := false
var _radius := .0
var _phase := .0
var _end := .0
var _flight := .0
var _goal := Vector3.ZERO
var _hop := 0


func setup_burst(kind: String, origin: Vector3, radius: float, seed_value: int) -> void:
	position = origin
	_radius = radius
	_phase = fposmod(seed_value*GOLDEN, TAU)
	_air = kind == "mutalisk_air"
	if _air:
		_end = .59
		_prepare(48, 14)
		return
	_acid = kind == "baneling"
	_end = 1.08 if _acid else (.73 if kind == "mutalisk" else .57)
	_prepare(77 if _acid else 24, 23 if _acid else 5)
	if _acid:
		_acid_film()


func setup_glaive(from: Vector3, to: Vector3, flight_time: float, hop: int, seed_value: int) -> void:
	position = from
	_goal = to
	_flight = maxf(.001, flight_time)
	_hop = hop
	_radius = .255 * pow(.78, hop)
	_phase = fposmod(seed_value*GOLDEN, TAU)
	_end = _flight + .19
	_prepare(21, 5)
	if not _shell:
		_shell = _make_shell()
	_blade = MeshInstance3D.new()
	_blade.mesh = _shell
	_blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_blade)


func duration() -> float:
	return _end


func sample(age: float, goal: Vector3 = Vector3.INF, confirmed: bool = true) -> void:
	visible = age >= 0. and age < _end
	if not visible:
		return
	if _blade:
		if goal.is_finite():
			_goal = goal
		if age < _flight:
			_fly(age)
			return
		_blade.hide()
		if not confirmed:
			hide()
			return
		_impact((age-_flight)/.19)
	elif _air:
		_rupture(age/_end)
	else:
		_splash(age/_end)


func _batch(mesh: Mesh, count: int) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = count
	var draw := MultiMeshInstance3D.new()
	draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	draw.multimesh = batch
	add_child(draw)
	return batch


func _prepare(beads: int, clouds: int) -> void:
	hide()
	if not _droplet:
		_droplet = SphereMesh.new()
		_droplet.radius = 1.
		_droplet.height = 2.
		_droplet.radial_segments = 8
		_droplet.rings = 4
		var wet := ShaderMaterial.new()
		wet.shader = Shader.new()
		wet.shader.code = """
shader_type spatial;
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = .24;
	SPECULAR = .76;
	EMISSION = COLOR.rgb * (.12 + .88 * COLOR.g);
}"""
		_droplet.material = wet
		_haze = QuadMesh.new()
		var gas := ShaderMaterial.new()
		gas.shader = Shader.new()
		gas.shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
varying float phase;
void vertex() {
	phase = float(INSTANCE_ID) * 3.5;
	float s = length(MODELVIEW_MATRIX[0].xyz);
	MODELVIEW_MATRIX = mat4(vec4(s,0.,0.,0.),vec4(0.,s,0.,0.),vec4(0.,0.,s,0.),MODELVIEW_MATRIX[3]);
}
void fragment() {
	vec2 p = UV * 2. - 1.;
	vec2 swirl = p + .13*sin(phase + p.yx*8.4 + sin(4.5*p));
	float d = length(swirl);
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * (1.-smoothstep(.06,.98,d));
}"""
		_haze.material = gas
	_beads = _batch(_droplet, beads)
	_mist = _batch(_haze, clouds)


# Dissolving ground film. Only the impact radius enters the rendering code.
func _acid_film() -> void:
	if not _pool:
		_pool = PlaneMesh.new()
		var mat := ShaderMaterial.new()
		mat.shader = Shader.new()
		mat.shader.code = """
shader_type spatial;
render_mode depth_draw_never, shadows_disabled;
uniform float life;
uniform float phase;
void fragment() {
	vec2 p = UV*2.-1.;
	vec2 flow = p + .052*sin(p.yx*12.+sin(p*8.5+phase)+life*3.);
	float noise = sin(flow.x*18.+phase)*cos(flow.y*19.-life*2.);
	float foam = sin(flow.y*33.+life*2.)*cos(flow.x*25.+phase) + noise*.41;
	float erosion = smoothstep(.34,.99,life);
	float edge = length(flow) + .14*noise + .039*foam + .69*erosion;
	float mask = .74*smoothstep(.0,.24,life) - edge;
	float froth = smoothstep(.79,1.25,foam) + .53*(1.-smoothstep(.0,.09,mask));
	float shine = (1.-erosion)*(.2+.1*noise+.44*froth+.25*(1.-smoothstep(.0,.35,life)));
	vec3 tone = mix(vec3(.028,.113,.006),vec3(.57,.95,.027),shine);
	ALBEDO = tone;
	SPECULAR = .63;
	ROUGHNESS = .33;
	EMISSION = .58*tone;
	ALPHA = .9*smoothstep(.0,.067,mask)*(1.-erosion);
}"""
		_pool.material = mat
	var film := MeshInstance3D.new()
	film.mesh = _pool
	film.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	film.scale = Vector3.ONE*_radius
	film.position.y = .007
	add_child(film)
	_film = _pool.material.duplicate()
	_film.set_shader_parameter("phase", _phase)
	film.material_override = _film


# Twin swept hooks grow around the luminous core. Each section has a dorsal
# and ventral ridge, tapering all the way to the tip.
static func _make_shell() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.,1.]:
		var previous: Array[Vector3] = []
		for i in 10:
			var u := i/9.
			var a: float = side*(2.91*u-.56)
			var radial: Vector3 = Vector3(cos(a),0,sin(a))*side
			var c := radial*(.27+.34*u)
			var w := (.16+.069*sin(u*PI))*(1.-u)
			var ring: Array[Vector3] = [c+radial*w,c+Vector3.UP*w*.91,c-radial*w,c-Vector3.UP*w*.91]
			if i:
				for k in 4:
					var j := (k+1)%4
					tool.set_color(Color("6b2147").lerp(Color("ffda75"),u) if k in [1,2] else LIME)
					for v in [previous[k],previous[j],ring[k],ring[k],previous[j],ring[j]]:
						tool.add_vertex(v)
			previous = ring
	tool.generate_normals()
	var mesh := tool.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0,mat)
	return mesh


func _put(batch: MultiMesh, i: int, at: Vector3, size: Vector3, color: Color, rotation := Basis.IDENTITY) -> void:
	batch.set_instance_transform(i, Transform3D(rotation.scaled_local(size), at))
	batch.set_instance_color(i, color)


func _path(u: float) -> Vector3:
	return (_goal-position)*u + Vector3.UP*(.105 if _hop else .14)*4.*u*(1.-u)


func _fly(age: float) -> void:
	var t := age/_flight
	var p := _path(t)
	_blade.show()
	_blade.transform = Transform3D(Basis(Vector3.RIGHT,.48)*Basis(Vector3.UP,age*49.+_phase),p).scaled_local(Vector3.ONE*_radius)
	var n := 0
	for i in 9:
		var u := t-i*minf(.033,.036/_flight/8.)
		if u < 0.:
			break
		var at := _path(u)
		at.y += .002*i*sin(2.5*i+_phase)
		var f := i/9.
		_put(_beads,n,at,Vector3.ONE*_radius*(.224 if not i else .123*(1.-f)),LIME.lerp(ACID,f))
		n += 1
	_beads.visible_instance_count = n
	_put(_mist,0,p,Vector3.ONE*_radius*1.59,Color(.85,1.,.08,.61))
	_mist.visible_instance_count = 1


func _impact(t: float) -> void:
	var center := _goal-position
	for i in _beads.instance_count:
		var a := _phase + i*GOLDEN
		var ray := Vector3(cos(a),.47+sin(5.6*a),sin(a)).normalized()
		var d := (.67+.36*sin(3.8*a))*_radius
		var p := center + ray*d*sqrt(t) - Vector3.UP*_radius*.83*t*t
		p.y = maxf(.01-position.y,p.y)
		var size := _radius*(1.-t)*(.041+.046*absf(sin(11.*a)))
		_put(_beads,i,p,Vector3(1.,2.9,1.)*size,ACID.lerp(LIME,1.-t),Basis(Quaternion(Vector3.UP,ray)))
	_beads.visible_instance_count = _beads.instance_count
	_put(_mist,0,center,Vector3.ONE*_radius*(1.4+t),Color(1.,.94,.34,.93*(1.-t)))
	_mist.visible_instance_count = 1


func _splash(t: float) -> void:
	var base := ACID if _acid else SAP
	var hot := LIME if _acid else Color(.65,.072,.145)
	var n := 0
	var jets := 21 if _acid else 8
	for i in jets:
		var a := _phase + i*GOLDEN + .12*sin(i*1.73)
		var ray := Vector3(cos(a),0,sin(a))
		var dist := .74+.24*cos(2.53*a)
		var height := .29+.18*sin(5.2*a)
		if _acid:
			height += .087*cos(17.3*a)
		for j in 3:
			var u := t/(.45+.15*sin(a*3.65)+.03*j)
			if _acid:
				u *= 1.28+.17*sin(21.7*a+j)
			var span := 1.-smoothstep(.46+.23*dist,.99,t)
			if span <= 0.:
				continue
			var f := minf(1.,u)
			var fall := smoothstep(.87,1.,f)
			var p := ray*dist*f*(1.-.19*j)
			p.y = .29*(1.-f)+height*4.*f*(1.-f)+.013
			if _acid:
				p += ray.cross(Vector3.UP)*.092*sin(2.53*a+1.7*j)*sqrt(f)
			var v := (ray*dist+Vector3.UP*(4.*height*(1.-2.*f)-.29)).normalized()
			var size := (.038+.022*sin(6.4*a))*(1.-.16*j)*span
			var shape := Vector3(1.,1.+2.84*(1.-f),1.).lerp(Vector3(2.3,.21,1.94),fall)
			var tint := base.lerp(hot,.56*(1.-f)+.18*j).darkened(.43*fall)
			if _acid:
				size *= (.73+.27*cos(9.8*a+j))*(1.-.59*fall)
				tint = tint.darkened(.15+.097*cos(11.4*a+j))
			_put(_beads,n,p*_radius,shape*size*_radius,tint,Basis(Quaternion(Vector3.UP,v)).slerp(Basis.IDENTITY,fall))
			n += 1
	if _acid:
		_film.set_shader_parameter("life",t)
		for i in 14:
			var a := _phase+i*GOLDEN
			var ray := Vector3(cos(a),0,sin(a))
			var grow := smoothstep(.0,.19,t)
			var fade := 1.-smoothstep(.36+.22*cos(a*3.2),.985,t)
			var at := ray*(.35+.18*cos(a*5.))*grow+Vector3.UP*.011
			var lift := fposmod(t*2.+a,1.)
			at.y += .32*lift
			_put(_beads,n,at*_radius,Vector3.ONE*(.033*sin(PI*lift)*fade*grow*_radius),base.lerp(hot,lift))
			n += 1
	_beads.visible_instance_count = n
	for i in _mist.instance_count:
		var a := _phase+i*GOLDEN
		var ray := Vector3(cos(a),0,sin(a))
		var p := ray*(.43+.28*cos(4.*a))*smoothstep(0.,.43,t)
		p.y = .22+.56*t+.17*sin(8.*a+t*3.)
		var opacity := (.62-.31*t)*(1.-smoothstep(.15,.80,t))
		var color := hot.lerp(base,t).lerp(Color(.45,.53,.25),t*.8)
		_put(_mist,i,p*_radius,Vector3.ONE*_radius*(.28+.42*t+.19*sin(a*3.1)),Color(color,opacity))
	_mist.visible_instance_count = _mist.instance_count


# The first pressure pulse stays at the fatal hit position. Two staggered
# rings of fine droplets clear the torso, leaving the wings unobscured.
func _rupture(t: float) -> void:
	var size := _radius
	var n := 0
	for i in _beads.instance_count:
		var strand := i % 3
		var a := _phase + floori(i / 3.)*GOLDEN
		var u := (t-.046*strand) / (.72+.24*sin(6.41*a))
		if u <= 0. or u >= 1.:
			continue
		var velocity := Vector3(cos(a),.27+.64*sin(3.92*a),sin(a))
		velocity *= (1.04+.43*sin(8.1*a))*(1.-.27*strand)
		var drag := 1.-exp(-3.64*u)
		var p := size*(velocity*drag-Vector3.UP*1.55*u*u)
		var dir := (velocity*(3.64-3.64*drag)-Vector3.UP*3.10*u).normalized()
		var r := size*(.035+.016*cos(6.42*a))*(1.-.18*strand)*(1.-smoothstep(.24,1.,u))
		var color := Color(.82,.054,.096).lerp(Color(.22,.014,.13),smoothstep(.0,.34,u))
		_put(_beads,n,p,Vector3(1.,1.4+2.8*exp(-7.*u),1.)*r,color,Basis(Quaternion(Vector3.UP,dir)))
		n += 1
	_beads.visible_instance_count = n
	for i in _mist.instance_count:
		var a := _phase + i*GOLDEN
		var ray := Vector3(cos(a),.62*sin(3.3*a),sin(a))
		var p := ray*size*(.39+.22*sin(6.53*a))*smoothstep(0.,.61,t)
		var color := Color(1.,.367,.073).lerp(Color(.42,.036,.13),smoothstep(.01,.24,t))
		var opacity := .63*(1.-smoothstep(.04,.72,t))
		_put(_mist,i,p,Vector3.ONE*size*(.32+.44*t),Color(color,opacity))
	_mist.visible_instance_count = _mist.instance_count
