extends Node3D
## All trails and fragments follow the death clock, including after a seek.
const Trails := preload("res://scripts/visuals/ground_trails.gd")
const Plume := preload("res://scripts/visuals/assault/siege_fire_plume.gdshader")
const UP := Vector3.UP
const BOUNDS := AABB(Vector3(-4.,-1.,-4.),Vector3(8.,6.,8.))
static var _skin: Shader
static var _grain: Texture2D
static var _quad: QuadMesh
static var _plate: BoxMesh
var _body: MeshInstance3D
var _original: Material
var _charred := ShaderMaterial.new()
var _sparks := Trails.new()
var _plumes: MultiMesh
var _shards: MultiMesh
var _count := 0

static func _build() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = .052
	noise.fractal_octaves = 4
	var image := noise.get_seamless_image(192,192)
	image.generate_mipmaps()
	_grain = ImageTexture.create_from_image(image)
	# UV-locked char and break-up work on the compatibility renderer as well.
	_skin = Shader.new()
	_skin.code = """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D paint : source_color;
uniform sampler2D lamps : source_color, hint_default_black;
uniform sampler2D relief : hint_normal;
uniform sampler2D panels;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform float burn;
uniform float heat;
uniform float dissolve;
void fragment() {
	vec3 base = texture(paint,UV).rgb;
	vec3 orm = texture(panels,UV).rgb;
	float n = texture(grain,UV*3.7).r;
	float soot = texture(grain,UV*16.8).r;
	float edge = .57*n+.43*soot;
	if (edge+.09 < dissolve*1.2) { discard; }
	float front = edge+.13-1.25*burn;
	float ash = 1.-smoothstep(-.075,.069,front);
	float glow = (1.-smoothstep(.0,.065,abs(front)))*smoothstep(.035,.23,burn);
	vec3 coal = (.21+soot)*vec3(.105,.092,.087)+base*.065;
	ALBEDO = mix(base,coal,ash);
	NORMAL_MAP = texture(relief,UV).rgb;
	ROUGHNESS = mix(orm.g,.95,ash);
	METALLIC = mix(orm.b,.045,ash);
	EMISSION = texture(lamps,UV).rgb*(1.-ash)
		+vec3(1.,.152,.013)*(glow*.88+ash*smoothstep(.71,.91,soot)*.69)*heat;
}
"""
	var gas := ShaderMaterial.new()
	gas.shader = Plume
	gas.set_shader_parameter("grain",_grain)
	_quad = QuadMesh.new()
	_quad.material = gas
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("bf9364")
	metal.metallic = .42
	metal.roughness = .49
	_plate = BoxMesh.new()
	_plate.material = metal

func _batch(geometry: Mesh, capacity: int, custom: bool) -> MultiMesh:
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_custom_data = custom
	data.mesh = geometry
	data.instance_count = capacity
	data.visible_instance_count = 0
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = data
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	batch.custom_aabb = BOUNDS
	add_child(batch)
	return data

func setup(mesh: MeshInstance3D) -> void:
	if not _grain: _build()
	_body = mesh
	_original = mesh.material_override
	var base := mesh.get_active_material(0) as StandardMaterial3D
	_charred.shader = _skin
	_charred.set_shader_parameter("paint",base.albedo_texture)
	_charred.set_shader_parameter("lamps",base.emission_texture)
	_charred.set_shader_parameter("relief",base.normal_texture)
	_charred.set_shader_parameter("panels",base.metallic_texture)
	_charred.set_shader_parameter("grain",_grain)
	_plumes = _batch(_quad,22,true)
	_shards = _batch(_plate,5,false)
	add_child(_sparks)
	_sparks.setup(24)
	_sparks.custom_aabb = BOUNDS
	hide()

func clear() -> void:
	_body.material_override = _original
	hide()

func _puff(at: Vector3, width: float, rise: Vector3, t: float, key: int, opacity: float, smoke: bool) -> void:
	if opacity<=.002: return
	var basis_puff := Basis(Vector3.RIGHT*width,rise,Vector3.BACK)
	_plumes.set_instance_transform(_count,Transform3D(basis_puff,at))
	_plumes.set_instance_custom_data(_count,Color(t,key,float(smoke),opacity))
	_count += 1

