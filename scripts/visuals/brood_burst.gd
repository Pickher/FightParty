extends Node3D
## Local space in map cells. Absolute sampling keeps fast impacts and replays
## independent of frame rate. The two batches share their geometry across hits.
const DURATION := 1.04
const LIGHT_DURATION := 0.36
const GOLDEN_ANGLE := 2.399963
static var _bead: SphereMesh
static var _cloud: QuadMesh
var _sap: MultiMesh
var _dust: MultiMesh
var _heavy := false
var _phase := 0.0

func setup(heavy: bool, seed_value: int) -> void:
	_heavy = heavy
	_phase = fposmod(seed_value * GOLDEN_ANGLE, TAU)
	if not _bead:
		_bead = SphereMesh.new()
		_bead.radius = 1.0
		_bead.height = 2.0
		_bead.radial_segments = 8
		_bead.rings = 4
		_bead.material = _material("""
shader_type spatial;
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = mix(0.54, 0.24, smoothstep(0.1, 0.38, COLOR.r));
	SPECULAR = 0.69;
	EMISSION = COLOR.rgb * smoothstep(0.15, 0.52, COLOR.g) * 0.64;
}""")
		_cloud = QuadMesh.new()
		_cloud.material = _material("""
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
varying float phase;
void vertex() {
	phase = float(INSTANCE_ID) * 1.71;
	vec2 size = vec2(length(MODELVIEW_MATRIX[0].xyz), length(MODELVIEW_MATRIX[1].xyz));
	MODELVIEW_MATRIX = mat4(vec4(size.x,0.,0.,0.),vec4(0.,size.y,0.,0.),vec4(0.,0.,1.,0.),MODELVIEW_MATRIX[3]);
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 eddy = p + .12 * sin(p.yx * 7.4 + phase + sin(p * 5.8));
	float grit = sin(eddy.x * 17.) * cos(eddy.y * 14. + phase);
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * (1. - smoothstep(.04, .98, length(eddy))) * (.88 + .12 * grit);
}""")
	if not _sap:
		_sap = _batch(_bead)
		_dust = _batch(_cloud)
	_sap.instance_count = 75 if heavy else 15
	_dust.instance_count = 23 if heavy else 7
	hide()

static func _material(source: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = source
	return mat

func _batch(mesh: Mesh) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	var node := MultiMeshInstance3D.new()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.multimesh = batch
	add_child(node)
	return batch

func sample(age: float) -> void:
	var t := age / (DURATION if _heavy else LIGHT_DURATION)
	visible = t >= 0.0 and t < 1.0
	if not visible:
		return
	var radius := 1.65 if _heavy else 0.45
	_spray(t, radius)
	_plumes(t, radius)

func _spray(t: float, radius: float) -> void:
	var count := 0
	# A leading bead and two successively shorter threads leave each fissure.
	# They separate in flight and flatten along their travel direction on contact.
	for i in _sap.instance_count:
		var jet := floori(i / 3.0)
		var strand := i % 3
		var a := _phase + GOLDEN_ANGLE * jet
		var angle := a + 0.159 * sin(31.7 * a) + strand * 0.084 * cos(7.2 * a)
		var ray := Vector3(cos(angle), 0.0, sin(angle))
		var core := jet >= 21
		var spore := not core and strand == 0 and jet % 4 == 0
		var birth := 0.029 * (1.0 + sin(a * 12.1)) + 0.014 * strand
		var end := 0.85 + 0.15 * cos(i * 3.1 + a)
		if t < birth or t >= end:
			continue
		var travel := (0.70 + 0.21 * sin(a * 15.32)) * (1.0 - 0.26 * strand)
		var life := 0.35 + 0.105 * sin(a * 4.21) + (0.136 if spore else 0.0)
		if core:
			travel *= 0.21
			life *= 0.5
		var u := minf(1.0, (t - birth) / life)
		var apex := 2.16 * life * life
		var p := ray * ((0.0 if core else 0.085) + u * travel) + Vector3.UP * (0.009 + 4.0 * apex * u * (1.0 - u))
		var axis := ray * travel + Vector3.UP * (4.0 * apex * (1.0 - 2.0 * u))
		var tint := Color("3a081c").lerp(Color("bd2c58"), 0.42 + 0.39 * sin(a * 13.6))
		if spore or not _heavy:
			tint = Color("dd5c1a").lerp(Color("ffd970"), 0.6 + 0.36 * cos(a))
		var width := (0.024 + 0.009 * cos(a * 3.2)) * (1.0 - 0.24 * strand)
		if core:
			width *= 1.68
			tint = Color("510921")
		width *= 1.0 - smoothstep(end - 0.32, end, t)
		var length := width * (1.0 + (1.0 - u) * (1.6 + 3.2 * strand))
		var basis := Basis(Quaternion(Vector3.UP, axis.normalized())).scaled_local(Vector3(width, length, width))
		if u >= 1.0:
			var pool := 1.0 + smoothstep(0.0, 0.073, t - birth - life)
			var stretch := 1.6 + 0.48 * sin(i * 12.9)
			basis = Basis(Vector3.UP, -angle).scaled_local(Vector3(width * pool * stretch, width * 0.26, width * pool))
			tint = tint.darkened(0.64)
		_sap.set_instance_transform(count, Transform3D(basis.scaled(Vector3.ONE * radius), p * radius))
		_sap.set_instance_color(count, tint)
		count += 1
	_sap.visible_instance_count = count

func _plumes(t: float, radius: float) -> void:
	var count := 0
	for i in _dust.instance_count:
		var a := _phase + i * GOLDEN_ANGLE
		var u := t / (0.77 + 0.21 * sin(a * 4.2))
		if u >= 1.0:
			continue
		var distance := 0.13 + (0.62 + 0.15 * sin(a * 37.42)) * (1.0 - pow(1.0 - u, 4))
		var p := Vector3(cos(a) * distance, 0.044 + 0.16 * u, sin(a) * distance)
		var size := (0.23 + 0.66 * u) * (1.0 + 0.24 * cos(a * 11.0))
		var tint := Color("907267").lerp(Color("dbb78e"), 0.5 + 0.44 * sin(7.3 * a))
		tint.a = 0.67 * smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.10, 1.0, u))
		var basis := Basis.from_scale(Vector3(1.2, 0.87, 1.0) * (size * radius))
		_dust.set_instance_transform(count, Transform3D(basis, p * radius))
		_dust.set_instance_color(count, tint)
		count += 1
	_dust.visible_instance_count = count
