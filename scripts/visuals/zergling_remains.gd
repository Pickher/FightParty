extends Node3D
## Allocated on death only. The live model owns the skeleton, so the
## fractured plates start on its surface and rewinding restores the paint.
const Fracture = preload("res://scripts/visuals/zergling_break.gdshader")
const Char = preload("res://scripts/visuals/broodling_remains.gdshader")
const Plume = preload("res://scripts/visuals/broodling_fire.gdshader")
static var _fire_mesh: QuadMesh
static var _ember_mesh: SphereMesh
var _surface: MeshInstance3D
var _coat := ShaderMaterial.new()
var _paint: Texture2D
var _phase: float
var _fire: MultiMesh
var _embers: MultiMesh


func setup(surface: MeshInstance3D, phase: float) -> void:
	_surface = surface
	_phase = phase
	_surface.extra_cull_margin = 2.65
	var paint := _surface.get_active_material(0) as BaseMaterial3D
	_paint = paint.albedo_texture


func restore() -> void:
	_surface.material_override = null
	hide()


func sample(age: float, burn: bool, heading: float) -> void:
	var shader: Shader = Char if burn else Fracture
	if shader != _coat.shader:
		_coat.shader = shader
		_coat.set_shader_parameter("phase", _phase)
		_coat.set_shader_parameter("shell", _paint)
		if burn:
			_coat.set_shader_parameter("kind", 1)
	if _surface.material_override != _coat:
		_surface.material_override = _coat
	_coat.set_shader_parameter("age", age)
	visible = burn and age < 1.34
	if not visible:
		return
	if not _fire:
		_ignite()
	rotation.y = PI*.5-heading
	_burn(age)


func _batch(mesh: Mesh, count: int) -> MultiMesh:
	var particles := MultiMesh.new()
	particles.transform_format = MultiMesh.TRANSFORM_3D
	particles.use_colors = true
	particles.instance_count = count
	particles.mesh = mesh
	var draw := MultiMeshInstance3D.new()
	draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	draw.multimesh = particles
	add_child(draw)
	return particles


func _ignite() -> void:
	if not _fire_mesh:
		_fire_mesh = QuadMesh.new()
		_fire_mesh.material = ShaderMaterial.new()
		_fire_mesh.material.shader = Plume
		_ember_mesh = SphereMesh.new()
		_ember_mesh.radius = 1.
		_ember_mesh.height = 2.
		_ember_mesh.radial_segments = 6
		_ember_mesh.rings = 3
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ember_mesh.material = mat
	_fire = _batch(_fire_mesh, 22)
	_embers = _batch(_ember_mesh, 26)


func _burn(age: float) -> void:
	var n := 0
	for i in _fire.instance_count:
		var smoke := i >= 13
		var a := _phase + 2.399963*i
		var time := age-(.18+.048*(i-13) if smoke else .10*(1.-sin(a)))
		var t := time/(.66+.1*sin(4.7*a) if smoke else .49+.104*sin(6.*a))
		if t < 0. or t >= 1.:
			continue
		var p := Vector3(.14*cos(a),.12,.26*sin(a))
		var size: Vector2
		var fade: float
		if smoke:
			p += Vector3(.13*t,.08+.52*t,-.16*t)
			size = Vector2.ONE*(.21+.38*t)
			fade = .61*smoothstep(0.,.27,t)*(1.-smoothstep(.17,1.,t))
		else:
			var flicker := .86+.23*sin(34.*time+i)
			size = Vector2(.24+.06*sin(4.*a),.42*flicker)*(1.-.51*t)
			p.y += .31*size.y-.062*smoothstep(.15,.43,age)
			fade = .85*smoothstep(0.,.12,t)*(1.-smoothstep(.35,1.,t))
		_fire.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(size.x,size.y,1.)),p))
		_fire.set_instance_color(n, Color(time,1. if smoke else 0.,0.,fade))
		n += 1
	_fire.visible_instance_count = n
	n = 0
	for i in _embers.instance_count:
		var a := _phase+2.399963*i
		var time := age-.017*i
		var t := time/(.53+.23*sin(17.*a))
		if t < 0. or t >= 1.:
			continue
		var width := .008*(1.-smoothstep(.31,1.,t))
		var p := Vector3(.15*cos(a),.12,.23*sin(a))*(1.+.72*t)
		p += Vector3(.16*time,time*(.57+.24*sin(8.*a)),.047*sin(19.*time+a))
		_embers.set_instance_transform(n,Transform3D(Basis.from_scale(Vector3(1.,2.4,1.)*width),p))
		_embers.set_instance_color(n,Color("ff5615").lerp(Color("fff284"),.5+.5*sin(24.*time+a)))
		n += 1
	_embers.visible_instance_count = n
