extends Node3D
## All trails and fragments follow the death clock, including after a seek.
const Trails := preload("res://scripts/visuals/ground_trails.gd")
const Plume := preload("res://scripts/visuals/assault/siege_fire_plume.gdshader")
const UP := Vector3.UP
const BOUNDS := AABB(Vector3(-4.,-1.,-4.),Vector3(8.,6.,8.))
const EtchedSkin := preload("res://scripts/visuals/assault/demolisher_acid.gdshader")
const Residue := preload("res://scripts/visuals/assault/demolisher_residue.gdshader")
const ACID := Color(.56,.98,.045)
static var _bead: SphereMesh
static var _pool: PlaneMesh
static var _grain: Texture2D
static var _quad: QuadMesh
static var _plate: BoxMesh
var _body: MeshInstance3D
var _original: Material
var _etched := ShaderMaterial.new()
var _sparks := Trails.new()
var _plumes: MultiMesh
var _shards: MultiMesh
var _count := 0
var _wet := ShaderMaterial.new()
var _patch: MeshInstance3D
var _drops: MultiMesh
var _used := 0

static func _build() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = .052
	noise.fractal_octaves = 4
	var image := noise.get_seamless_image(192,192)
	image.generate_mipmaps()
	_grain = ImageTexture.create_from_image(image)
	_pool = PlaneMesh.new()
	_pool.size = Vector2(3.92,3.59)
	_bead = SphereMesh.new()
	_bead.radial_segments = 9
	_bead.rings = 4
	_bead.radius = 1.
	_bead.height = 2.
	var bead := StandardMaterial3D.new()
	bead.albedo_color = Color("74c533")
	bead.roughness = .19
	bead.emission_enabled = true
	bead.emission = Color("457d0e")
	_bead.material = bead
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
	_etched.shader = EtchedSkin
	_etched.set_shader_parameter("paint",base.albedo_texture)
	_etched.set_shader_parameter("lamps",base.emission_texture)
	_etched.set_shader_parameter("relief",base.normal_texture)
	_etched.set_shader_parameter("panels",base.metallic_texture)
	_etched.set_shader_parameter("grain",_grain)
	_plumes = _batch(_quad,22,true)
	_shards = _batch(_plate,5,false)
	add_child(_sparks)
	_sparks.setup(42)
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

func _add_acid() -> void:
	_wet.shader = Residue
	_wet.set_shader_parameter("grain",_grain)
	_patch = MeshInstance3D.new()
	_patch.mesh = _pool
	_patch.position = Vector3(.37,.018,.067)
	_patch.material_override = _wet
	_patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_patch)
	_drops = _batch(_bead,48,false)

func _drop(p: Vector3, width: float, height: float) -> void:
	if width<=.002: return
	_drops.set_instance_transform(_used,Transform3D(Basis.from_scale(Vector3(width,height,width)),p))
	_used += 1

