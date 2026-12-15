extends Skeleton3D
## Skin the uploaded, continuous shell in its own (+Z forward) coordinates.
## Bone weights and fracture seams are built once and shared across instances.
const Shell = preload("res://scripts/visuals/brood_lord_shell.gdshader")
const WIDTH := 1.90235
const CENTER := Vector3(0, 0.253, 0)
const HEAD := 5
const LEFT := 6
const PER_SIDE := 11
const CLUTCH := 7
const SACS := [
	Vector3(0.101,0.337,0.223), Vector3(0.149,0.334,0.273),
	Vector3(0.222,0.31,0.33), Vector3(0.28,0.30,0.477)
]
const RADII := [
	Vector3(0.031,0.038,0.042), Vector3(0.044,0.051,0.064),
	Vector3(0.066,0.054,0.056), Vector3(0.100,0.067,0.078)
]
static var _cached_mesh: ArrayMesh
static var _source: Mesh
static var _skin: Skin
var surface := MeshInstance3D.new()
var shell := ShaderMaterial.new()

func _joint(label: String, parent: int, at: Vector3) -> int:
	var index := add_bone(label)
	if parent >= 0:
		set_bone_parent(index, parent)
		at -= get_bone_global_rest(parent).origin
	set_bone_rest(index, Transform3D(Basis.IDENTITY, at))
	return index

func bind(scene: PackedScene) -> bool:
	var source := scene.instantiate() as Node3D
	if not source:
		return false
	var body := source.find_child("model", true, false) as MeshInstance3D
	if not body or not body.mesh or body.mesh.get_surface_count() != 1:
		source.free()
		return false
	var paint := body.get_active_material(0) as StandardMaterial3D
	if not paint or not paint.albedo_texture:
		source.free()
		return false
	_joint("Thorax", -1, CENTER)
	_joint("TailBase", 0, Vector3(0,0.255,-0.085))
	_joint("TailFan", 1, Vector3(0,0.277,-0.34))
	_joint("TailBarbs", 2, Vector3(0,0.29,-0.534))
	_joint("Sting", 3, Vector3(0,0.31,-0.695))
	_joint("Skull", 0, Vector3(0,0.24,0.49))
	for side in 2:
		var x := -1.0 if side == 0 else 1.0
		var tag := "L" if side == 0 else "R"
		var shoulder := _joint(tag+"Shoulder", 0, Vector3(x*0.23,0.246,0.075))
		var sail := _joint(tag+"Sail", shoulder, Vector3(x*0.46,0.258,0.195))
		_joint(tag+"Spur", sail, Vector3(x*0.787,0.352,0.61))
		var rib := _joint(tag+"Rib", shoulder, Vector3(x*0.367,0.277,0.286))
		_joint(tag+"Fang", rib, Vector3(x*0.527,0.407,0.618))
		_joint(tag+"Pincer", HEAD, Vector3(x*0.14,0.19,0.644))
		_joint(tag+"Mandible", HEAD, Vector3(x*0.095,0.095,0.63))
		for j in SACS.size():
			_joint(tag+"Sac"+str(j), 0, SACS[j] * Vector3(x,1,1))
	reset_bone_poses()
	if body.mesh != _source:
		_cached_mesh = _build_mesh(body.mesh)
		_source = body.mesh
		_skin = create_skin_from_rest_transforms()
	shell.shader = Shell
	shell.set_shader_parameter("paint", paint.albedo_texture)
	shell.set_shader_parameter("relief", paint.normal_texture)
	shell.set_shader_parameter("finish", paint.roughness_texture)
	surface.mesh = _cached_mesh
	surface.material_override = shell
	surface.skin = _skin
	surface.skeleton = NodePath("..")
	surface.custom_aabb = AABB(Vector3(-2.5,-1.0,-2.5),Vector3(5,3.3,5))
	add_child(surface)
	source.free()
	return true

