extends Node3D
## Four independent belts on the original 4 m Breaker. Local +Z is forward.
## Integrate neither the road nor the turn here. Absolute inputs allow scrubbing.
const CENTRES := [Vector2(-1.49,-.802),Vector2(.646,1.422)]
const HUBS := [-1.436,-.863,.698,1.302]
const SHOES := 20
const RADIUS := .365
const HEIGHT := .430
const GAUGE := 1.148
const PUFFS := 9
static var _shoe_mesh: ArrayMesh
static var _wheel_mesh: ArrayMesh
static var _puff_mesh: QuadMesh
var _belts := MultiMesh.new()
var _wheels := MultiMesh.new()
var _dust := MultiMesh.new()
var _last_distance := INF
var _last_turn := INF

func setup() -> void:
	if not _shoe_mesh:
		_shoe_mesh = _make_shoe()
		_wheel_mesh = _make_hub()
		_puff_mesh = QuadMesh.new()
		_puff_mesh.material = ShaderMaterial.new()
		_puff_mesh.material.shader = preload("res://scripts/visuals/assault/breaker_tracks_dust.gdshader")
	_batch(_belts,_shoe_mesh,4*SHOES)
	# Periodic worn shoes make the direction readable even when a step
	# advances by close to one complete link at the display frame rate.
	for i in 4*SHOES:
		var shade := 1. if i%5==0 else (.58 if i%5==1 else .8)
		_belts.set_instance_color(i,Color(shade,shade,shade))
	_batch(_wheels,_wheel_mesh,8)
	_batch(_dust,_puff_mesh,2*PUFFS)
	sample(0.,0.,0.,0.)

func _batch(group: MultiMesh, mesh: Mesh, n: int) -> void:
	group.transform_format = MultiMesh.TRANSFORM_3D
	group.mesh = mesh
	group.use_colors = group!=_wheels
	group.instance_count = n
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = group
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if group==_dust: batch.custom_aabb = AABB(Vector3(-4.,-1.,-8.),Vector3(8.,4.,16.))
	add_child(batch)

func sample(distance: float, speed: float, turn: float, time: float) -> void:
	if _last_distance!=distance or _last_turn!=turn:
		_last_distance = distance
		_last_turn = turn
		for i in 4:
			var side := -1. if i<2 else 1.
			# Rotation about +Y shortens the path travelled on +X.
			var travel := distance-side*GAUGE*turn
			var pair: Vector2 = CENTRES[i%2]
			var length := pair.y-pair.x
			for j in 2:
				var hub: float = HUBS[2*(i%2)+j]
				var centre := Vector3(side*1.44,.405,hub)
				var spin := Basis(Vector3.RIGHT,travel/.297+.91*i+j)
				if side<0.: spin *= Basis(Vector3.UP,PI)
				_wheels.set_instance_transform(2*i+j,Transform3D(spin,centre))
			var loop := 2.*length+TAU*RADIUS
			var step := loop/SHOES
			for j in SHOES:
				var s := fposmod(travel+j*step+.091*i,loop)
				var theta := 0.
				var z := pair.x
				if s<length:
					z += s
				elif s<length+PI*RADIUS:
					z = pair.y
					theta = (s-length)/RADIUS
				elif s<2.*length+PI*RADIUS:
					z = pair.y-(s-length-PI*RADIUS)
					theta = PI
				else:
					theta = PI+(s-2.*length-PI*RADIUS)/RADIUS
				var axis := Basis(Vector3.RIGHT,theta)
				var pos := Vector3(side*GAUGE,HEIGHT,z)+axis.y*RADIUS
				var shoe := Transform3D(axis.scaled_local(Vector3(1.,1.,step/.18)),pos)
				_belts.set_instance_transform(i*SHOES+j,shoe)
	_drift(speed,time)

func _drift(speed: float, time: float) -> void:
	var weight := smoothstep(.16,4.6,absf(speed))
	_dust.visible_instance_count = 0 if weight<.001 else PUFFS*2
	if weight<.001: return
	for i in PUFFS*2:
		var side := -1. if i<PUFFS else 1.
		var age := fposmod(time/.64+i/float(PUFFS)+side*.023,1.)
		var width := .48+age*(.91+.23*sin(i*5.6))
		var p := Vector3(side*(GAUGE+age*(.52+.32*sin(i*4.2))),.095+.29*age,-signf(speed)*(1.60+age*absf(speed)*.56))
		var scale := Basis.from_scale(Vector3(width*1.3,width*.86,width))
		_dust.set_instance_transform(i,Transform3D(scale,p))
		var density := weight*smoothstep(0.,.12,age)*(1.-smoothstep(.15,1.,age))
		_dust.set_instance_color(i,Color(.64,.57,.51,.24*density))

static func _finish(st: SurfaceTool) -> ArrayMesh:
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = false
	paint.metallic = .37
	paint.roughness = .56
	st.set_material(paint)
	st.generate_normals()
	st.index()
	return st.commit()

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for p in [a,b,c,a,c,d]: st.add_vertex(p)

static func _make_shoe() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	# Cross section in (radial, along belt), with a narrow traction rib.
	var points := [Vector2(-.051,-.068),Vector2(.033,-.081),Vector2(.046,-.067),
		Vector2(.046,-.029),Vector2(.057,-.02),Vector2(.057,.02),
		Vector2(.046,.029),Vector2(.046,.067),Vector2(.033,.081),Vector2(-.051,.068)]
	for j in points.size():
		var p: Vector2 = points[j]
		var q: Vector2 = points[(j+1)%points.size()]
		var a := Vector3(-.314,p.x,p.y)
		var b := Vector3(-.314,q.x,q.y)
		var width := Vector3.RIGHT*.628
		st.set_color(Color("676972") if j in [1,3,4,5,7] else Color("2d3038"))
		_quad(st,a,a+width,b+width,b)
		for side in [-1.,1.]:
			var x: float = side*.314
			st.set_color(Color("51535b") if j in [1,2,3,4,5,6,7] else Color("30333d"))
			st.add_vertex(Vector3(x,0.,0.))
			st.add_vertex(Vector3(x,p.x,p.y) if side<0. else Vector3(x,q.x,q.y))
			st.add_vertex(Vector3(x,q.x,q.y) if side<0. else Vector3(x,p.x,p.y))
	return _finish(st)

static func _make_hub() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var profile := [Vector2(.012,.214),Vector2(.045,.203),Vector2(.048,.172),
		Vector2(.035,.151),Vector2(.035,.085),Vector2(.058,.064),Vector2(.058,0.)]
	for i in 16:
		var a := Vector3.UP.rotated(Vector3.RIGHT,TAU*i/16.)
		var b := Vector3.UP.rotated(Vector3.RIGHT,TAU*(i+1)/16.)
		for j in profile.size()-1:
			var v: Vector2 = profile[j]
			var w: Vector2 = profile[j+1]
			var paint := Color("44464e")
			if j in [0,1,4]: paint = Color("90929a")
			if j==3 and i%4<2: paint = Color("696d73")
			if j==3 and i<2: paint = Color("ed8f51")
			st.set_color(paint)
			_quad(st,Vector3.RIGHT*v.x+a*v.y,Vector3.RIGHT*w.x+a*w.y,
				Vector3.RIGHT*w.x+b*w.y,Vector3.RIGHT*v.x+b*v.y)
	return _finish(st)
