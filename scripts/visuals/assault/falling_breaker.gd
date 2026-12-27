extends RefCounted
## Cargo root poses are offsets from the instant the four clamps shear.
## The owner applies pose(t) to the release frame. Sampling is reversible.
const HEIGHT := 2.60
const HIT := .70
const SPEED := 4.7
const G := 9.81
const PITCH := .13864
const POD := Vector3(1.065,2.08,-.78)
const SNAP := [HIT+.135,HIT+.215]
static var _ground := PackedFloat32Array()
static var _parts: Array[ArrayMesh] = []
var _pods: Array[MeshInstance3D] = []
var _paint: StandardMaterial3D
var _light := 1.

func setup(vehicle: Node3D) -> void:
	var hull := vehicle.get_node("Breaker") as MeshInstance3D
	_paint = hull.get_active_material(0).duplicate()
	_light = _paint.emission_energy_multiplier
	if _parts.is_empty(): _split(hull.mesh)
	hull.mesh = _parts[0]
	hull.set_surface_override_material(0,_paint)
	for i in 2:
		var pod := MeshInstance3D.new()
		pod.mesh = _parts[i+1]
		pod.set_surface_override_material(0,_paint)
		vehicle.add_child(pod)
		_pods.append(pod)
	sample(0.)

func pose(t: float) -> Transform3D:
	if t<=0.: return Transform3D.IDENTITY
	var d := t-HIT
	var q := minf(1.,t/HIT)
	var yaw := .13*q*q
	var pitch := PITCH*q
	var p := Vector3(.45*q*q,-.5*G*t*t,SPEED*t)
	if d>=0.:
		# The front track touches first. The rear slams down, rebounds
		# once and drags the damaged hull into a short skid.
		pitch = PITCH*maxf(0.,1.-d/.105)-.043*sin(PI*clampf((d-.105)/.185,0.,1.))
		var bounce := clampf((d-.105)/.185,0.,1.)
		var support := maxf(maxf(1.41684*sin(pitch),1.54004*sin(pitch)-.01643*cos(pitch)),-1.46613*sin(pitch))
		p.y = -HEIGHT+support+.167*bounce*(1.-bounce)
		var skid := minf(1.,d/.79)
		p.x += 1.30*skid*(.79+skid*(1.42-1.21*skid))
		var brake := minf(1.,d/.72)
		p.z = SPEED*(HIT+.72*brake*(1.-.5*brake))
		yaw += .39*smoothstep(0.,.64,d)
	return Transform3D(Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,pitch),p)

func sample(t: float) -> void:
	var age := t-HIT
	var heat := smoothstep(.065,.36,age)
	_paint.albedo_color = Color.WHITE.lerp(Color(.37,.25,.195),heat)
	_paint.emission_energy_multiplier = _light*(1.-smoothstep(.03,.135,age))
	var local := pose(t).affine_inverse()
	for i in 2:
		var when: float = SNAP[i]
		_pods[i].transform = Transform3D.IDENTITY if t<=when else local*_ejected(i,when,t-when)

## In the release frame, both pods retain some forward speed. The
## damaged left mount gives first, then the other breaks free.
func _spin(i: int, start: Basis, u: float) -> Basis:
	var side := -1. if i==0 else 1.
	return Basis(Vector3.UP,side*.63*u)*Basis(Vector3.BACK,side*1.60*u)*start

func _pivot(i: int) -> Vector3:
	return Vector3(-POD.x if i==0 else POD.x,POD.y,POD.z)

func _ejected(i: int, when: float, age: float) -> Transform3D:
	var pivot := _pivot(i)
	var release := pose(when)
	var start := release*pivot
	var travel := Vector3(-1.24,0.,1.30) if i==0 else Vector3(3.02,0.,1.04)
	var flight := .65 if i==0 else .60
	var t := minf(age,flight)
	var u := t/flight
	var skid := clampf((age-flight)/.17,0.,1.)
	var position := start+travel*(u+.105*skid*(2.-skid))
	var spin := _spin(i,release.basis,u)
	position.y = lerpf(start.y,_ground[i],u)+.5*G*t*(flight-t)+.14*skid*(1.-skid)
	return Transform3D(spin,position-spin*pivot)

## The original GLB is a single continuous surface. Split its indices
## once at the two diagonal launcher mounts, keeping the exact original
## UVs, normals and tangents. Close both sides of each exposed joint.
func _split(mesh: Mesh) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tris: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var groups := [PackedInt32Array(),PackedInt32Array(),PackedInt32Array()]
	var seams := [{},{}]
	for i in range(0,tris.size(),3):
		var a := tris[i]
		var b := tris[i+1]
		var c := tris[i+2]
		var mid := (points[a]+points[b]+points[c])/3.
		var part := 0
		if absf(mid.x)>.60 and absf(mid.x)+mid.y>2.66 and mid.y>1.65 and mid.z<.026:
			part = 1 if mid.x<0. else 2
			for j in 3:
				var start := points[tris[i+j]]
				var end := points[tris[i+(j+1)%3]]
				if not seams[part-1].erase([end,start]):
					seams[part-1][[start,end]] = true
		groups[part].append(a)
		groups[part].append(b)
		groups[part].append(c)
	for i in 3:
		var piece := ArrayMesh.new()
		arrays[Mesh.ARRAY_INDEX] = groups[i]
		piece.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		if i>0:
			# Precompute each launcher's resting height from the rotated
			# mesh, including the off-centre socket at the fracture.
			var pivot := _pivot(i-1)
			var end := _spin(i-1,pose(SNAP[i-1]).basis,1.)
			var floor_y := -HEIGHT
			for index in groups[i]:
				floor_y = maxf(floor_y,-HEIGHT-(end*(points[index]-pivot)).y)
			_ground.append(floor_y)
		var cap := SurfaceTool.new()
		cap.begin(Mesh.PRIMITIVE_TRIANGLES)
		var metal := StandardMaterial3D.new()
		metal.albedo_color = Color("382d29")
		metal.cull_mode = BaseMaterial3D.CULL_DISABLED
		cap.set_material(metal)
		for j in 2:
			if i>0 and i!=j+1: continue
			var center := Vector3(-.82 if j==0 else .82,1.82,-.76)
			for edge in seams[j]:
				cap.add_vertex(center)
				cap.add_vertex(edge[0])
				cap.add_vertex(edge[1])
		cap.generate_normals()
		cap.commit(piece)
		_parts.append(piece)
