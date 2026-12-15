extends Node3D
## A detached mesh in the tower's fixed coordinate frame. Only the source
## mesh is shared with the growing replacement, never its pose or visibility.
const IMPACT_TIME := 0.22
const BEADS := 14
const GREEN := Color(0.48, 1.0, 0.045)
const LEMON := Color(0.91, 1.0, 0.38)
const BONE := Color(1.0, 0.84, 0.57)
const AMBER := Color(1.0, 0.38, 0.085)

static var _drop_mesh: SphereMesh
static var _halo_mesh: QuadMesh
var age := 0.0
var duration: float
var _air: bool
var _launch: Transform3D
var _tip_offset: Vector3
var _hit: Vector3
var _rising: Vector3
var _axis: Vector3
var _payload := MeshInstance3D.new()
var _halo := MeshInstance3D.new()
var _beads := MultiMesh.new()

func setup() -> void:
	if not _drop_mesh:
		var dye := StandardMaterial3D.new()
		dye.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dye.vertex_color_use_as_albedo = true
		_drop_mesh = SphereMesh.new()
		_drop_mesh.radial_segments = 8
		_drop_mesh.rings = 4
		_drop_mesh.material = dye
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		glow.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		glow.billboard_keep_scale = true
		var map := GradientTexture2D.new()
		map.width = 64
		map.height = 64
		map.fill = GradientTexture2D.FILL_RADIAL
		map.fill_from = Vector2(0.5,0.5)
		map.fill_to = Vector2(0.5,0.0)
		map.gradient = Gradient.new()
		map.gradient.offsets = PackedFloat32Array([0.0, 0.25, 0.52, 1.0])
		map.gradient.colors = PackedColorArray([Color.WHITE, Color(1,1,1,0.56),
				Color(1,1,1,0.14), Color.TRANSPARENT])
		glow.albedo_texture = map
		_halo_mesh = QuadMesh.new()
		_halo_mesh.material = glow
	_payload.name = "Payload"
	add_child(_payload)
	_halo.mesh = _halo_mesh
	_halo.material_override = _halo_mesh.material.duplicate()
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_halo)
	_beads.transform_format = MultiMesh.TRANSFORM_3D
	_beads.use_colors = true
	_beads.mesh = _drop_mesh
	_beads.instance_count = BEADS
	var motes := MultiMeshInstance3D.new()
	motes.multimesh = _beads
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(motes)

func launch(mesh: Mesh, initial: Transform3D, target: Vector3, travel: float,
		air: bool, tip: Vector3) -> void:
	_launch = initial
	_hit = target
	_air = air
	duration = maxf(0.001, travel)
	age = 0.0
	_payload.mesh = mesh
	_payload.position = Vector3.ZERO
	_payload.visible = true
	_tip_offset = Vector3.ZERO if air else initial.basis * tip
	_axis = (initial.basis * tip).normalized()
	_rising = _axis * minf(1.46, initial.origin.distance_to(target) * 0.35)
	(_halo.material_override as StandardMaterial3D).albedo_color = GREEN if air else AMBER
	visible = true
	_flight(0.0)

func retarget(point: Vector3) -> void:
	if age < duration and point.is_finite():
		_hit = point

func advance(delta: float) -> void:
	sample(age + delta)

func sample(elapsed: float) -> void:
	age = elapsed
	if age < duration:
		_flight(age/duration)
	elif age < duration+IMPACT_TIME:
		_impact((age-duration)/IMPACT_TIME)
	else:
		hide()

func _path(u: float) -> Vector3:
	var start := _launch.origin
	if _air:
		return start.bezier_interpolate(start+_rising, start.lerp(_hit, 0.66)+Vector3.UP*0.54, _hit, u)
	return start.lerp(_hit - _tip_offset, u)

func _flight(u: float) -> void:
	position = _path(u)
	_payload.basis = _launch.basis
	_halo.visible = _air
	if _air:
		var jet := smoothstep(0.0, 0.21, u)
		var tangent := (_path(u + 0.001) - position).normalized()
		var flow := Basis(Quaternion(_axis, tangent))
		_payload.basis = flow * _launch.basis.scaled(Vector3.ONE*(1.0 + 0.33*jet))
		_halo.scale = Vector3.ONE*(0.58+0.34*jet)
		# The spray breaks up into droplets of differing sizes below the arc.
		_beads.visible_instance_count = 9
		for i in 9:
			var t := float(i+1)/9
			var a := t*21.8 + age*9.0
			var r := (0.141 - 0.099*t) * smoothstep(0.0, 0.06+t*0.28, u)
			var offset := _path(maxf(0, u-0.238*t)) - position
			offset += Vector3(sin(a), cos(a)*0.8-t, cos(a*2.0))*0.126*t
			_bead(i, offset, Vector3.UP, r, r, LEMON if i%3==0 else GREEN)
	else:
		# Keep the silhouette of the ivory hook unobscured in flight.
		_beads.visible_instance_count = 0

func _impact(u: float) -> void:
	_payload.visible = not _air and u < 0.34
	position = _hit
	if _payload.visible:
		var scale_left := 1.0 - smoothstep(0.045, 0.34, u)
		_payload.basis = _launch.basis.scaled(Vector3.ONE * scale_left)
		_payload.position = -_tip_offset * scale_left
	else:
		_payload.position = Vector3.ZERO
	var spread := 1.0-pow(1.0-u, 3)
	_halo.visible = u < 0.84
	_halo.scale = Vector3.ONE*(1.0-u)*(1.54 if _air else 0.92)
	_beads.visible_instance_count = BEADS
	for i in BEADS:
		var phase := 2.39996*i
		var ray := Vector3(cos(phase), sin(i*4.17)*0.77 + 0.37, sin(phase)).normalized()
		var r := 0.026 + 0.039*(1+cos(i*5.3))
		var p := ray * (0.28 + (i%5)*0.115) * spread - Vector3.UP*(u*u*0.18)
		var size := r * (1.0 - u)
		if _air:
			_bead(i, p, ray, size, size*(2.2-spread), GREEN if i%3 else LEMON)
		else:
			_bead(i, p, ray, size*0.61, size*4.16, BONE if i%3 else AMBER)

func _bead(i: int, p: Vector3, axis: Vector3, width: float, length: float, color: Color) -> void:
	var b := Basis(Quaternion(Vector3.UP, axis)).scaled_local(Vector3(width, length, width))
	_beads.set_instance_transform(i, Transform3D(b, p))
	_beads.set_instance_color(i, color)
