extends Node3D
## Local to the host's feet. +Z is its forward vector in model space.
## The claw and the soil kicked loose by that claw share one phase clock.
const STAGGER := .134
static var _stone: ArrayMesh
static var _puff: QuadMesh
static var _floor: PlaneMesh
var _grit: MultiMesh
var _dust: MultiMesh
var _mark: ShaderMaterial
var _phase: float
var _last := -1.


func setup(phase: float) -> void:
	_phase = phase
	if not _stone:
		_prepare()
	var patch := MeshInstance3D.new()
	patch.mesh = _floor
	patch.position.y = .006
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark = _floor.material.duplicate()
	_mark.set_shader_parameter("phase",phase)
	patch.material_override = _mark
	add_child(patch)
	_grit = _batch(_stone,112)
	_dust = _batch(_puff,16)


func _batch(mesh: Mesh, count: int) -> MultiMesh:
	var holder := MultiMeshInstance3D.new()
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = count
	holder.multimesh = batch
	add_child(holder)
	return batch


static func _prepare() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	for i in 6:
		var a := TAU*i/6.
		var b := TAU*(i+1)/6.
		var p := Vector3(cos(a),.19*sin(2.*a),sin(a))
		var q := Vector3(cos(b),.19*sin(2.*b),sin(b))
		for v in [p,q,Vector3(.24,.95,-.14),q,p,Vector3(-.32,-.74,.27)]:
			tool.add_vertex(v)
	tool.generate_normals()
	_stone = tool.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.
	mat.metallic_specular = .06
	_stone.surface_set_material(0,mat)
	_floor = PlaneMesh.new()
	_floor.size = Vector2(2.56,2.56)
	_floor.subdivide_width = 28
	_floor.subdivide_depth = 28
	_floor.material = ShaderMaterial.new()
	_floor.material.shader = Shader.new()
	_floor.material.shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
uniform float extent;
uniform float phase;
void vertex() {
	// The lip rises with the excavated soil, without covering the cysts.
	vec2 p = (UV*2.-1.+vec2(0.,.036))*vec2(1.,1.14);
	float r = length(p);
	float lip = smoothstep(.255,.49,r)*(1.-smoothstep(.49,.756,r));
	float ridges = .76+.15*cos(15.*atan(p.y,p.x)+phase)+.09*sin(46.*p.y);
	VERTEX.y += extent*lip*ridges*.097;
}
void fragment() {
	vec2 p = UV*2.-1.;
	p.y += .036;
	p.y *= 1.12;
	vec2 q = p+.041*sin(p.yx*21.+phase+1.7*sin(p.xy*18.));
	float detail = sin(93.*q.y+sin(q.x*17.))*cos(q.x*121.);
	float radius = length(q)+.013*detail;
	float spoke = abs(sin(14.*atan(q.y,q.x)+.33*sin(22.*radius+phase)+phase));
	float cracks = 1.-smoothstep(.007,.107,spoke);
	float edge = smoothstep(.24,.47,radius)*(1.-smoothstep(.49,.76,radius));
	vec3 base = mix(vec3(.069,.037,.034),vec3(.267,.178,.135),edge);
	ALBEDO = base*(.82+.22*detail+.15*sin(136.*p.x+76.*p.y))*(1.-.83*cracks);
	ALPHA = extent*max(.96*(1.-smoothstep(.54,.79+.05*detail,radius)),
			.74*cracks*(1.-smoothstep(.67,.94,radius)));
}"""
	_puff = QuadMesh.new()
	_puff.material = ShaderMaterial.new()
	_puff.material.shader = Shader.new()
	_puff.material.shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
varying float phase;
void vertex() {
	float s = length(MODELVIEW_MATRIX[0].xyz);
	MODELVIEW_MATRIX = mat4(vec4(s,0.,0.,0.),vec4(0.,s,0.,0.),vec4(0.,0.,s,0.),MODELVIEW_MATRIX[3]);
	phase = 3.37*float(INSTANCE_ID);
}
void fragment() {
	vec2 p = UV*2.-1.;
	vec2 wind = p+.14*sin(phase+p.yx*6.+sin(p*8.));
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a*(1.-smoothstep(.02,.97,length(wind)));
}"""


func sample(u: float, digging: float, death: float) -> void:
	visible = true
	if _last == u and u == 1. and death < .0:
		return
	_last = u if death < .0 else -1.
	var extent := smoothstep(.11,.72,u)*(1.-smoothstep(.73,1.48,death))
	_mark.set_shader_parameter("extent",extent)
	var n := 0
	# Earth accumulates around the exposed mantle. Keep the center clear.
	if extent > .001:
		for i in 64:
			var a := i*2.399963+_phase
			var r := .663+.119*sin(3.7*a)+.08*cos(5.*a)
			var point := Vector3(cos(a)*r,.007+.054*extent,sin(a)*r*.86-.033)
			var size := (.070+.038*cos(7.1*a))*extent
			var tint := Color("2c1c1a").lerp(Color("665044"),.45+.41*sin(a*8.1))
			var axis := Basis.from_euler(Vector3(.35*cos(a*7.),-a,.42*sin(a*3.)))
			var stone := axis.scaled_local(Vector3(.91,.74,1.54)*size)
			_grit.set_instance_transform(n,Transform3D(stone,point))
			_grit.set_instance_color(n,tint)
			n += 1
	var d := 0
	# Four scoops during the descent, two wider outward bursts on emergence.
	if digging != .0 and death < .0:
		var emerge := digging < .0
		for k in (2 if emerge else 4):
			var side := -1. if k%2 == 0 else 1.
			var wake := (1.-u-.137-.068*k) if emerge else (u-.14-STAGGER*k)
			if wake <= 0. or wake >= .48:
				continue
			for j in 12:
				var a := j*2.399963+k+.5*_phase
				var t := (wake-.051*absf(cos(a)))/(.211+.136*absf(sin(a)))
				if t <= .0 or t >= 1.:
					continue
				var x := .327+t*(.54+.29*sin(a*2.))
				var z := .609+.108*sin(a)-t*(.70+.45*cos(a))
				if emerge:
					z += .36*t
				var p := Vector3(side*x,.019+4.*t*(1.-t)*(.298+.195*sin(a*8.)),z)
				var spin := a+7.*t
				var size := (.039+.021*sin(a*3.))*(1.-smoothstep(.79,1.,t))
				var basis := Basis.from_euler(Vector3(spin,a,.34*a)).scaled_local(Vector3(1.47,.83,1.)*size)
				_grit.set_instance_transform(n,Transform3D(basis,p))
				_grit.set_instance_color(n,Color("3e3029").lerp(Color("927365"),.53+.42*sin(a*5.)))
				n += 1
			for j in 4:
				var t := (wake-.019*j)/.348
				if t <= .0 or t >= 1.:
					continue
				var p := Vector3(side*(.37+.293*t+.074*j),.089+.187*t,.56-.067*j-.57*t)
				var size := Vector3.ONE*(.205+.45*t+.05*cos(j*4.))
				_dust.set_instance_transform(d,Transform3D(Basis.from_scale(size),p))
				_dust.set_instance_color(d,Color(.55,.418,.33,.51*sin(PI*t)))
				d += 1
	_grit.visible_instance_count = n
	_dust.visible_instance_count = d
