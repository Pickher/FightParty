extends Node3D
## One local clock for the spore sacs, torn necks, root collapse and landing marks.
## Each batch shares its mesh and material across towers; no timers or physics bodies.

enum Kind { SAP, SCALE, HAZE }
const GRAVITY := 17.5
const FLOOR_Y := 0.018
const END := 2.42
const SAC_END := 1.91
const NECKS := 3
const THREADS := 4
const SPRAY := 13
const SPLASH := 4
const JETS := 8
const PLATES := 10
const CLOUDS := 7

class Fragment:
	var start: Vector3
	var drift: Vector3
	var radius: float
	var tint: Color
	var birth: float
	var flight: float
	var spin: float
	var finish: float
	var filament: bool

static var _shapes: Array[Mesh] = []
var _batches: Array[MultiMesh] = []
var _fragments := [[], [], []]
var _clock := 0.0

func setup() -> void:
	_clock = 0.0
	for group in _fragments:
		group.clear()
	for batch in _batches:
		batch.visible_instance_count = 0
	hide()

func _prepare() -> void:
	if _shapes.is_empty():
		var bead := SphereMesh.new()
		bead.radial_segments = 9
		bead.rings = 5
		bead.radius = 1.0
		bead.height = 2.0
		var glaze := Shader.new()
		glaze.code = """
shader_type spatial;
void fragment() {
	ALBEDO = COLOR.rgb;
	EMISSION = COLOR.rgb * smoothstep(0.13, 0.94, COLOR.g) * 0.53;
	ROUGHNESS = 0.22;
	SPECULAR = 0.72;
}
"""
		var wet := ShaderMaterial.new()
		wet.shader = glaze
		bead.material = wet
		_shapes = [bead, _chitin(), _mist()]
	if not _batches.is_empty():
		return
	# Reserve all three necks as well as the two sacs and the root burst.
	# Each connected jet has two additional tapered segments until it snaps.
	var capacity := [
		4 * JETS + PLATES + NECKS * (SPRAY + 2 * THREADS + SPLASH + 1),
		6 + PLATES + NECKS * 4,
		4 + CLOUDS + NECKS
	]
	for kind in Kind.size():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = _shapes[kind]
		batch.instance_count = capacity[kind]
		batch.visible_instance_count = 0
		_batches.append(batch)
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

static func _chitin() -> Mesh:
	# A raised ridge, chipped outer edge and darker, convex underside.
	var pts := [Vector3(-0.46, 0, -0.66), Vector3(0.25, 0, -1.25), Vector3(0.61, 0, 0.28),
			Vector3(-0.22, 0, 0.91), Vector3(0.06, 0.32, 0.17), Vector3(0, -0.20, -0.23)]
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	builder.set_smooth_group(-1)
	for i in 4:
		var j := (i + 1) % 4
		for index in [i, j, 4, j, i, 5]:
			builder.add_vertex(pts[index])
	builder.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.36
	builder.set_material(mat)
	return builder.commit()

static func _mist() -> Mesh:
	var mist := Shader.new()
	mist.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
