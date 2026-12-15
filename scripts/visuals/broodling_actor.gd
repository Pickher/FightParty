extends Node3D
## A single skinned surface shared by airborne and landed broodlings.
## +Z forward. Center a grounded broodling 0.12 cells above the floor.
const BODY := 0
const HEAD := 1
const TAIL := 2
const FANG := 3
const LEG := 5
const BONES := LEG + 12
const SHELL := Color("a14642")
const HIDE := Color("522036")
const RIM := Color("dc825b")
const BONE := Color("ffe5b9")
const LAVA := Color("ff5831")
static var _mesh: ArrayMesh
static var _skin: Skin
var _rig: Skeleton3D

func setup() -> void:
	if _rig:
		return
	_rig = Skeleton3D.new()
	_rig.name = "Broodling"
	add_child(_rig)
	for i in BONES:
		_rig.add_bone("part%d" % i)
	if not _mesh:
		_skin = Skin.new()
		for i in BONES:
			_skin.add_bind(i, Transform3D.IDENTITY)
		_mesh = _build()
	var shell := MeshInstance3D.new()
	shell.name = "Carapace"
	shell.mesh = _mesh
	shell.skin = _skin
	shell.skeleton = NodePath("..")
	shell.custom_aabb = AABB(Vector3(-0.3, -0.25, -0.32), Vector3(0.6, 0.5, 0.68))
	_rig.add_child(shell)
	pose(0.0, 0.0)

func _place(i: int, p: Vector3, angle: Quaternion, size := Vector3.ONE) -> void:
	_rig.set_bone_pose_position(i, p)
	_rig.set_bone_pose_rotation(i, angle)
	_rig.set_bone_pose_scale(i, size)

func _limb(i: int, start: Vector3, end: Vector3) -> void:
	var axis := end - start
	_place(i, start, Quaternion(Vector3.BACK, axis.normalized()), Vector3(1, 1, axis.length()/0.13))

func pose(curl: float, stride: float, bite: float = 0.0) -> void:
	var fold := smoothstep(0.0, 1.0, curl)
	var open := 1.0 - fold
	var strike := open * clampf(bite, 0.0, 1.0)
	var lift := (0.008 * cos(2.0 * stride) + 0.015 * strike) * open
	var chest := Vector3(0, lift + 0.03*fold, 0.025*strike)
	_place(BODY, chest, Quaternion(Vector3.BACK, 0.078*sin(stride)*open), Vector3(1.0 + 0.10*fold, 1.0 + 0.16*fold, 1))
	var neck := chest + Vector3(0, 0.003 + 0.023*fold, 0.069 + 0.017*strike)
	var nod := Quaternion(Vector3.RIGHT, 1.68*fold + (0.065*sin(2.0*stride) - 0.13*strike)*open)
	_place(HEAD, neck, nod)
	var wag := Quaternion(Vector3.UP, 0.13*sin(stride+0.6)*open)
	_place(TAIL, chest + Vector3(0, 0.008, -0.067), wag * Quaternion(Vector3.RIGHT, -1.78*fold + open*(0.095*sin(2.0*stride+0.9)-0.16)))
	for flank in 2:
		var s := -1.0 if flank == 0 else 1.0
		var jaw := neck + nod * Vector3(s*0.049, -0.021, 0.065)
		var clamp_angle := s*(0.105 + 0.05*cos(stride) - 0.42*strike)
		_place(FANG + flank, jaw, nod * Quaternion(Vector3.UP, clamp_angle*open) * Quaternion(Vector3.RIGHT, fold*0.83))
		for j in 3:
			# Two alternating tripods. A planted foot stays at ground height.
			var phase := stride + (flank + j)*PI
			var row := 1.0 - j
			var hip := chest + Vector3(0.052*s, -0.021, 0.061*row)
			var step := sin(phase)
			var raise := maxf(0, cos(phase))
			var knee := Vector3((0.131 + 0.012*j)*s, lift + 0.036 + 0.029*raise,
					0.137*row + 0.022*step + 0.049*strike*row)
			var toe := Vector3((0.197 - 0.022*absf(row))*s, -0.12 + 0.062*raise,
					0.147*row - 0.016 + 0.052*step + 0.066*strike*row)
			knee = knee.lerp(Vector3(0.129*s, 0.017, 0.073*row), fold)
			toe = toe.lerp(Vector3(0.045*s, -0.091, 0.053*row), fold)
			var joint := LEG + 2*(3*flank+j)
			_limb(joint, hip, knee)
			_limb(joint+1, knee, toe)

# Ground motion is driven by this summon’s own pose and events. All positions
# are in map cells. Neither the parent nor the original impact target is needed.
func ground_pose(feet: Vector3, heading: float, distance: float, bite_age: float,
		hurt_age: float, remaining: float) -> void:
	visible = remaining > 0.0
	if not visible:
		return
	var gait := distance*TAU/0.52
	var pull := smoothstep(0.0,0.085,bite_age)*(1.0-smoothstep(0.085,0.145,bite_age))
	var bite := smoothstep(0.083,0.15,bite_age)*(1.0-smoothstep(0.15,0.31,bite_age))
	var recoil := smoothstep(0.0,0.045,hurt_age)*(1.0-smoothstep(0.045,0.186,hurt_age))
	var fade := 1.0-smoothstep(0.0,0.17,remaining)
	var size := maxf(0.001,1.0-fade*fade)
	var face := Basis(Vector3.UP,PI*0.5-heading)
	var reach := 0.125*bite-0.052*pull-0.086*recoil
	var rise := (0.12+0.012*absf(sin(gait))+0.042*bite+0.028*recoil)*size
	position = feet + face*Vector3(0,rise,reach)
	var pitch := -0.24*pull+0.14*bite-0.42*recoil
	basis = (face*Basis.from_euler(Vector3(pitch,0.0,0.34*recoil))).scaled(Vector3.ONE*size)
	pose(fade,gait,bite)