# Weights depend on position alone, including at UV seams. The tail fan
# projects sideways under the wings and needs its own longitudinal mask.
static func _weights(p: Vector3, bones: PackedInt32Array, weights: PackedFloat32Array) -> void:
	var start := bones.size()
	var side := LEFT if p.x < 0 else LEFT+PER_SIDE
	var a := absf(p.x)
	var z := p.z
	if z < -0.075:
		var d := -z
		var joint := 0
		if d >= 0.68: joint = 3
		elif d >= 0.475: joint = 2
		elif d >= 0.265: joint = 1
		var w := smoothstep([0.075,0.265,0.475,0.68][joint], [0.251,0.462,0.637,0.787][joint], d)
		# Keep the backswept shoulder horns on the carapace.
		w *= 1.0 - smoothstep(0.18,0.30,a) if joint == 0 else 1.0
		bones.append_array([joint, joint+1])
		weights.append_array([1.0-w, w])
	elif a < 0.26 and z > 0.53:
		var jaw := smoothstep(0.618,0.707,z) * (1.0-smoothstep(0.204,0.254,a))
		var upper := p.y > 0.158
		if upper:
			jaw *= maxf(smoothstep(0.068,0.11,a),smoothstep(0.735,0.764,z))
		var head := smoothstep(0.53,0.633,z)
		bones.append_array([0, HEAD, side + (5 if upper else 6)])
		weights.append_array([1.0-head, head*(1.0-jaw), head*jaw])
	else:
		var weight := 0.0
		var sac := 0
		if a < 0.414 and z > 0.14 and z < 0.60 and p.y > 0.195:
			for j in SACS.size():
				var d: Vector3 = (Vector3(a,p.y,z) - SACS[j])/RADII[j]
				var w := 1.0-smoothstep(0.77,1.42,d.length())
				if w > weight:
					weight = w
					sac = j
		var span := smoothstep(0.19+0.108*smoothstep(0.05,0.53,z),0.477,a)
		var wing := span*(1.0-weight)
		var bend := smoothstep(0.365,0.64,a) * smoothstep(0.016,0.36,z)
		var outer := a > 0.61 + 0.08*z
		var tip := smoothstep(0.524,0.684,z)
		var limb := side + (1 if outer else 3)
		bones.append_array([0, side+CLUTCH+sac, side, limb])
		weights.append_array([1.0-weight-wing, weight, wing*(1.0-bend), wing*bend])
		if tip > 0.0 and wing > 0.0:
			# The claw is beyond the clutch. Reserve a weight for its hinge.
			bones[start+1] = limb+1
			weights[start+1] = wing*tip
			weights[start+2] *= 1.0-tip
			weights[start+3] *= 1.0-tip
			weights[start] += weight
	while bones.size() < start + 4:
		bones.append(0)
		weights.append(0.0)

# Triangles on opposite sides of a fracture share exactly the same live pose.
# Only their per-piece pivots (COLOR) diverge once the fallen shell splits.
static func _plate(p: Vector3) -> Vector3:
	var s := signf(p.x)
	var a := absf(p.x)
	if p.z < -0.255:
		if p.z < -0.595: return Vector3(0,0.31,-0.722)
		if a > 0.105: return Vector3(0.18*s,0.28,-0.46)
		return Vector3(0,0.29,-0.405)
	if a > 0.62:
		return Vector3(0.78*s,0.35,0.656) if p.z > 0.452 else Vector3(0.64*s,0.268,0.296)
	if a > 0.371:
		return Vector3(0.514*s,0.38,0.556) if p.z > 0.353 else Vector3(0.45*s,0.27,0.13)
	if p.z > 0.568: return Vector3(0,0.196,0.643)
	if a > 0.145: return Vector3(0.255*s,0.24,0.355)
	return Vector3(0,0.26,0.362 if p.z > 0.178 else 0.0)

static func _build_mesh(mesh: Mesh) -> ArrayMesh:
	var src := mesh.surface_get_arrays(0)
	var xyz: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = src[Mesh.ARRAY_INDEX]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var tangents := PackedFloat32Array()
	var colors := PackedColorArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()
	var pieces := {}
	for i in range(0, ids.size(), 3):
		var center := (xyz[ids[i]] + xyz[ids[i+1]] + xyz[ids[i+2]]) / 3.0
		var plate := _plate(center)
		if not pieces.has(plate):
			pieces[plate] = {}
		var remap: Dictionary = pieces[plate]
		for k in 3:
			var n := ids[i+k]
			if not remap.has(n):
				remap[n] = vertices.size()
				vertices.append(xyz[n])
				normals.append(src[Mesh.ARRAY_NORMAL][n])
				uv.append(src[Mesh.ARRAY_TEX_UV][n])
				for axis in 4:
					tangents.append(src[Mesh.ARRAY_TANGENT][n*4+axis])
				colors.append(Color(plate.x*0.5+0.5,plate.y,plate.z*0.5+0.5,1.0))
				_weights(xyz[n], bones, weights)
			indices.append(remap[n])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return result
