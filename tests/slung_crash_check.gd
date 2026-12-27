extends SceneTree
## Isolated pose checks only. There is no battle scene or physics loop.
const Crash := preload("res://scripts/visuals/assault/slung_crash.gd")
var failures: Array[String] = []
var points := {}

func _initialize() -> void:
	call_deferred("_check")

func _expect(condition: bool, message: String) -> void:
	if not condition and not failures.has(message): failures.append(message)

func _clearance(part: Node3D) -> float:
	var lo := INF
	for mesh in part.find_children("*","MeshInstance3D",true,false):
		if not mesh.is_visible_in_tree(): continue
		if not points.has(mesh):
			# Detached pods share a vertex buffer with the chassis. Test
			# only vertices used by this fragment, including its end cap.
			var used := {}
			for surface in mesh.mesh.get_surface_count():
				var arrays: Array = mesh.mesh.surface_get_arrays(surface)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var indices = arrays[Mesh.ARRAY_INDEX]
				if indices==null:
					for v in vertices: used[v] = true
				else:
					for j in indices: used[vertices[j]] = true
			points[mesh] = PackedVector3Array(used.keys())
		var frame: Transform3D = mesh.global_transform
		var vertices: PackedVector3Array = points[mesh]
		for v in vertices:
			lo = minf(lo,(frame*v).y)
	return lo

func _check() -> void:
	var wreck := Crash.new()
	root.add_child(wreck)
	wreck.setup()
	var tank_floor := INF
	var rack_floor := INF
	var snapshot: Array[Transform3D] = []
	for i in range(-60,181):
		var t := i/60.
		wreck.sample(t)
		var tank_y := _clearance(wreck.vehicle)
		var rack_y := _clearance(wreck.rack)
		tank_floor = minf(tank_floor,tank_y)
		rack_floor = minf(rack_floor,rack_y)
		if t<0.:
			var mounted := wreck.rack.transform.affine_inverse()*wreck.vehicle.transform
			_expect(mounted.origin.is_equal_approx(Crash.LOAD-Vector3.UP*Crash.BELLY),"Slipped before release")
		if i==0: _expect(wreck.vehicle.position.is_equal_approx(Crash.LOAD),"Popped at release")
		if t<Crash.Fall.HIT: _expect(tank_y>0.,"Premature track contact")
		if i==42: _expect(absf(tank_y)<.004,"Missing first impact")
		if t>1.62:
			_expect(absf(rack_y)<.016,"Detached rack floating")
			_expect(absf(tank_y)<.004,"Tracks floating")
			_expect(wreck.vehicle.position.distance_to(wreck.plane.position)>7.,"Overlapping wrecks")
		snapshot.append(wreck.vehicle.transform)
		snapshot.append(wreck.rack.transform)
		snapshot.append(wreck.plane.transform*wreck.plane.craft.transform*wreck.plane.craft.hull_frame())
	_expect(tank_floor>-.003,"Buried vehicle")
	_expect(rack_floor>-.005,"Buried rack")
	for i in range(180,-61,-1):
		wreck.sample(i/60.)
		var hull := wreck.plane.transform*wreck.plane.craft.transform*wreck.plane.craft.hull_frame()
		_expect(hull.is_equal_approx(snapshot.pop_back()),"Hull drift on reverse")
		_expect(wreck.rack.transform.is_equal_approx(snapshot.pop_back()),"Rack drift on reverse")
		_expect(wreck.vehicle.transform.is_equal_approx(snapshot.pop_back()),"Vehicle drift on reverse")
	print("Loaded crash: 482 poses, vehicle min ",tank_floor,", rack min ",rack_floor,", failures ",failures.size())
	for issue in failures: push_error(issue)
	wreck.free()
	quit(int(not failures.is_empty()))