func _rupture(chest: Transform3D, t: float) -> void:
	# Leave the ejected plating behind when the shoulders start falling.
	var back := (chest*Vector3(-.44,.51,0.)).lerp(Vector3(-.52,1.8,0.),smoothstep(0.,.113,t))
	var hot := 1.-smoothstep(.04,.24,t)
	_sparks.glow(back,Vector3.ONE*.62,Color(1.,.37,.052,hot))
	_sparks.glow(back,Vector3.ONE*.33,Color(1.,.94,.56,hot))
	for j in 5:
		var aim := Vector3(-.77,.64+.37*sin(j*2.7),(j-2)*.56)
		var haze := clampf(t/(.65+.065*j),0.,1.)
		var size := .38+.51*haze
		_puff(back+aim*(.15+.67*haze),size,UP*size,haze,j,.55*sin(PI*haze),true)
		_puff(back+aim*t,.47,UP*.72+aim*.27,t*2.,j,hot,false)
		var v := aim*(1.23+.44*cos(j*1.7))
		var pos := back+v*t-UP*5.8*t*t
		var fall := maxf(0.,t-(v.y+sqrt(v.y*v.y+23.2*back.y))/11.6)
		pos -= v.slide(UP)*fall*.88
		pos.y = maxf(.046+.084*absf(sin(18.*fall))*exp(-8.*fall),pos.y)
		var spin := (t-fall)*(9.+j)+.48*(1.-exp(-7.*fall))
		var tilt := Basis(UP,spin)*Basis(Vector3.RIGHT,spin*1.4)
		var scale_plate := Vector3(.16,.054,.11)*(1.-smoothstep(1.13,1.51,t))
		_shards.set_instance_transform(j,Transform3D(tilt.scaled_local(scale_plate),pos))
	_shards.visible_instance_count = 5
	for j in 18:
		var u := clampf(t/(.28+.019*j),0.,1.)
		var v := Vector3(-.75-1.7*absf(sin(j*3.7)),1.+2.15*cos(j*2.4),3.4*sin(j*2.4))
		var tip := back+v*t-UP*4.9*t*t
		if tip.y>.04:
			_sparks.streak(tip,tip-(v-UP*9.8*t)*.055,.024,Color(1.,.68-.47*u,.08,1.-u*u))

func _fire(pose, t: float, impact: float) -> void:
	_charred.set_shader_parameter("burn",smoothstep(.12,2.06,t))
	_charred.set_shader_parameter("heat",1.-smoothstep(1.83,2.86,t))
	var chest: Transform3D = pose.chest
	var core := chest*Vector3(.0,.44,.0)
	var smoke := smoothstep(.11,.53,t)*(1.-smoothstep(2.42,3.12,t))
	for j in 6:
		var u := fposmod(t*(1.01+.066*j)+j*.618,1.)
		var pos := core+Vector3(-.41*u,.27+u,.29*sin(3.5*t+j*2.4))
		var size := .39+.67*u
		_puff(pos,size,UP*size,u,j,.58*smoke*sin(PI*u),true)
	var flare := smoothstep(-.09,.012,impact)*(1.-smoothstep(.014,.26,impact))
	var strength := (1.-smoothstep(1.52,2.59,t))+.32*flare
	if strength<=.001: return
	for j in 8:
		var side := -1. if j%2==0 else 1.
		var arm := j%2
		var p: Vector3
		if j<2: p = chest*Vector3(.31,.42,side*.23)
		elif j<4: p = chest*Vector3(-.35,.5,side*.33)
		elif j<6: p = pose.upper[arm].origin+UP*.16
		else: p = pose.rail[arm]*Vector3(.31,.1,.0)
		p.y = maxf(.13,p.y)
		var hot := strength*smoothstep(j*.046,.19+j*.046,t)
		var height := (.99 if j<4 else .69)*(.47+.53*hot)*(1.+.16*sin(t*26.+j*3.7))
		var rise := Vector3(-.24+.14*sin(12.*t+j*1.4),1.,.14*sin(t*9.+j))*height
		var width := (.57 if j<4 else .37)*(.44+.56*hot)
		_puff(p,width,rise,t*(1.+.038*j),j,minf(1.,hot),false)
		_sparks.glow(p+rise*.13,Vector3.ONE*width*.82,Color(1.,.23,.021,.47*hot))
		var u := fposmod(t*(1.62+.079*j)+j*.618,1.)
		var drift := rise+Vector3(.24*cos(j*2.4),.12,.32*sin(j*2.4))
		_sparks.streak(p+drift*u,p+drift*(u-.09),.016,Color(1.,.58,.093,hot*sin(u*PI)))

func _dust(t: float) -> void:
	if t<0. or t>.56: return
	for j in 8:
		var u := clampf(t/(.38+.024*j),0.,1.)
		var radial := Vector3.RIGHT.rotated(UP,j*TAU/8.)
		var p := Vector3(-1.27,.074+.17*u,.08)+radial*(.36+.82*(1.-(1.-u)*(1.-u)))
		var size := .43+.54*u
		_puff(p,size,UP*size,u,j+9,.48*(1.-u*u),true)

func sample(pose, age: float, burn: bool) -> void:
	if age<0.:
		clear()
		return
	show()
	var fade := smoothstep(2.65,3.12,age)
	_body.material_override = _charred if burn or fade>0. else _original
	_charred.set_shader_parameter("dissolve",fade)
	if not burn:
		_charred.set_shader_parameter("burn",0.)
		_charred.set_shader_parameter("heat",0.)
	_sparks.begin()
	_count = 0
	_shards.visible_instance_count = 0
	var impact := age-.644-(1.23 if burn else 0.)
	if burn: _fire(pose,age,impact)
	elif age<1.51: _rupture(pose.chest,age)
	_dust(impact)
	_plumes.visible_instance_count = _count
	_sparks.finish()
