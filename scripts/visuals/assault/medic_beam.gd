extends Node3D
## One draw for the ribbon, emitter and treatment mark. Both points are in
## our parent's space. All motion comes from the current half-second tick.
const BeamShader := preload("res://scripts/visuals/assault/medic_beam.gdshader")
static var _mesh: ArrayMesh
var _link := MeshInstance3D.new()
var _material := ShaderMaterial.new()

static func _build() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Local Z selects the part. The shader expands each quad in view space.
	for part in 3:
		for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),
				Vector2(-1,-1),Vector2(1,1),Vector2(-1,1)]:
			tool.add_vertex(Vector3(corner.x,corner.y,part))
	return tool.commit()

func setup() -> void:
	if _link.mesh:
		return
	if not _mesh:
		_mesh = _build()
	_material.shader = BeamShader
	_link.material_override = _material
	_link.mesh = _mesh
	_link.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_link)
	visible = false

func sample(start: Vector3, end: Vector3, phase: float, strength: float) -> void:
	var span := end-start
	visible = strength>0. and span.length_squared()>.000001
	if not visible:
		return
	position = start
	_link.custom_aabb = AABB(Vector3.ZERO,span).abs().grow(.55)
	_material.set_shader_parameter(&"delta_tick",Vector4(span.x,span.y,span.z,fposmod(phase,1.)))
	_material.set_shader_parameter(&"strength",clampf(strength,0.,1.))
