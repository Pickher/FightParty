extends Node3D
## One burst per fatal guard. Only the unit's actual HP drives the repair flare.
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const Shatter = preload("res://scripts/visuals/herc_recovery.gdshader")
const DURATION := .67
const AZURE := Color(.015,.41,1.)
const ICE := Color(.45,.95,1.)
static var _plates: ArrayMesh
var _field := ShaderMaterial.new()
var _ions := Trails.new()
var _seed: float

# Dual of a subdivided icosahedron. Each glass tile rotates around its own
# centre, stored in NORMAL. Perimeter coordinates keep the fan seams invisible.
static func _tiles() -> ArrayMesh:
	var poles: Array[Vector3] = []
	for a in [-1.,1.]:
		for b in [-1.618034,1.618034]:
			for p in [Vector3(0,a,b),Vector3(a,b,0),Vector3(b,0,a)]:
				poles.append(p.normalized())
	var edges := {}
	var centers := poles.duplicate()
	for i in poles.size():
		for j in i:
			if poles[i].dot(poles[j]) > .4:
				edges[Vector2i(j,i)] = centers.size()
				centers.append((poles[i]+poles[j]).normalized())
	var faces: Array[PackedVector3Array] = []
	for p in centers:
		faces.append(PackedVector3Array())
	for edge in edges:
		var a: int = edge.x
		var b: int = edge.y
		for c in range(b+1,poles.size()):
			if not edges.has(Vector2i(a,c)) or not edges.has(Vector2i(b,c)):
				continue
			var x: int = edges[edge]
			var y: int = edges[Vector2i(b,c)]
			var z: int = edges[Vector2i(a,c)]
			for triangle in [[a,x,z],[b,y,x],[c,z,y],[x,y,z]]:
				var corner := Vector3.ZERO
				for v in triangle:
					corner += centers[v]
				for v in triangle:
					faces[v].append(corner.normalized())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in centers.size():
		var n: Vector3 = centers[i]
		var u := n.cross(Vector3.UP if absf(n.y)<.95 else Vector3.RIGHT).normalized()
		var w := n.cross(u)
		var angles := {}
		for p in faces[i]:
			angles[atan2(p.dot(w),p.dot(u))] = p
		var order := angles.keys()
		order.sort()
		for j in order.size():
			var tri := [n,angles[order[j]],angles[order[j-1]]]
			for k in 3:
				st.set_normal(n)
				st.set_uv(Vector2(0. if k==0 else 1.,float(i)))
				st.add_vertex(tri[k])
	return st.commit()

func setup(id: int) -> void:
	if not _plates:
		_plates = _tiles()
	_seed = fposmod(id*2.399963,TAU)
	_field.shader = Shatter
	_field.set_shader_parameter("seed",_seed)
	var cover := MeshInstance3D.new()
	cover.mesh = _plates
	cover.material_override = _field
	cover.extra_cull_margin = 1.4
	cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cover)
	add_child(_ions)
	_ions.setup(60)
	position.y = .67

func sample(age: float, health: float) -> void:
	visible = age >= 0. and age < DURATION
	if not visible:
		return
	_field.set_shader_parameter("age",age)
	_ions.begin()
	var pulse := smoothstep(.0,.045,age)*(1.-smoothstep(.05,.19,age))
	_ions.glow(Vector3.ZERO,Vector3(1.28,1.02,1.28),Color(AZURE,.86*pulse))
	_ions.glow(Vector3.ZERO,Vector3(.97,.8,.97),Color(ICE,.39*pulse))
	for i in 34:
		var a := i*2.399963+_seed
		var u := (age-.03-.046*absf(cos(a*11.)))/(.34+.12*sin(a*4.5))
		if u<=0. or u>=1.:
			continue
		var dir := Vector3(cos(a),.19+.75*cos(7.*a),sin(a)).normalized()
		var at := dir*(.74+(.56+.39*cos(a*5.))*(1.-pow(1.-u,3.)))
		at.y -= .44*u*u
		_ions.streak(at-dir*(.069+.24*(1.-u)),at,.044*(1.-u*.65),Color(ICE,1.-u*u))
	# Fine inward, rising motes follow the outward fracture.
	for i in 18:
		var a := i*2.399963-_seed
		var u := (age-.072-.146*absf(sin(a*3.)))/.424
		if u<=0. or u>=1.:
			continue
		var v := Vector3(cos(a+u),0.,sin(a+u))*(.86-.59*u)
		v.y = -.59+1.16*u
		_ions.streak(v,v+Vector3.UP*.21,.051,Color(AZURE.lerp(ICE,health),sin(PI*u)))
	_ions.finish()
