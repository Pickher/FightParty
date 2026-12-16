extends Node3D
## Origin and +X follow the game's forward line. All distances are in cells.
## Time belongs to the wave, so an ongoing strike can outlive its launcher.
const LINGER := 0.65
const STEP := 0.72
const SPINE_SCALE := 0.35
const CHIPS := 7
const PUFFS := 3

static var _quill: ArrayMesh
static var _split: PlaneMesh
static var _stone: SphereMesh
static var _dust: QuadMesh
var _spines: MultiMesh
var _rifts: MultiMesh
var _grit: MultiMesh
var _smoke: MultiMesh
var _length: float
var _speed: float
var _width: float
var _seed: float
var _groups: int

# The blade slides through the ground tip first. A clip at its local soil
# plane also works in the transparent 3D viewport with no terrain geometry.
const BONE := """
shader_type spatial;
varying float altitude;
varying float heat;
void vertex() {
	float h = VERTEX.y + INSTANCE_CUSTOM.x - 1.;
	float bend = .18 + .91*h;
	VERTEX.x += (.18+.455*h)*h;
	VERTEX.y = h;
	NORMAL.y -= NORMAL.x * bend;
	NORMAL = normalize(NORMAL);
	altitude = h;
	heat = INSTANCE_CUSTOM.y;
}
void fragment() {
	if (altitude < 0.) discard;
	float angle = 6.283185 * UV.x;
	float t = UV.y;
	float groove = cos(angle*7. + 1.75*t + .16*sin(13.*t));
	float fibre = sin(angle*53. + 3.2*sin(t*5. + 2.*angle));
	float growth = sin(t*124. + 5.*groove + 3.*sin(4.*angle+5.*t));
	float seam = t + .029*groove;
	float plate = smoothstep(.036,.081,seam) * (1.-smoothstep(.19,.22,seam));
	vec3 red = mix(vec3(.073,.008,.014),vec3(.58,.034,.039),.55+.42*groove);
	vec3 bronze = mix(vec3(.14,.043,.014),vec3(.65,.33,.14),.54+.28*groove+.15*growth);
	vec3 socket = mix(red,bronze,plate);
	vec3 ivory = mix(vec3(.21,.083,.042),vec3(.88,.68,.43),smoothstep(.28,.78,seam));
	float ridge = pow(max(0.,cos(angle*3.)),8.);
	ivory += vec3(.25,.28,.22)*ridge + vec3(.14,.17,.26)*smoothstep(.74,.98,t);
	float bone = smoothstep(.235,.295,seam);
	vec3 shell = mix(socket,ivory,bone);
	shell *= 1. + .104*groove + .055*fibre + (.061-.036*bone)*growth;
	float light = .32+.68*smoothstep(-.02,.148,altitude);
	ALBEDO = shell * light;
	ROUGHNESS = .27 + .11 * bone;
	SPECULAR = .66;
	EMISSION = light*shell*(.10 + .22*heat) + red * (1.-bone) * (.13+.37*heat);
}
"""

const FISSURE := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
void fragment() {
	vec2 p = UV*2.-1.;
	float phase = COLOR.b*27.;
	float rough = .63*sin(11.*p.x+phase)+.31*sin(31.*p.x+1.)+.21*sin(48.*p.x-phase);
	float z = p.y-.128*rough;
	float end = 1.-smoothstep(.47,.999,abs(p.x));
	float edge = length(p)+.054*sin(21.*p.y+phase)+.06*rough;
	float shadow = 1.-smoothstep(.19,.96,edge);
	float rim = abs(z)-.12*rough;
	float furrow = end*(1.-smoothstep(.105,.27,rim));
	float vein = end*(1.-smoothstep(.015,.09,abs(z)));
	float side = p.x+.24*abs(z)+.06*sin(19.*z+phase);
	float crack = (1.-smoothstep(.008,.05,abs(side)))*(1.-smoothstep(.31,.76,abs(z)));
	vec3 soil = mix(vec3(.007,.002,.003),vec3(.23,.11,.067),end*smoothstep(.12,.26,rim));
	vec3 ember = vec3(.99,.23,.054) * (vein+.52*furrow) * COLOR.r;
	ALBEDO = soil*(1.-crack) + ember;
	ALPHA = COLOR.a*(1.-smoothstep(.73,.98,length(p))) * min(1.,.88*shadow + furrow + crack + .21*end*(1.-smoothstep(.28,.41,rim)));
}
"""

const DUST := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
varying float phase;
void vertex() {
	// A puff keeps its turbulence when older eruptions vacate the batch.
	phase = COLOR.r*31.;
	vec2 extent = vec2(length(MODELVIEW_MATRIX[0].xyz), length(MODELVIEW_MATRIX[1].xyz));
	MODELVIEW_MATRIX = mat4(vec4(extent.x,0.,0.,0.),vec4(0.,extent.y,0.,0.),vec4(0.,0.,1.,0.),MODELVIEW_MATRIX[3]);
}
void fragment() {
	vec2 p = UV*2.-1.;
	vec2 eddy = p+.11*sin(p.yx*9.+phase+.8*sin(p*7.));
	float d = length(eddy);
	float haze = .84 + .09*sin(eddy.x*21.)+.07*sin(eddy.y*15.+phase);
	ALBEDO = COLOR.rgb*(.94-.14*p.y);
	ALPHA = COLOR.a*haze*(1.-smoothstep(.03,.97,d));
}
"""

