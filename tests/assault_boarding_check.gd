extends SceneTree
## Sweep the paired 3D actors and the hatch in isolation, including backward
## seeks. Does not load match state or instantiate units.
const Boarding := preload("res://scripts/visuals/assault/boarding.gd")
const SiegeRelease := preload("res://scripts/visuals/assault/siege_release.gd")
const Flight := preload("res://scripts/visuals/assault/deployment.gd")
const FPS := 60.
const HEADROOM := Boarding.Ship.HEADROOM*Boarding.SIZE
const CLEAR_WIDTH := Boarding.Ship.CLEAR_WIDTH*Boarding.SIZE
# Extrema of the skinned cabin and incline poses, including the held carbine.
const HELMET_ABOVE_HEAD := .27
const HALF_SPAN := .43
var stage := Boarding.new()
var issues: Array[String] = []
var min_clearance := 0.
var min_spacing := INF
var samples := 0
var first_crossing := -1.

func _initialize() -> void:
	call_deferred("_check")

func _expect(condition: bool, reason: String) -> void:
	if not condition and not issues.has(reason): issues.append(reason)

func _height(z: float) -> float:
	return Boarding.HINGE.y*clampf(inverse_lerp(Boarding.TOE.z,Boarding.HINGE.z,z),0.,1.)

func _check_fit(skeleton: Skeleton3D, p: Vector3) -> void:
	if p.z>=Boarding.HINGE.z-.65:
		var head := skeleton.global_transform*skeleton.get_bone_global_pose(skeleton.find_bone("Head"))
		_expect(head.origin.y+HELMET_ABOVE_HEAD < Boarding.HINGE.y+HEADROOM,"helmet through cabin ceiling")
		_expect(absf(p.x)+HALF_SPAN < CLEAR_WIDTH*.5,"shoulder or rifle outside hatch")
	for bone in ["BootL","BootR"]:
		var foot := skeleton.global_transform*skeleton.get_bone_global_pose(skeleton.find_bone(bone))
		for sole in [Vector3(-.0998,-.1591,0),Vector3(-.0842,-.163,0),Vector3(.1773,-.163,0),
				Vector3(.2281,-.1552,0),Vector3(.2398,-.1474,0)]:
			var point: Vector3 = foot*sole
			min_clearance = minf(min_clearance,point.y-_height(point.z))

func _sweep(enter: bool) -> void:
	var duration := Boarding.BOARD_DURATION if enter else Boarding.EXIT_DURATION
	var crossed := [0,0,0]
	var order: Array[int] = []
	var previous := -1
	for n in range(ceili(FPS*duration)+1):
		stage.sample(enter,minf(n/FPS,duration))
		samples += 1
		_expect(stage.door*stage.lift<.0001,"ramp open in flight")
		var occupant := -1
		for i in stage.crew.size():
			var soldier := stage.crew[i]
			if n==0: _expect(soldier.visible==enter,"wrong initial visibility")
			if not soldier.visible: continue
			var p := soldier.position
			_expect(p.is_finite() and p.y-_height(p.z)>=-.0001 and p.y-_height(p.z)<.06,"root off floor")
			for j in i:
				if stage.crew[j].visible:
					min_spacing = minf(min_spacing,p.distance_to(stage.crew[j].position))
			# Reserve the cabin and the entire ramp, including a boot-length at the toe.
			if p.z<Boarding.TOE.z-.55: continue
			_expect(occupant==-1,"two soldiers in the passage")
			occupant = i
			_expect(stage.door>.99,"stepped onto moving ramp")
			if p.z>=Boarding.TOE.z-.25:
				_expect(absf(p.x)<.14,"walked off deck")
			if p.z>Boarding.TOE.z and p.z<Boarding.HINGE.z:
				crossed[i] += 1
				if enter and first_crossing<0.: first_crossing = n/FPS
			_check_fit(soldier.skeleton,p)
		if occupant>=0 and occupant!=previous:
			_expect(not order.has(occupant),"crew member entered the passage twice")
			order.append(occupant)
		previous = occupant
	# Allow partial samples at both ends. Crossing time follows the actual deck length.
	var expected := (Boarding.HINGE.z-Boarding.TOE.z)/Boarding.SPEED*FPS
	_expect(order.size()==stage.crew.size(),"incomplete single-file sequence")
	_expect(crossed.min()>=floori(expected)-1,"skipped part of the ramp")
	for soldier in stage.crew:
		_expect(soldier.visible!=enter,"wrong endpoint visibility")
	_expect(stage.door<.001 and is_equal_approx(stage.lift,float(enter)),"invalid landing state")

func _siege_drop() -> void:
	var kind := "expedition_flak"
	var distance := 4.
	stage.craft.position.y = Flight.HOVER
	stage.craft.sample(0.,1.)
	stage.sample_release(kind,0.,distance)
	var drop := stage.releases.get(kind) as SiegeRelease
	_expect(drop!=null,"missing siege passenger")
	if not drop: return
	var belly := stage.craft.transform*stage.craft.hull_frame().origin
	_expect(drop.visible and is_equal_approx(drop.offset.position.y,belly.y),"trike missed hatch")
	_expect(drop.actor.crew.size()==3 and is_zero_approx(drop.actor.spread),"crew did not drop packed")
	stage.sample_release(kind,.3,distance)
	var midair := drop.offset.transform
	_expect(midair.origin.y>0. and midair.origin.y<belly.y,"missing trike descent")
	stage.sample_release(kind,Boarding.CONTACT+.095,distance)
	_expect(drop.offset.position.is_zero_approx() and drop.actor.frame.offset<-.09,"missing suspension compression")
	stage.sample_release(kind,1.,distance)
	_expect(drop.position.is_equal_approx(Vector3.FORWARD*distance) and absf(drop.actor.frame.offset)<.005,"trike did not settle")
	stage.sample_release("expedition_assault",.3,distance)
	_expect(not drop.visible,"stale trike on passenger change")
	stage.sample_release(kind,.3,distance)
	_expect(stage.releases[kind]==drop and drop.visible and drop.offset.transform.is_equal_approx(midair),"unstable trike seek")
	_expect(not stage.releases.expedition_assault.visible,"overlapping passengers")
	stage.sample_release("",0.,distance)
	_expect(not drop.visible,"trike retained after transfer")

func _check() -> void:
	root.add_child(stage)
	stage.setup()
	_expect(stage.crew.size()==3,"wrong crew count")
	if issues.is_empty():
		_sweep(true)
		_sweep(false)
	if first_crossing>=0.:
		stage.sample(true,first_crossing)
		var crew_start := stage.crew[0].position
		stage.sample(false,Boarding.EXIT_DURATION)
		stage.sample(true,first_crossing)
		_expect(stage.crew[0].position.is_equal_approx(crew_start),"nondeterministic seek")
	_expect(min_spacing>1.3,"intersecting crew")
	_expect(min_clearance>-.001,"sole cutting through ramp")
	_siege_drop()
	print("Boarding samples ",samples,", minimum spacing ",min_spacing,", boot clearance ",min_clearance,", failures ",issues.size())
	for reason in issues: push_error(reason)
	quit(0 if issues.is_empty() else 1)