# Millimetre profiles. Each ring carries xyz center, radius and a paint tint.
var _surface: SurfaceTool
var _count := 0

func _plate(bone: int, profile: Array, palette: Array, height := 1.0, sides := 8, glow := false) -> void:
	var previous := _count
	for i in profile.size():
		var start := _count
		var row: Vector4 = profile[i]
		var tip := i == 0 or i == profile.size()-1
		var center := Vector3(row.x, row.y, row.z)
		var c: Color = palette[mini(palette.size()-1,i)]
		for k in (1 if tip else sides):
			var a := TAU*k/sides
			var shade := 0.81 + 0.19*sin(a) + 0.07*cos(4.0*a)
			var color := Color(c.r*shade, c.g*shade, c.b*shade, 1.0 if glow else 0.0)
			_surface.set_color(color)
			_surface.set_bones(PackedInt32Array([bone,0,0,0]))
			_surface.set_weights(PackedFloat32Array([1,0,0,0]))
			var edge := Vector3.ZERO if tip else row.w*Vector3(cos(a), height*sin(a), 0)
			_surface.add_vertex((center + edge)*0.001)
			_count += 1
		if i > 0:
			for k in sides:
				var next := (k+1)%sides
				if i > 1:
					_surface.add_index(previous+k)
					_surface.add_index(start if tip else start+k)
					_surface.add_index(previous+next)
				if not tip:
					_surface.add_index(previous if i == 1 else previous+next)
					_surface.add_index(start+k)
					_surface.add_index(start+next)
		previous = start

func _build() -> ArrayMesh:
	_surface = SurfaceTool.new()
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var burgundy := [HIDE, SHELL, SHELL, RIM, HIDE]
	var tusk := [HIDE, RIM, BONE, BONE]
	_plate(BODY, [Vector4(0,0,-97,1),Vector4(0,0,-61,82),Vector4(0,0,15,105),
			Vector4(0,0,69,78),Vector4(0,0,98,1)], burgundy, 0.74, 12)
	_plate(BODY, [Vector4(0,73,-68,1),Vector4(0,66,-39,43),Vector4(0,63,0,52),
			Vector4(0,67,31,39),Vector4(0,66,49,1)], [HIDE,LAVA,Color("ff9870"),LAVA,HIDE], 0.85, 10, true)
	_plate(HEAD, [Vector4(0,8,-44,1),Vector4(0,0,-3,79),Vector4(0,-6,50,74),
			Vector4(0,-9,87,43),Vector4(0,-26,112,1)], [HIDE,HIDE,SHELL,HIDE,RIM], 0.82, 10)
	_plate(HEAD, [Vector4(0,77,-48,1),Vector4(0,53,8,56),Vector4(0,43,45,58),
			Vector4(0,33,77,29),Vector4(0,2,109,1)], burgundy, 0.50, 10)
	_plate(TAIL, [Vector4(0,0,-181,1),Vector4(0,7,-117,31),Vector4(0,1,-80,66),
			Vector4(0,0,-29,77),Vector4(0,0,30,1)], [BONE,RIM,HIDE,SHELL,HIDE], 0.82)
	for j in 3:
		var z := -120.0 + 36.0*j
		var r := 46.0 + 14.0*j
		_plate(TAIL, [Vector4(0,41,z-28,1),Vector4(0,23,z,r),Vector4(0,20,z+17,r),
				Vector4(0,0,z+55,1)], [RIM,SHELL,SHELL,HIDE], 0.67)
	for flank in 2:
		var s := -1.0 if flank == 0 else 1.0
		_plate(FANG+flank, [Vector4(0,0,-21,1),Vector4(12*s,-4,6,26),Vector4(15*s,2,55,16),
				Vector4(-19*s,17,104,1)], tusk, 1.25)
		for j in 2:
			var p := Vector3(s*(52-16*j), 14-11*j, 56+24*j)
			var r := 21.0-7.0*j
			_plate(HEAD, [Vector4(p.x,p.y,p.z-r*1.5,1),Vector4(p.x,p.y,p.z,r),
					Vector4(p.x,p.y,p.z+r*0.76,r*0.75),Vector4(p.x,p.y,p.z+r*1.26,1)],
					[LAVA,Color("ff7536"),Color("ffe5ac"),LAVA], 0.83, 8, true)
		for j in 3:
			var z := 47.0-46*j
			var joint := LEG + 2*(3*flank + j)
			_plate(BODY, [Vector4(114*s,46,z-75,1),Vector4(73*s,47,z-25,44),Vector4(70*s,37,z,47),
					Vector4(47*s,22,z+23,1)], [RIM,SHELL,SHELL,HIDE], 0.80)
			_plate(joint, [Vector4(0,0,-9,1),Vector4(0,0,10,19),Vector4(0,0,93,26),
					Vector4(0,0,120,24),Vector4(0,0,151,1)], burgundy, 0.95, 6)
			_plate(joint+1, [Vector4(0,0,-17,1),Vector4(0,0,14,23),Vector4(6*s,0,80,13),
					Vector4(0,0,130,0.8)], tusk, 0.9, 6)
	_surface.generate_normals()
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """
shader_type spatial;
void fragment() {
	ALBEDO = pow(COLOR.rgb, vec3(2.0));
	ROUGHNESS = mix(0.41, 0.23, COLOR.a);
	EMISSION = ALBEDO * COLOR.a * 0.92;
}"""
	_surface.set_material(mat)
	var result := _surface.commit()
	_surface = null
	return result
