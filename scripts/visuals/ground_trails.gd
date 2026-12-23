extends MultiMeshInstance3D
## Short glows and streaks in model space. One draw call per active effect.
static var _orb: SphereMesh
var _used := 0

func setup(capacity: int) -> void:
	if not _orb:
		_orb = SphereMesh.new()
		_orb.radius = 1.
		_orb.height = 2.
		_orb.radial_segments = 10
		_orb.rings = 4
		var light := ShaderMaterial.new()
		light.shader = Shader.new()
		light.shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
varying vec3 radial;
void vertex() {
	vec3 axis = normalize(inverse(mat3(MODELVIEW_MATRIX))[2]);
	radial = VERTEX - axis*dot(VERTEX,axis);
}
void fragment() {
	float r = max(0.,1.-dot(radial,radial));
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a*r*r;
}"""
		_orb.material = light
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _orb
	multimesh.instance_count = capacity
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func begin() -> void:
	_used = 0

func glow(at: Vector3, size: Vector3, color: Color, axis := Basis.IDENTITY) -> void:
	if color.a <= .001 or size.x < .00001 or size.y < .00001 or size.z < .00001:
		return
	multimesh.set_instance_transform(_used, Transform3D(axis.scaled_local(size), at))
	multimesh.set_instance_color(_used, color)
	_used += 1

func streak(a: Vector3, b: Vector3, width: float, color: Color) -> void:
	var span := b-a
	if span.length_squared() < .000001:
		return
	glow((a+b)*.5, Vector3(width,span.length()*.73,width), color, Basis(Quaternion(Vector3.UP,span.normalized())))

func finish() -> void:
	multimesh.visible_instance_count = _used
