extends Node3D
## A broken rim of actual stones, fine thrown gravel and a moist, dark scar.
## Progress is independent of speed and has no bearing on targetability.
const GOLDEN := 2.399963
static var _chip: ArrayMesh
static var _floor: PlaneMesh
static var _haze: QuadMesh
var _phase := 0.
var _stones: MultiMesh
var _dust: MultiMesh
var _scar: ShaderMaterial
var _settled := false


func setup(seed_value: int) -> void:
	_phase = fposmod(float(seed_value)*GOLDEN, TAU)
	if not _chip:
		_prepare()
	var ground := MeshInstance3D.new()
	ground.mesh = _floor
	ground.position.y = .005
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scar = _floor.material.duplicate()
	_scar.set_shader_parameter("phase",_phase)
	ground.material_override = _scar
	add_child(ground)
	_stones = _batch(_chip, 81)
	_dust = _batch(_haze, 17)
	hide()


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


static func _prepare() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	var crown := Vector3(.16,1.,.04)
	var base := Vector3(-.17,-.58,-.27)
	for i in 6:
		var a := TAU*i/6.
		var b := TAU*(i+1)/6.
		var p := Vector3(cos(a),.17*sin(2.*a),sin(a))
		var q := Vector3(cos(b),.17*sin(2.*b),sin(b))
		for v in [p,q,crown,q,p,base]:
			tool.add_vertex(v)
	tool.generate_normals()
	_chip = tool.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.
	mat.metallic_specular = .08
	_chip.surface_set_material(0,mat)
	_floor = PlaneMesh.new()
	_floor.size = Vector2(1.5,1.39)
	_floor.material = ShaderMaterial.new()
	_floor.material.shader = Shader.new()
	_floor.material.shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
uniform float depth;
uniform float phase;
void fragment() {
	vec2 xy = UV*2.-1.;
	vec2 p = xy + .041*sin(xy.yx*17.+phase+sin(xy*14.));
	float grit = sin(61.*p.x+sin(p.y*22.))*cos(45.*p.y);
	float rad = length(p)+.026*grit;
	float a = atan(p.y,p.x);
	float spoke = abs(sin(9.*a+.33*sin(rad*14.+phase)+phase));
	float fault = 1.-smoothstep(.0,.093,spoke);
	float open = .35+.21*sin(depth*3.14159);
	float rim = smoothstep(open-.16,open+.055,rad);
	float outside = 1.-smoothstep(.55,.78+.08*grit,rad);
	float cover = smoothstep(.77,1.,depth);
	vec3 soil = mix(vec3(.049,.028,.024),vec3(.245,.187,.173),mix(rim,.93,cover));
	ALBEDO = soil*(.81+.15*grit+.11*cos(37.*rad+phase))*(1.-.73*fault);
	ALPHA = max(outside*(1.-.44*cover),.83*fault*(1.-smoothstep(.61,.94,rad)))*smoothstep(0.,.39,depth);
}"""
	_haze = QuadMesh.new()
	_haze.material = ShaderMaterial.new()
	_haze.material.shader = Shader.new()
	_haze.material.shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
varying float seed;
void vertex() {
	float s=length(MODELVIEW_MATRIX[0].xyz);
	MODELVIEW_MATRIX=mat4(vec4(s,0.,0.,0.),vec4(0.,s,0.,0.),vec4(0.,0.,s,0.),MODELVIEW_MATRIX[3]);
	seed=3.71*float(INSTANCE_ID);
}
void fragment() {
	vec2 p=UV*2.-1.;
	vec2 flow=p+.13*sin(seed+p.yx*6.+sin(p*8.));
	ALBEDO=COLOR.rgb;
	ALPHA=COLOR.a*(1.-smoothstep(.02,.96,length(flow)));
}"""


func sample(time: float, heading: float, burrow: float, emerging: bool = false) -> void:
	visible = burrow > .001
	if not visible:
		_settled = false
		return
	rotation.y = -heading
	# At full depth only the fixed rim remains. The parent still moves and turns it.
	if _settled and burrow == 1.0:
		return
	_settled = burrow == 1.0
	var progress := 1.-burrow if emerging else burrow
	var dig := smoothstep(0.,.39,burrow)
	var closed := smoothstep(.72,1.,burrow)
	_scar.set_shader_parameter("depth",burrow)
	var n := 0
	for i in _stones.instance_count:
		var a := i*GOLDEN+_phase
		var ray := Vector3(cos(a),0,sin(a))
		var tint := Color("17131b").lerp(Color("504138"),.49+.42*sin(16.7*a))
		var p: Vector3
		var spin: float
		var width: float
		if i < 44:
			# The stones close above the carapace and part again on exit.
			var cover := closed if i%2==0 else 0.
			var distance := lerpf(.409+.107*cos(7.81*a),.17+.141*sin(8.1*a),cover)
			p = ray*distance
			p.y = .004+.01*dig+.021*cover
			width = (.053+.029*sin(a*4.7))*dig
			spin = .34+.68*dig+a
		else:
			var u := (progress-.04-.23*(.5+.5*sin(4.35*a)))/(.42+.23*absf(cos(7.8*a)))
			if u <= 0. or u >= 1.:
				continue
			p = ray*(.21+u*(.4+.14*sin(2.3*a)))
			p.y = .027+4.*u*(1.-u)*(.19+.159*sin(3.02*a))
			width = (.028+.017*cos(16.1*a))*sin(PI*u)
			spin = a+u*7.
		var basis := Basis.from_euler(Vector3(spin,a,.39*a) if i >= 44 else Vector3(.35*cos(a),a,.34*sin(a*3.))).scaled_local(Vector3(1.46,.58,.93)*width)
		_stones.set_instance_transform(n,Transform3D(basis,p))
		_stones.set_instance_color(n,tint)
		n += 1
	_stones.visible_instance_count = n
	n = 0
	for i in _dust.instance_count:
		var a := i*GOLDEN+_phase
		var u := (progress-.012*i)/.795
		if u <= 0. or u >= 1.:
			continue
		var p := Vector3(cos(a),.0,sin(a))*(.28+.25*u)
		p.y = .067+.237*u+.045*sin(time*9.5+a)
		var scale_v := Vector3.ONE*(.20+.38*u+.078*sin(7.*a))
		_dust.set_instance_transform(n,Transform3D(Basis.from_scale(scale_v),p))
		_dust.set_instance_color(n,Color(.51,.401,.32,.47*sin(PI*u)))
		n += 1
	_dust.visible_instance_count = n
