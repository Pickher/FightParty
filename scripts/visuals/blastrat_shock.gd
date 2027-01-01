extends Node3D
## Fast, viscous part of the detonation. The regular splatter owns the
## individual droplets, plates and ground stain. No emitting particle state.
const MATERIAL := preload("res://scripts/visuals/blastrat_shock.gdshader")
const LIFE := .58
const JETS := 18
const RINGS := 15
const SIDES := 7
static var _shape: ArrayMesh
var _material := ShaderMaterial.new()

# A single shared surface for the pressure sac and the strands issuing from
# it. Each tube stores its launch direction, ring, section angle and two
# variation factors. The vertex shader moves the actual surface in 3D.
static func _build() -> ArrayMesh:
	var core := SphereMesh.new()
	core.radius = 1.
	core.height = 2.
	core.radial_segments = 24
	core.rings = 12
	var data := core.get_mesh_arrays()
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var params := PackedVector2Array()
	params.resize(vertices.size())
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	for i in JETS:
		var seed := fposmod(i*.618034+.13,1.)
		var a := TAU*(i+.65*seed)/JETS
		var radial := Vector3(cos(a),0.,sin(a))
		for j in RINGS:
			var off := vertices.size()
			for k in SIDES:
				vertices.append(radial)
				uv.append(Vector2(float(j)/(RINGS-1),float(k)/SIDES))
				params.append(Vector2(.01+seed,fposmod(7.23*i+.071,1.)))
				if j==0:continue
				var p := off+k
				var q := off+(k+1)%SIDES
				indices.append_array(PackedInt32Array([p-SIDES,q-SIDES,p,p,q-SIDES,q]))
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_INDEX] = indices
	data[Mesh.ARRAY_TEX_UV] = uv
	data[Mesh.ARRAY_TEX_UV2] = params
	data[Mesh.ARRAY_NORMAL] = null
	data[Mesh.ARRAY_TANGENT] = null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	mesh.custom_aabb = AABB(Vector3(-2.6,-.1,-2.6),Vector3(5.2,2.8,5.2))
	return mesh

func setup() -> void:
	if not _shape: _shape = _build()
	var fluid := MeshInstance3D.new()
	fluid.mesh = _shape
	_material.shader = MATERIAL
	fluid.material_override = _material
	fluid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fluid)
	hide()

func sample(age: float) -> void:
	visible = age>=0. and age<LIFE
	if visible: _material.set_shader_parameter("age",age)
