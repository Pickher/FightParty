extends RefCounted
## Local metres relative to the cargo floor at the instant of the hit.
## The rollover keeps the vehicle whole. The airborne blast frees both
## launchers and the front and rear tread assemblies on the far flank.
const HEIGHT := 4.
const HIT := .82
const SPEED := 3.
const IMPACT := Vector3(2.362,-HEIGHT,2.507)
const G := 9.81
const COM := Vector3(0.,1.15,0.)
const ROLL := .40
const PIVOTS := [Vector3(-1.065,2.08,-.78),Vector3(1.065,2.08,-.78),
		Vector3(1.16,.53,.98),Vector3(1.16,.53,-1.)]
# Horizontal launch velocity, flight time and angular travel per piece.
const THROW := [Vector3(-.68,0.,2.17),Vector3(2.77,0.,-.19),
		Vector3(3.92,0.,2.82),Vector3(3.86,0.,2.17)]
const AIR := [1.09,1.13,.91,.84]
const SPIN := [Vector2(-1.36,3.16),Vector2(1.49,-4.62),
		Vector2(.51,-4.68),Vector2(-.82,-3.24)]

static var _ground := PackedFloat32Array()
static var _parts: Array[ArrayMesh] = []
var _debris: Array[MeshInstance3D] = []
var _paint: StandardMaterial3D
var _light := 1.

func setup(vehicle: Node3D) -> void:
	var hull := vehicle.get_node("Breaker") as MeshInstance3D
	_paint = hull.get_active_material(0).duplicate()
	_light = _paint.emission_energy_multiplier
	if _parts.is_empty(): _split(hull.mesh)
	hull.mesh = _parts[0]
	hull.set_surface_override_material(0,_paint)
	for i in PIVOTS.size():
		var part := MeshInstance3D.new()
		part.mesh = _parts[i+1]
		part.set_surface_override_material(0,_paint)
		vehicle.add_child(part)
		_debris.append(part)
	set_damage(0.)

func set_damage(heat: float) -> void:
	_paint.albedo_color = Color.WHITE.lerp(Color(.31,.22,.18),heat)
	_paint.emission_energy_multiplier = _light*(1.-smoothstep(0.,.35,heat))
	for part in _debris: part.transform = Transform3D.IDENTITY

## Include the added belly rail when the outer track is torn away.
## At rest the rail and the surviving tread both support the wreck.
func _support(roll: float) -> float:
	var s := sin(roll)
	var c := cos(roll)
	var frame := maxf(-.924022*s,.538*s-.16*c)
	return maxf(frame,maxf(.776179*s-.279267*c,1.162213*s-.344972*c))

func pose(t: float) -> Transform3D:
	if t<=0.: return Transform3D.IDENTITY
	var age := maxf(0.,t-HIT)
	var q := minf(1.,t/HIT)
	var brake := minf(1.,age/.20)
	var travel := HIT*q+.20*brake*(1.-.5*brake)
	var roll := ROLL*q
	if age>0.:
		roll = lerpf(ROLL,atan(.16/(.924022+.538)),smoothstep(0.,.19,age))-.067*sin(PI*clampf((age-.19)/.23,0.,1.))
	var spin := Basis(Vector3.UP,.29*q+.07*smoothstep(0.,.34,age))*Basis(Vector3.BACK,-roll)
	var p := Vector3(1.9,0.,SPEED)*travel+COM-spin*COM
	if t<HIT:
		# The centre follows a parabola, initial vertical velocity -0.8 m/s.
		var drop := -HEIGHT+_support(ROLL)-COM.y*(1.-cos(ROLL))
		p.y += drop*q+.5*G*t*(HIT-t)
	else:
		var bounce := minf(1.,age/.24)
		p.y = -HEIGHT+_support(roll)+.27*bounce*(1.-bounce)
	return Transform3D(spin,p)

func sample(t: float) -> void:
	set_damage(smoothstep(.0,.41,t))
	if t<=0.: return
	var local := pose(t).affine_inverse()
	for i in _debris.size():
		_debris[i].transform = local*_ejected(i,t)

func _spin(i: int, u: float) -> Basis:
	var rotation: Vector2 = SPIN[i]*u
	return Basis(Vector3.UP,rotation.x)*Basis(Vector3.BACK,rotation.y)

func _ejected(i: int, t: float) -> Transform3D:
	var pivot: Vector3 = PIVOTS[i]
	var flight: float = AIR[i]
	var air := minf(flight,t)
	var frac := air/flight
	var skid := clampf((t-flight)/.22,0.,1.)
	var center: Vector3 = pivot+THROW[i]*(air+.22*skid*(1.-.5*skid))
	center.y = lerpf(pivot.y,_ground[i],frac)+.5*G*air*(flight-air)+.36*skid*(1.-skid)
	var spin := _spin(i,frac)
	return Transform3D(spin,center-spin*pivot)

## Fracture along the launcher diagonals and under the track fairings.
## Retain the GLB's original UVs and normals, and cap each torn surface.
func _split(mesh: Mesh) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tris: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var groups: Array[PackedInt32Array] = [PackedInt32Array()]
	var seams: Array[Dictionary] = []
	for i in PIVOTS.size():
		groups.append(PackedInt32Array())
		seams.append({})
	for i in range(0,tris.size(),3):
		var a := tris[i]
		var b := tris[i+1]
		var c := tris[i+2]
		var mid := (vertices[a]+vertices[b]+vertices[c])/3.
		var part := 0
		if absf(mid.x)>.60 and absf(mid.x)+mid.y>2.66 and mid.y>1.65 and mid.z<.026:
			part = 1 if mid.x<0. else 2
		elif mid.x>.76 and mid.y<.91 and absf(mid.z)>.12:
			part = 3 if mid.z>0. else 4
		if part>0:
			for j in 3:
				var start := vertices[tris[i+j]]
				var end := vertices[tris[i+(j+1)%3]]
				if not seams[part-1].erase([end,start]):
					seams[part-1][[start,end]] = true
		groups[part].append(a)
		groups[part].append(b)
		groups[part].append(c)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("382d29")
	metal.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in groups.size():
		var piece := ArrayMesh.new()
		arrays[Mesh.ARRAY_INDEX] = groups[i]
		piece.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		if i>0:
			var pivot: Vector3 = PIVOTS[i-1]
			var end := _spin(i-1,1.)
			var floor_y := -HEIGHT
			for index in groups[i]:
				floor_y = maxf(floor_y,-HEIGHT-(end*(vertices[index]-pivot)).y)
			_ground.append(floor_y)
		var cap := SurfaceTool.new()
		cap.begin(Mesh.PRIMITIVE_TRIANGLES)
		cap.set_material(metal)
		for j in seams.size():
			if i>0 and i!=j+1: continue
			var center := Vector3(-.82 if j==0 else .82,1.82,-.76) if j<2 else Vector3(.91,.78,PIVOTS[j].z)
			for edge in seams[j]:
				cap.add_vertex(center)
				cap.add_vertex(edge[0])
				cap.add_vertex(edge[1])
		cap.generate_normals()
		cap.commit(piece)
		_parts.append(piece)
