extends Node3D
## Soil, shards and droplets are sampled analytically. One batch per material
## is shared by digging, opening, the ground impulse and both death poses.
const Wave = preload("res://scripts/visuals/piercer_wave.gd")
const GOLD := 2.399963
const SOIL := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
uniform float open;
uniform float heat;
uniform float stain;
uniform float opacity;
float hash(vec2 p){
	return fract(sin(dot(floor(p), vec2(127.13,311.7)))*17351.);
}
float noise(vec2 p){
	vec2 u = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(hash(p),hash(p+vec2(1.,0.)),u.x),
		mix(hash(p+vec2(0.,1.)),hash(p+vec2(1.)),u.x),u.y);
}
void fragment(){
	vec2 p=UV*2.-1.;
	float a=atan(p.y,p.x);
	float d=length(p);
	float grains=noise(p*115.);
	float clumps=noise(p*14.)-.5;
	float edge=d+.111*clumps+.043*sin(11.*a)+.023*noise(p*38.);
	float ray=abs(sin(a*6.+.26*clumps+.19*sin(8.*a)+.044*sin(97.*d)));
	float vein=(1.-smoothstep(.008,.048,ray))*(1.-smoothstep(.33,.68,edge));
	float soil=(1.-smoothstep(.31,.62,edge))*open;
	float hole=(1.-smoothstep(.168,.389,edge+.10*clumps))*open;
	float run=.043*cos(7.*a)+.027*sin(a*23.)+.019*sin(41.*a)+.164*clumps;
	float spill=(1.-smoothstep(.295,.375,edge-run-.066*grains))*stain;
	vec3 surface=mix(vec3(.14,.104,.081),vec3(.027,.014,.013),hole);
	vec3 scar=mix(surface,vec3(.103,.001,.007),spill*(.68+.30*grains));
	ALBEDO=scar*(.67+.73*grains+.71*clumps)*(1.-vein*.84)+vec3(1.,.103,.019)*heat*(vein+hole*.44);
	ALPHA=min(1.,soil+spill+vein*open)*opacity;
}
"""
const CHIP := """
shader_type spatial;
varying vec3 rock;
void vertex() {
	rock=VERTEX;
	VERTEX *= .96+.122*sin(19.*VERTEX.z+6.*VERTEX.y)+.083*sin(18.*VERTEX.x);
}
void fragment() {
	float grit=fract(sin(dot(floor(rock*27.),vec3(95.91,37.97,83.35)))*18411.);
	float beds=.5+.5*sin(17.*rock.y+4.*rock.z+3.*sin(6.*rock.x));
	ALBEDO=COLOR.rgb*(.231+.121*grit+.108*beds);
	ROUGHNESS=.96;
	SPECULAR=.19;
}
"""
static var _rock: SphereMesh
static var _bead: SphereMesh
static var _dust: QuadMesh
static var _disc: PlaneMesh
var _rocks: MultiMesh
var _mist: MultiMesh
var _fluid: MultiMesh
var _soil: ShaderMaterial
var _offset: float
var _settled := false

static func _stone(wet: bool) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 8 if wet else 5
	mesh.rings = 4 if wet else 2
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = .43 if wet else .87
	mat.metallic_specular = .2 if wet else .13
	mesh.material = mat if wet else Wave._material(CHIP)
	return mesh

func _batch(mesh: Mesh, count: int) -> MultiMesh:
	var node := MultiMeshInstance3D.new()
	var bank := MultiMesh.new()
	bank.transform_format = MultiMesh.TRANSFORM_3D
	bank.mesh = mesh
	bank.use_colors = true
	bank.instance_count = count
	bank.custom_aabb = AABB(Vector3(-1.5,0,-1.5), Vector3(3.,1.6,3.))
	node.multimesh = bank
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return bank

func setup(seed_value: int) -> void:
	_offset = fposmod(float(seed_value)*GOLD,TAU)
	if not _rock:
		_rock = _stone(false)
		_bead = _stone(true)
		_dust = QuadMesh.new()
		_dust.material = Wave._material(Wave.DUST)
		_disc = PlaneMesh.new()
		_disc.size = Vector2.ONE*1.76
	_soil = Wave._material(SOIL)
	_soil.render_priority = -6
	var hole := MeshInstance3D.new()
	hole.mesh = _disc
	hole.material_override = _soil
	hole.position.y = .004
	hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(hole)
	_rocks = _batch(_rock, 265)
	_mist = _batch(_dust, 48)
	_fluid = _batch(_bead, 56)

func _add(bank: MultiMesh, pos: Vector3, basis: Basis, color: Color) -> void:
	var index := bank.visible_instance_count
	bank.set_instance_color(index, color)
	bank.set_instance_transform(index, Transform3D(basis,pos))
	bank.visible_instance_count = index+1

func _bank(d: float, kick: float, settle: float) -> void:
	if d < .04 or settle <= 0.0:
		return
	for i in 193:
		var a := i*GOLD+_offset
		var arc := Vector3(cos(a),0.,sin(a))
		var level := smoothstep(.04,.26,d-.076*sin(5.7*a)-.057*cos(a)-.0024*(i%99))*settle
		if level < .003:
			continue
		var r := .248+.042*d+.101*sin(3.2*a)+.053*cos(8.*a)
		var c := arc*(r+.039*kick)
		c.z += .182*(1.-d)
		c.y = (.003+.013*sin(3.1*a))*level+.045*kick*(.59+.41*cos(4.8*a))
		var thick := (.021+.093*pow(.5+.5*sin(3.13*a),2.6))*level
		if i >= 99:
			thick *= .39
			c += arc*(.053+.108*cos(34.*a))
			c.y = .003+.032*kick
		var size := Vector3(1.09,.54+.19*cos(1.7*a),1.32)*thick
		var b := Basis.from_euler(Vector3(.38*sin(a),-a,.51*cos(a*7.23))).scaled_local(size)
		_add(_rocks,c,b,Color("433433").lerp(Color("c9a68d"),.47+.44*sin(13.*a)))

func _scatter(age: float, center: Vector3, scale_factor: float, tint: bool) -> void:
	if age < .0 or age > .8:
		return
	for i in 19:
		var a := i*GOLD+_offset+center.z*6.
		var u := (age-.029*absf(sin(a*2.0)))/(.43+.154*sin(2.7*a))
		if u < 0.0 or u >= 1.0:
			continue
		var side := Vector3(cos(a),0.,sin(a))
		var span := (.49+.22*sin(a*6.3))*scale_factor
		var pos := center+side*(.079+u*span)
		pos.y += 4.*u*(1.-u)*(.29+.19*sin(3.8*a))*scale_factor
		var size := (.043+.027*sin(5.32*a))*(1.-smoothstep(.77,.99,u))*scale_factor
		var b := Basis.from_euler(Vector3(a+u*7.,u*11.,4.*a)).scaled_local(Vector3(1.03,.75,1.32)*size)
		_add(_rocks,pos,b,Color("553726").lerp(Color("cb8d68"),.35+.32*sin(1.57*a)))
	for i in 10:
		var a := i*GOLD+_offset
		var u := (age-.06*absf(cos(a)))/(.642+.117*sin(1.37*a))
		if u < 0.0 or u >= 1.0:
			continue
		var p := center+Vector3(cos(a),0.,sin(a))*(.09+.42*scale_factor*(1.-pow(1.-u,3.)))
		p.y += .023+.15*u
		var col := Color("9a6c50").lerp(Color("c29a7f"),.48+.43*cos(2.*a))
		if tint:
			col = col.lerp(Color("a30831"),.72)
		col.a = .72*smoothstep(0.,.123,u)*(1.-smoothstep(.17,1.,u))
		_add(_mist,p,Basis.from_scale(Vector3(1.29,.91,1.)*(.18+.53*u)*scale_factor),col)

func _rupture(age: float, buried: float) -> void:
	var height := .36-.24*buried
	for i in 48:
		var a := GOLD*i+_offset
		var t := age-.127-.10*absf(sin(a*2.2))
		if t<0.:
			continue
		var ray := Vector3(cos(a),0.,sin(a))
		var speed := .72+.56*sin(7.*a)
		var v := 1.36+.98*cos(2.43*a)
		var duration := (v+sqrt(v*v+18.*height))/9.
		var u := minf(duration,t)
		var pos := ray*(.051+u*speed*1.62)+Vector3(0,height+v*u-4.5*u*u,.02)
		var size := (.026+.016*sin(2.58*a))*(1.-smoothstep(1.24,1.72,t))
		if size < .001:
			continue
		var basis: Basis
		if t >= duration:
			pos.y = .009
			basis = Basis(Vector3.UP,-a).scaled_local(Vector3(2.57,.164,1.52)*size)
		else:
			var velocity := ray*speed*1.62 + Vector3.UP*(v-9.*u)
			basis = Basis(Quaternion(Vector3.UP,velocity.normalized())).scaled_local(Vector3(1.,2.67,1.)*size)
		_add(_fluid,pos,basis,Color("250005").lerp(Color("690612"),.51+.42*sin(a)))
	# Slivers of chitin outlast the spray and settle with one short bounce.
	for i in 13:
		var a := i*GOLD+_offset
		var t := age-.15-.073*absf(sin(a))
		if t < .0 or t >= 1.68:
			continue
		var u := minf(t/(.55+.152*sin(3.7*a)),1.)
		var bounce := clampf((t-.55-.152*sin(3.7*a))/.218,0.,1.)
		var pos := Vector3(cos(a),0,sin(a))*(.081+(.47+.24*sin(4.12*a))*(u+.18*bounce))
		pos.y = .026 + height*(1.-u)+4.*u*(1.-u)*(.41+.21*sin(3.*a))+.39*bounce*(1.-bounce)
		var size := (.056+.021*cos(3.7*a))*(1.-smoothstep(1.15,1.68,t))
		var b := Basis.from_euler(Vector3(a+u*7.,a+u*5.+bounce,a+u*3.)).scaled_local(Vector3(.79,2.74,1.24)*size)
		_add(_rocks,pos,b,Color("6e3731").lerp(Color("f7d4a1"),.59+.34*cos(a)))

func sample(d: float, emerging: bool, shot: float, age: float) -> void:
	visible = (d>0.0 or age>=0.) and age<2.
	if not visible:
		_settled = false
		return
	# No particle or bank transform changes while holding underground.
	var idle := d == 1.0 and not emerging and age < 0. and (shot < -.2 or shot > .8)
	if _settled and idle:
		return
	_settled = idle
	_rocks.visible_instance_count = 0
	_mist.visible_instance_count = 0
	_fluid.visible_instance_count = 0
	var open := smoothstep(.087,.48,d)
	var heat := smoothstep(-.18,-.01,shot)*(1.-smoothstep(.02,.187,shot))
	var kick := smoothstep(-.02,.049,shot)*(1.-smoothstep(.049,.246,shot))
	var stain := smoothstep(.144,.37,age)
	var opacity := 1.-smoothstep(1.31,1.98,age)
	_soil.set_shader_parameter("open",open)
	_soil.set_shader_parameter("stain",stain)
	_soil.set_shader_parameter("opacity",opacity)
	_soil.set_shader_parameter("heat",heat)
	var surge := smoothstep(.10,.22,age)*(1.-smoothstep(.22,.57,age))
	_bank(d,kick+surge,opacity)
	if age >= 0.:
		_rupture(age,d)
		_scatter(age-.153,Vector3.ZERO,1.21,true)
		if d > .46:
			_scatter(age-.186,Vector3.ZERO,1.29,false)
	elif emerging:
		_scatter((1.-d)*.75-.089,Vector3(0,0,-.05),1.22,false)
	elif d < 1.:
		_scatter(d*2.5-.355,Vector3(-.122,0,.258),.69,false)
		_scatter(d*2.5-.811,Vector3(.125,0,.235),.83,false)
		_scatter(d*2.5-1.306,Vector3(0,0,.057),1.,false)
		_scatter(d*2.5-1.924,Vector3(0,0,-.092),.68,false)
	else:
		_scatter(shot,Vector3(.0,.0,.19),.74,false)