static func _material(code: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = code
	return material

# Varying ring radii form a tendon, two overlapping collars and a fluted point.
static func _blade() -> ArrayMesh:
	const PROFILE := [Vector2(-.08,.094), Vector2(.04,.147), Vector2(.085,.184),
		Vector2(.123,.168), Vector2(.132,.136), Vector2(.171,.19), Vector2(.227,.201),
		Vector2(.256,.14), Vector2(.344,.153), Vector2(.472,.12), Vector2(.60,.094),
		Vector2(.77,.056), Vector2(.9,.029), Vector2(1.,.0007)]
	const SEGMENTS := 14
	var v := SurfaceTool.new()
	v.begin(Mesh.PRIMITIVE_TRIANGLES)
	v.set_material(_material(BONE))
	for j in PROFILE.size():
		var p: Vector2 = PROFILE[j]
		var slope: Vector2 = PROFILE[mini(j+1,PROFILE.size()-1)] - PROFILE[maxi(j-1,0)]
		for i in SEGMENTS+1:
			var x := float(i)/SEGMENTS
			var a := TAU*x + .18*p.x
			var n := Vector3(cos(a), -slope.y/slope.x, sin(a))
			v.set_uv(Vector2(x,p.x))
			v.set_normal(n.normalized())
			var r := p.y*(1.0 if i%2 else .83)
			v.add_vertex(Vector3(n.x*r, p.x, n.z*r))
			if j > 0 and i > 0:
				var end := j*(SEGMENTS+1)+i
				var start := end-SEGMENTS-2
				for k in [start,start+1,end,end,end-1,start]:
					v.add_index(k)
	return v.commit()

func _batch(mesh: Mesh, custom: bool = false) -> MultiMesh:
	var bank := MultiMesh.new()
	bank.transform_format = MultiMesh.TRANSFORM_3D
	bank.use_colors = not custom
	bank.use_custom_data = custom
	bank.mesh = mesh
	var node := MultiMeshInstance3D.new()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if custom else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.multimesh = bank
	add_child(node)
	return bank

func setup(length: float = 12.0, speed: float = 9.2857, half_width: float = 0.5, seed_value: int = 0) -> void:
	_length = maxf(.001,length)
	_speed = maxf(.001,speed)
	_width = maxf(.01,half_width)
	_seed = fposmod(seed_value*2.399963,TAU)
	_groups = maxi(1,roundi(_length/STEP))
	if not _quill:
		_quill = _blade()
		_split = PlaneMesh.new()
		_split.size = Vector2.ONE
		_split.material = _material(FISSURE)
		_stone = SphereMesh.new()
		_stone.radius = 1.
		_stone.height = 2.
		_stone.radial_segments = 5
		_stone.rings = 2
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = .91
		_stone.material = mat
		_dust = QuadMesh.new()
		_dust.material = _material(DUST)
	if not _spines:
		_spines = _batch(_quill,true)
		_rifts = _batch(_split)
		_grit = _batch(_stone)
		_smoke = _batch(_dust)
	_spines.instance_count = _groups*3
	_rifts.instance_count = _groups
	_grit.instance_count = _groups*CHIPS
	_smoke.instance_count = _groups*PUFFS
	# Keep the complete corridor visible when seeking, including shader bending.
	var bounds := AABB(Vector3(-1.5,-.12,-_width-1.2), Vector3(_length+3.,2.1,2.*_width+2.4))
	for bank in [_spines,_rifts,_grit,_smoke]:
		bank.custom_aabb = bounds
	hide()

func duration() -> float:
	return _length/_speed + LINGER

func sample(age: float) -> void:
	visible = age >= 0.0 and age < duration()
	if not visible:
		return
	var count := 0
	var cracks := 0
	var chips := 0
	var clouds := 0
	for i in _groups:
		var a := i*2.399963 + _seed
		var distance := (i+.59+.105*sin(a*3.1))*_length/_groups
		var t := age - distance/_speed
		if t < -.047 or t >= LINGER:
			continue
		var p := Vector3(distance,0.,.194*_width*sin(a))
		var pulse := smoothstep(-.046,.005,t)*(1.-smoothstep(.012,.12,t))
		var fade := 1.-smoothstep(.235,LINGER,t)
		var rise := smoothstep(-.047,.022,t)
		var rift := Basis(Vector3.UP,.14*cos(a)).scaled_local(Vector3(1.23,1.,_width*(1.07+.54*rise)))
		_rifts.set_instance_transform(cracks,Transform3D(rift,p+Vector3.UP*.006))
		_rifts.set_instance_color(cracks,Color(.84*pulse,0.,fposmod(a/TAU,1.),fade*rise))
		cracks += 1
		for j in (3 if i%3 == 0 else 2):
			var side := (1. if i%2 else -1.) * (1. if j == 1 else -1.)
			var lateral := j > 0
			var dt := t - (.017*j if lateral else 0.)
			var ext := smoothstep(-.017,.048,dt)*(1.-smoothstep(.115,.317,dt))
			if ext < .001:
				continue
			var mass := 1.0 + .19*cos(a*1.57) + .08*sin(a*4.31)
			var size := SPINE_SCALE*mass*(.44+.09*sin(a+j) if lateral else 1.)
			var origin := p
			if lateral:
				origin += Vector3(-.105+.047*cos(a+j),0.,_width*.42*side)
			var turn := .31*sin(a*1.79) - (side*1.04 if lateral else 0.)
			var basis := Basis(Vector3.UP,turn).scaled_local(Vector3(.92,1.27,1.12)*size)
			_spines.set_instance_transform(count,Transform3D(basis,origin))
			_spines.set_instance_custom_data(count,Color(ext,pulse,0.,1.))
			count += 1
		for j in CHIPS:
			var b := a+j*2.399963
			var u := (t+.011-.023*sin(b*5.))/(.227+.09*cos(b*3.2))
			if u < 0. or u >= 1.:
				continue
			var ray := Vector3(cos(b),0.,sin(b))
			var at := p+ray*(.097+u*(.56+.25*cos(3.5*b)))
			at.y = .013+4.*u*(1.-u)*(.28+.22*cos(b*3.2))
			var size := (.039+.021*sin(3.84*b)) * (1.-smoothstep(.72,1.,u))
			var spin := Basis.from_euler(Vector3(b,8.*u,b+9.*u)).scaled_local(Vector3(1.4,.77,.87)*size)
			_grit.set_instance_transform(chips,Transform3D(spin,at))
			_grit.set_instance_color(chips,Color("42291d").lerp(Color("926245"),.5+.44*sin(b)))
			chips += 1
		for j in PUFFS:
			var b := a+j*2.399963
			var u := (t-.022*j)/(.44+.071*sin(b*4.))
			if u < 0. or u >= 1.:
				continue
			var at := p+Vector3(cos(b)*.48,0.,sin(b))*(.12+.42*(1.-pow(1.-u,3.)))
			at.y = .064+.185*u
			var size := .32+.53*u
			var tint := Color("836153").lerp(Color("d8ac84"),.47+.41*cos(b))
			tint.a = .86*smoothstep(0.,.082,u)*(1.-smoothstep(.16,1.,u))
			_smoke.set_instance_transform(clouds,Transform3D(Basis.from_scale(Vector3(1.25,.89,1.)*size),at))
			_smoke.set_instance_color(clouds,tint)
			clouds += 1
	_spines.visible_instance_count = count
	_rifts.visible_instance_count = cracks
	_grit.visible_instance_count = chips
	_smoke.visible_instance_count = clouds