func _acid(pose, t: float, fade: float) -> void:
	if not _patch: _add_acid()
	var chest: Transform3D = pose.chest
	var etch := smoothstep(.0,.94,t)*.71+smoothstep(.82,1.92,t)*.29
	var heat := smoothstep(.0,.175,t)*(1.-smoothstep(1.43,2.56,t))
	var impact := smoothstep(1.53,1.69,t)*(1.-smoothstep(1.72,2.,t))
	var pool := .44*smoothstep(.28,1.07,t)+.56*smoothstep(1.28,1.91,t)
	_etched.set_shader_parameter("corrosion",etch)
	_etched.set_shader_parameter("reaction",heat)
	_patch.visible = pool>.02 and fade<1.
	_wet.set_shader_parameter("spread",pool)
	_wet.set_shader_parameter("agitation",heat)
	_wet.set_shader_parameter("age",minf(t,2.6))
	_wet.set_shader_parameter("opacity",1.-fade)
	_used = 0
	# First splash on the chest seal, then separate beads run off the two
	# gauntlets. A second low spray is displaced when the body hits the pool.
	var core := chest*Vector3(.53,.46,.025)
	var splash := smoothstep(.0,.068,t)*(1.-smoothstep(.14,.52,t))
	_sparks.glow(core,Vector3.ONE*.52,Color(ACID,.72*splash))
	for j in 12:
		var a := j*2.4
		var u := t/(.32+.022*j)
		if u<1.:
			var v := Vector3(.7+.25*sin(a),1.13*cos(a)+.76,1.54*sin(a))
			var p := core+v*t-UP*5.4*t*t
			var size := (.017+.028*absf(sin(j*7.)))*sin(PI*u)
			_drop(p,size,size*1.21)
			_sparks.streak(p,p-v*.057,.043,Color(ACID,1.-u))
		if t>1.64 and t<2.16:
			var age := (t-1.64)/.52
			var dir := Vector3(cos(a),0.,sin(a))
			var p := Vector3(.65,.045,.05)+dir*(.45+age*(1.19+.21*sin(a*4.)))
			p.y += (.21+.13*cos(j))*sin(PI*age)
			_drop(p,.051*sin(PI*age),.077*sin(PI*age))
	for j in 16:
		var dt := t-(.07+.016*j+.16*fposmod(j*.618,1.))
		if dt<0.: continue
		var u := fposmod(dt*(1.68+.034*j),1.)
		var s := -1. if j%2==0 else 1.
		var at: Vector3
		if j<6: at = chest*Vector3(.46,.53+.18*sin(j*4.),s*(.28+.19*cos(3.*j)))
		elif j<10: at = chest*Vector3(.21,.553,s*.834)
		else: at = pose.rail[j%2]*Vector3(.58+.24*sin(j),.08,.185*s)
		var pos := at+Vector3(.22*u,.038-1.69*u*u,s*.095*u)
		if pos.y<.035: continue
		var gain := sin(PI*u)*heat
		_drop(pos,.032*gain,(.068+.052*u)*gain)
		_sparks.streak(pos+UP*.104,pos-UP*.094,.056,Color(ACID,.38*gain))
	for j in 9:
		var a := j*2.4
		var u := fposmod(t*1.86+.618*j,1.)
		var pos := Vector3(.37,.022,.06)+Vector3(cos(a),0.,sin(a))*(.87+.28*cos(j))*pool
		var bead := (.043+.014*cos(j*3.))*heat*sin(PI*u)
		_drop(pos,bead,bead*.81)
		var lift := .49+.39*impact+.16*cos(a)
		var mist := pos+Vector3(-.095*u,lift*u,.084*u)
		var steam := sin(PI*u)*heat*pool
		_puff(mist,.31+.42*u,UP*.44,u,j,.68*steam,true)
		_sparks.glow(mist,Vector3(.19,.32,.19),Color(.61,.94,.29,.59*steam))
	_drops.visible_instance_count = _used

func _dust(t: float) -> void:
	if t<0. or t>.56: return
	for j in 8:
		var u := clampf(t/(.38+.024*j),0.,1.)
		var radial := Vector3.RIGHT.rotated(UP,j*TAU/8.)
		var p := Vector3(-1.27,.074+.17*u,.08)+radial*(.36+.82*(1.-(1.-u)*(1.-u)))
		var size := .43+.54*u
		_puff(p,size,UP*size,u,j+9,.48*(1.-u*u),true)

func sample(pose, age: float, corrode: bool) -> void:
	if age<0.:
		clear()
		return
	show()
	var fade := smoothstep(2.65,3.12,age)
	_body.material_override = _etched if corrode or fade>0. else _original
	_etched.set_shader_parameter("dissolve",fade)
	_sparks.begin()
	_count = 0
	_shards.visible_instance_count = 0
	if corrode:
		_acid(pose,age,fade)
	else:
		if _patch:
			_patch.hide()
			_drops.visible_instance_count = 0
		_etched.set_shader_parameter("corrosion",0.)
		_etched.set_shader_parameter("reaction",0.)
		if age<1.51: _rupture(pose.chest,age)
		_dust(age-.644)
	_plumes.visible_instance_count = _count
	_sparks.finish()
