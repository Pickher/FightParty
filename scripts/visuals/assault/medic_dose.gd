extends Node3D
## Wrist flash, a single travelling dose and its short cleansing effect.
## Sample from the cast time, including when the patient is the caster.
const DoseShader := preload("res://scripts/visuals/assault/medic_dose.gdshader")
const LIFE := .85
static var _mesh: ArrayMesh
var _fx := MeshInstance3D.new()
var _material := ShaderMaterial.new()

static func _build() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Three main quads followed by six motes. The shader uses Z as the index.
	for part in 9:
		for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),
				Vector2(-1,-1),Vector2(1,1),Vector2(-1,1)]:
			tool.add_vertex(Vector3(corner.x,corner.y,part))
	return tool.commit()

func setup() -> void:
	if _fx.mesh:
		return
	if not _mesh:
		_mesh = _build()
	_material.shader = DoseShader
	_fx.material_override = _material
	_fx.mesh = _mesh
	_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fx)
	visible = false

func sample(start: Vector3, end: Vector3, age: float) -> void:
	visible = age>=0. and age<LIFE
	if not visible:
		return
	position = start
	var span := end-start
	_fx.custom_aabb = AABB(Vector3.ZERO,span).abs().grow(1.05)
	_material.set_shader_parameter(&"delta_age",Vector4(span.x,span.y,span.z,age))
