extends SceneTree
## Sweep the paired 3D actors and the hatch in isolation, including accidental
## backward seeks. Does not load match state or instantiate units.
const Boarding := preload("res://tools/art/assault/boarding.gd")
var stage := Boarding.new()
var issues: Array[String] = []
var min_clearance := 0.
var min_spacing := INF
var samples := 0

func _initialize() -> void:
	call_deferred("_check")

func _expect(condition: bool, reason: String) -> void:
	if not condition and not issues.has(reason): issues.append(reason)

func _height(z: float) -> float:
	return Boarding.HINGE.y*clampf(inverse_lerp(Boarding.TOE.z,Boarding.HINGE.z,z),0.,1.)

func _sweep(enter: bool) -> void:
	var duration := Boarding.BOARD_DURATION if enter else Boarding.EXIT_DURATION
	var crossed := [0,0,0]
	for n in range(roundi(60.*duration)+1):
		stage.sample(enter,n/60.)
		samples += 1
		_expect(stage.door*stage.lift<.0001,"ramp open in flight")
		for i in stage.crew.size():
			var soldier := stage.crew[i]
			if not soldier.visible: continue
			var p := soldier.position
			_expect(p.is_finite() and p.y-_height(p.z)>=-.0001 and p.y-_height(p.z)<.06,"root off floor")
			for j in i:
				if stage.crew[j].visible:
					min_spacing = minf(min_spacing,p.distance_to(stage.crew[j].position))
			if p.z<Boarding.TOE.z-.55: continue
			if p.z<Boarding.HINGE.z+.65:
				_expect(stage.door>.99,"stepped onto moving ramp")
			_expect(absf(p.x)<.14,"walked off deck")
			if p.z>Boarding.TOE.z and p.z<Boarding.HINGE.z:
				crossed[i] += 1
			var skeleton := soldier.skeleton
			for bone in ["BootL","BootR"]:
				var foot := skeleton.global_transform*skeleton.get_bone_global_pose(skeleton.find_bone(bone))
				for sole in [Vector3(-.0842,-.163,0),Vector3(.1773,-.163,0),Vector3(.2398,-.1474,0)]:
					var point: Vector3 = foot*sole
					min_clearance = minf(min_clearance,point.y-_height(point.z))
	_expect(crossed.min()>65,"missing crew member on ramp")
	for soldier in stage.crew:
		_expect(soldier.visible!=enter,"wrong endpoint visibility")
	_expect(stage.door<.001 and is_equal_approx(stage.lift,float(enter)),"invalid landing state")

func _check() -> void:
	root.add_child(stage)
	stage.setup()
	_sweep(true)
	_sweep(false)
	stage.sample(true,1.21)
	var crew_start := stage.crew[0].position
	stage.sample(false,7.75)
	stage.sample(true,1.21)
	_expect(stage.crew[0].position.is_equal_approx(crew_start),"nondeterministic seek")
	_expect(min_spacing>1.3,"intersecting crew")
	_expect(min_clearance>-.001,"sole cutting through ramp")
	print("Boarding samples ",samples,", minimum spacing ",min_spacing,", boot clearance ",min_clearance,", failures ",issues.size())
	for reason in issues: push_error(reason)
	quit(0 if issues.is_empty() else 1)
