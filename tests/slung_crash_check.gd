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

func _check_hinge(wreck: Crash) -> void:
	# The two surviving chains must keep the same length while the free
	# side drops. Measure both moving anchors, including the last frame.
	var last := 1.
	for i in 65:
		wreck.sample(i*.01)
		for z in Crash.Carrier.Rack.STATIONS:
			var top := wreck.rack.transform*Vector3(1.46,-.27,z-.28)
			var bolt := wreck.vehicle.transform*Vector3(1.46,1.37,z)
			_expect(absf(top.distance_to(bolt)-2.51)<.002,"Surviving chain stretched")
		_expect(wreck.vehicle.basis.y.y<=last,"Rollover reversed on the pivot")
		last = wreck.vehicle.basis.y.y
	_expect(last>.12 and last<.26,"Vehicle did not hang on its side")
	var t := Crash.Roll.RELEASE
	var left := wreck.roll.pose(t-.001)
	var mid := wreck.roll.pose(t)
	var right := wreck.roll.pose(t+.001)
	for p in [Crash.Roll.COM,Crash.Roll.ANCHOR,-Crash.Roll.ANCHOR]:
		var before: Vector3 = (mid*p-left*p)*1000.
		var after: Vector3 = (right*p-mid*p)*1000.
		_expect(before.distance_to(after)<.1,"Velocity jumped at second break")
	wreck.sample(wreck.roll.hit)
	_expect(wreck.vehicle.basis.y.y<-.99 and absf(wreck.roof_hit.y)<.002,"Roof missed ground")
	_expect(absf(_clearance(wreck.vehicle))<.003,"Missing roof contact")

func _check_clip(wreck: Crash, blast: bool) -> void:
	var tank_floor := INF
	var rack_floor := INF
	var impact := Crash.Fall.HIT if blast else wreck.roll.hit
	var snapshot: Array[Transform3D] = []
	for i in range(-90,211):
		var t := i/60.
		wreck.sample(t,blast)
		var tank_y := _clearance(wreck.vehicle)
		tank_floor = minf(tank_floor,tank_y)
		rack_floor = minf(rack_floor,_clearance(wreck.rack))
		if t<=0.:
			var mounted := wreck.rack.transform.affine_inverse()*wreck.vehicle.transform
			var locked := Transform3D(Basis.IDENTITY,Crash.LOAD-Vector3.UP*Crash.BELLY)
			_expect(mounted.is_equal_approx(locked),"Vehicle slipped before release")
		if i==0: _expect(wreck.vehicle.position.is_equal_approx(Crash.LOAD),"Popped at release")
		if t<impact: _expect(tank_y>0.,"Premature ground contact")
		if i==18:
			for part in wreck.tank._debris:
				_expect((part.position.length()>.1)==blast,"Unexpected airborne separation")
		if t>impact+.6:
			_expect(absf(tank_y)<.004,"Vehicle floating")
			if not blast: _expect(wreck.vehicle.basis.y.y<-.90,"Vehicle did not settle upside down")
		if t>2.5:
			_expect(wreck.vehicle.position.distance_to(wreck.plane.position)>7.,"Overlapping wrecks")
		snapshot.append(wreck.vehicle.transform)
		snapshot.append(wreck.rack.transform)
		snapshot.append(wreck.plane.transform*wreck.plane.craft.transform*wreck.plane.craft.hull_frame())
	_expect(tank_floor>-.003,"Buried vehicle")
	_expect(rack_floor>-.005,"Buried rack")
	for i in range(210,-91,-1):
		wreck.sample(i/60.,blast)
		var hull := wreck.plane.transform*wreck.plane.craft.transform*wreck.plane.craft.hull_frame()
		_expect(hull.is_equal_approx(snapshot.pop_back()),"Hull drift on reverse")
		_expect(wreck.rack.transform.is_equal_approx(snapshot.pop_back()),"Rack drift on reverse")
		_expect(wreck.vehicle.transform.is_equal_approx(snapshot.pop_back()),"Vehicle drift on reverse")
	print("Airburst" if blast else "Rollover",": 602 poses, vehicle min ",tank_floor,", beam min ",rack_floor)

func _check() -> void:
	var wreck := Crash.new()
	root.add_child(wreck)
	wreck.setup()
	_check_clip(wreck,true)
	_check_hinge(wreck)
	_check_clip(wreck,false)
	for issue in failures: push_error(issue)
	wreck.free()
	quit(int(not failures.is_empty()))