void vertex() {
	float span = length(MODELVIEW_MATRIX[0].xyz);
	MODELVIEW_MATRIX = mat4(vec4(span,0.,0.,0.), vec4(0.,span,0.,0.), vec4(0.,0.,span,0.), MODELVIEW_MATRIX[3]);
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 warp = p + 0.19 * sin(6.0 * p.yx + cos(p * 7.5));
	float curls = sin(8.1 * warp.x + 2.7 * warp.y) * sin(5.8 * warp.y - 3.5 * warp.x);
	float smoke = 1.0 - smoothstep(0.02, 0.90, length(p) + 0.088 * curls);
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * smoke;
}
"""
	var paint := ShaderMaterial.new()
	paint.shader = mist
	var quad := QuadMesh.new()
	quad.material = paint
	quad.size = Vector2.ONE
	return quad

func _add(kind: Kind, start: Vector3, velocity: Vector3, radius: float, color: Color, phase: float,
		end_at := END, filament := false) -> void:
	if _fragments[kind].size() >= _batches[kind].instance_count:
		return
	var f := Fragment.new()
	f.start = start
	f.drift = velocity
	f.radius = radius
	f.tint = color
	f.spin = phase
	f.birth = _clock
	f.finish = end_at - 0.13 * (1.0 + sin(phase))
	f.filament = filament
	# Solve the time of first ground contact. A large frame step still leaves
	# the stain at the same point as many short steps.
	f.flight = (velocity.y + sqrt(velocity.y * velocity.y + 2.0 * GRAVITY * maxf(0, start.y - FLOOR_Y))) / GRAVITY
	if kind == Kind.HAZE:
		f.finish = minf(end_at, _clock + 0.48 + 0.12 * sin(phase))
	_fragments[kind].append(f)

func burst_sac(at: Vector3, side: float) -> void:
	_prepare()
	for i in JETS:
		var a := 2.4 * i + side * 0.42
		var out := Vector3(cos(a) - 0.36, 0, sin(a) + side * 0.6).normalized()
		var speed := 1.66 + 0.82 * sin(1.7 * a)
		var v := out * speed + Vector3.UP * (1.87 + 1.71 * cos(a * 2.28))
		var tint := Color("89d538").lerp(Color("e1ff67"), 0.47 + 0.45 * cos(a))
		var origin := at + out * 0.14
		_add(Kind.SAP, origin, v, 0.073 + 0.022 * sin(a), tint, a, SAC_END)
		_add(Kind.SAP, at, v * 0.72, 0.037, tint, a + 1.04, SAC_END)
		if i < 3:
			_add(Kind.SCALE, origin, v * 0.82, 0.105, Color("8a4b62"), a, SAC_END)
		if i < 2:
			_add(Kind.HAZE, at, 0.48 * out + Vector3.UP * 0.56, 1.05, Color("c8f35b99"), a)
	_draw()

func burst_neck(at: Vector3, axis: Vector3, size: float) -> void:
	_prepare()
	# Fan out around the departing neck, keeping its path clear of the spray.
	var outward := axis.normalized() if not axis.is_zero_approx() else Vector3.RIGHT
	var lateral := outward.cross(Vector3.UP).normalized()
	if lateral.is_zero_approx():
		lateral = Vector3.FORWARD
	var normal := lateral.cross(outward)
	var phase := atan2(outward.z, outward.x) + 0.37
	var force := sqrt(size)
	_add(Kind.HAZE, at, outward * 0.34, 1.36 * force, Color("caff57d8"), phase, _clock + 0.24)
	for i in SPRAY:
		var angle := phase + i * 2.4
		var ray := cos(angle) * lateral + sin(angle) * normal
		var velocity := outward * (1.65 + 0.56 * sin(1.8 * angle)) + ray * (2.49 + 0.68 * cos(2.1 * angle))
		velocity = (velocity + Vector3.UP * 1.15) * force
		var sap := Color("a4ef2a").lerp(Color("f0ff75"), 0.52 + 0.44 * sin(angle))
		if i >= SPRAY - 2:
			sap = Color("9c234a")
		var radius := (0.066 if i < THREADS else 0.045 + 0.009*sin(angle)) * force
		var jet := velocity * 1.37 if i < THREADS else velocity
		_add(Kind.SAP, at + ray * 0.13 * size, jet, radius, sap, angle, 2.11, i < THREADS)
		if i < 2:
			_add(Kind.SCALE, at, velocity * 0.85, 0.095 * size, Color("773658"), angle, 2.17)
	_draw()

func land_neck(at: Vector3, size: float) -> void:
	_prepare()
	var spot := Vector3(at.x, FLOOR_Y, at.z)
	var heading := atan2(spot.z, spot.x)
	# A short, low splash at the contact point. The pooled sap spreads under
	# the fragment while the small chips skip past its edge.
	_add(Kind.SAP, spot, Vector3.ZERO, 0.171 * size, Color("481c3b"), heading)
	for i in SPLASH:
		var a := heading + 0.32 + i * 2.4
		var ray := Vector3(cos(a), 0, sin(a))
		var velocity := (ray * 1.94 + Vector3.UP * (1.25 + 0.44 * cos(a))) * sqrt(size)
		var origin := spot + ray * 0.13 * size
		_add(Kind.SAP, origin, velocity, 0.049 * size, Color("792547"), a)
		if i < 2:
			_add(Kind.SCALE, origin, velocity * 1.08, 0.063 * size, Color("58283e"), a)
	_draw()

func burst_base(at: Vector3) -> void:
	_prepare()
	for i in PLATES:
		var a := i * TAU / PLATES + 0.17 * sin(i)
		var out := Vector3(cos(a), 0, sin(a))
		var origin := at + out * 0.48
		var v := out * (1.83 + 0.72 * cos(3 * a)) + Vector3.UP * (2.34 + 1.2 * sin(4.57 * a))
		_add(Kind.SCALE, origin, v, 0.145 + 0.065 * sin(2 * a), Color("50223e").lerp(Color("9d4665"), absf(sin(a))), a)
		_add(Kind.SAP, origin, 1.13 * v, 0.064 + 0.024 * cos(a), Color("aa274c"), a + 1.1)
	for i in CLOUDS:
		var out := Vector3(cos(i * 2.4), 0, sin(i * 2.4))
		_add(Kind.HAZE, out * 0.68, out * 1.26 + Vector3.UP * 0.69, 1.39, Color("b69889a4"), 1.71 * i)
	_draw()

func advance(delta: float) -> void:
	if delta <= 0.0 or _clock >= END:
		return
	_clock += delta
	_draw()

# Stretch a thread behind a fast droplet. As the strand breaks, its tail
# retracts towards the droplet and its cross-section pinches down to nothing.
func _thread(batch: MultiMesh, index: int, f: Fragment, tip: Vector3, t: float) -> int:
	var snap := smoothstep(0.125, 0.222, t)
	var tail := f.start.lerp(tip, snap)
	var bend := tail.lerp(tip, 0.48) + Vector3.DOWN * 0.051 * (1.0 - snap)
	var width := f.radius * 0.61 * (1.0 - snap)
	for part in 2:
		var point := bend if part == 0 else tip
		var distance := point.distance_to(tail)
		var basis := Basis(Quaternion(Vector3.UP, tail.direction_to(point)))
		var extent := Vector3(width, 0.58 * distance, width)
		batch.set_instance_transform(index, Transform3D(basis.scaled_local(extent), tail.lerp(point, 0.5)))
		batch.set_instance_color(index, f.tint)
		index += 1
		tail = point
		width *= 0.68
	return index

func _draw() -> void:
	visible = _clock < END and not _batches.is_empty()
	if not visible:
		return
	for kind in _batches.size():
		var batch := _batches[kind]
		var count := 0
		for f: Fragment in _fragments[kind]:
			if _clock >= f.finish:
				continue
			var t := _clock - f.birth
			var fade := 1.0 - smoothstep(f.finish - 0.39, f.finish, _clock)
			var tint := f.tint
			var center := f.start + t * f.drift
			var basis := Basis.IDENTITY
			if kind == Kind.HAZE:
				var u := t / (f.finish - f.birth)
				tint.a *= smoothstep(0, 0.14, u) * (1.0 - smoothstep(0.16, 1.0, u))
				basis = Basis.from_scale(Vector3.ONE * f.radius * (0.25 + sqrt(u)))
			else:
				center.y -= 0.5 * GRAVITY * t * t
				var landed := maxf(0, t - f.flight)
				var size := f.radius * fade
				if t >= f.flight:
					center = f.start + f.drift * f.flight
					center.y = FLOOR_Y
				if kind == Kind.SCALE:
					var roll := minf(t, f.flight) * 12.0 + f.spin
					if t >= f.flight:
						var bounce := clampf(landed / 0.19, 0, 1)
						center += Vector3(f.drift.x, 0, f.drift.z) * (bounce * 0.044)
						center.y += 0.06 * sin(PI * bounce) + size * 0.23
						roll = lerp_angle(roll, 0.0, bounce)
					basis = (Basis(Vector3.UP, f.spin) * Basis(Vector3.RIGHT, roll)).scaled(Vector3.ONE * size)
				elif t < f.flight:
					if f.filament and t > 0.008 and t < 0.21:
						count = _thread(batch, count, f, center, t)
					var axis := (f.drift - Vector3.UP * GRAVITY * t).normalized()
					var stretch := 0.52 if f.filament else 1.6
					var length := 1.0 + stretch * (1.0 - smoothstep(0.0, 0.26, t))
					basis = Basis(Quaternion(Vector3.UP, axis)).scaled_local(Vector3(0.8, length, 0.8) * size)
				else:
					var spread := smoothstep(0, 0.092, landed)
					var shape := Vector3(0.8 + 0.84 * spread, 1.0 - 0.88 * spread, 0.8 + 1.58 * spread)
					basis = Basis(Vector3.UP, atan2(f.drift.x, f.drift.z)).scaled_local(size * shape)
					tint = tint.darkened(0.60 * smoothstep(0, 0.5, landed))
			batch.set_instance_transform(count, Transform3D(basis, center))
			batch.set_instance_color(count, tint)
			count += 1
		batch.visible_instance_count = count
