extends SceneTree
## Isolated drop clips. The carrier adds the free-fall height outside each rig.
const Carrier := preload("res://scripts/visuals/assault/airlift.gd")
const Drop := preload("res://scripts/visuals/assault/air_drop.gd")
const Trooper := preload("res://scripts/visuals/assault/trooper.gd")
const Demolisher := preload("res://scripts/visuals/assault/demolisher.gd")
const WRISTS := {"R":Vector3(-.088,0.,.04),"L":Vector3(.24,-.047,-.078)}
# Toe and heel points in the local ankle frame of each mesh.
const LIGHT_SOLE := [Vector3(-.0998,-.1591,0),Vector3(-.0842,-.163,0),
	Vector3(.1773,-.163,0),Vector3(.2281,-.1552,0),Vector3(.2398,-.1474,0)]
const HEAVY_SOLE := [Vector3(-.375,-.291,0),Vector3(.2065,-.296,0),Vector3(.59584,-.296,0)]
var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_inspect")

func _check(ok: bool, reason: String) -> void:
	if not ok and not errors.has(reason): errors.append(reason)

func _bone(rig: Skeleton3D, joint: String) -> Transform3D:
	return rig.get_bone_global_pose(rig.find_bone(joint))

func _drop(actor, clip: String, heavy: bool) -> void:
	root.add_child(actor)
	actor.setup()
	var rig: Skeleton3D = actor.skeleton
	if not heavy:
		_check(actor.player.has_animation("exit"),"Original ramp exit is missing")
	if not actor.player.has_animation(clip):
		errors.append("Missing "+clip)
		actor.free()
		return
	var sole := HEAVY_SOLE if heavy else LIGHT_SOLE
	var planted := {}
	var grip := 0.
	var depth := INF
	var bottom := 0.
	var contact := 0.
	var clearance := INF
	var replay: Array[Transform3D] = []
	for frame in range(-96,97):
		var t := frame/120.
		actor.pose_drop(t)
		var hip := _bone(rig,"Hips").origin.y
		if frame==0: contact = hip
		if t>=0. and hip<depth:
			depth = hip
			bottom = t
		for side in WRISTS:
			var foot := _bone(rig,"Boot"+side)
			var height := INF
			for point in sole:
				var p: Vector3 = foot*point
				height = minf(height,p.y)
			clearance = minf(clearance,height)
			# The trooper catches on one boot just before the other plants.
			if frame>=5:
				if not planted.has(side): planted[side] = foot
				_check(absf(height)<.005,clip+" lost ground contact")
				_check(foot.origin.distance_to(planted[side].origin)<.005,clip+" sliding foot")
			if not heavy:
				var palm := _bone(rig,"Hand"+side).origin
				grip = maxf(grip,palm.distance_to(_bone(rig,"Carbine")*WRISTS[side]))
		if frame==18:
			for i in rig.get_bone_count(): replay.append(rig.get_bone_global_pose(i))
	_check(clearance>-.005,clip+" sole penetrated ground")
	_check(grip<.01,clip+" grip slipped")
	_check(bottom>.05 and bottom<.3 and contact-depth>.15,clip+" missing compression")
	_check(_bone(rig,"Hips").origin.y>contact-.04,clip+" incomplete recovery")
	actor.pose_drop(.15)
	for i in replay.size():
		_check(replay[i].is_equal_approx(rig.get_bone_global_pose(i)),clip+" pose changed after backward seek")
	print(clip,": 193 samples, compression ",contact-depth," m, minimum clearance ",clearance," m, grip error ",grip," m")
	actor.free()

func _trajectory(body: Script) -> void:
	var drop := Drop.new()
	root.add_child(drop)
	drop.setup(body)
	var h := 3.4
	var speed := Vector3.BACK*2.48
	var duration := Drop.fall_time(h)
	drop.sample(-duration-.01,h,speed)
	_check(not drop.visible,"Visible before release")
	drop.sample(-duration,h,speed)
	_check(drop.visible and is_equal_approx(drop.offset.position.y,h),"Release not aligned to belly")
	var previous := h
	for frame in range(121):
		var t := duration*(frame/120.-1.)
		drop.sample(t,h,speed)
		var foot := drop.offset.position
		_check(foot.y<=previous+.00001 and foot.y>=0.,"Trajectory height")
		_check(is_equal_approx(foot.z,t*speed.z),"Lost forward momentum")
		previous = foot.y
	drop.sample(.12,h,speed)
	_check(drop.offset.position.is_zero_approx(),"Root drift after contact")
	drop.free()

func _sling() -> void:
	var lift := Carrier.new()
	root.add_child(lift)
	lift.setup(true)
	var rack := lift.rack
	var mount := rack.vehicle.transform
	var previous := 0.
	for i in 341:
		var t := i/60.
		lift.pickup(t)
		var y := rack.vehicle.global_position.y
		_check((lift.craft.transform*lift.craft.hull_frame()).origin.is_zero_approx(),"Hull / rack misalignment")
		if t<Carrier.LOAD_TIME:
			_check(absf(y)<.0001,"Tank lifted before lock")
		else:
			_check(y>=previous-.0001 and rack.vehicle.transform.is_equal_approx(mount),"Tank drift on climb")
		previous = y
	_check(previous>2.,"Missing climb")
	for i in 181:
		var f := i/180.
		var frame := Transform3D(Basis.from_euler(Vector3(.09,f*PI,.26*sin(TAU*f))),Vector3(2.*f,6.,15.*f))
		lift.carry(frame,f)
		_check(rack.vehicle.global_transform.is_equal_approx(frame*mount),"Mount drift in flight")
	lift.pickup(0.)
	_check(absf(rack.vehicle.global_position.y)<.0001,"Pickup seek left the vehicle airborne")
	lift.free()
	print("Sling: 341 pickup and 181 flight samples")

func _inspect() -> void:
	_trajectory(Trooper)
	_trajectory(Demolisher)
	_sling()
	_drop(Trooper.new(),"air_drop",false)
	_drop(Demolisher.new(),"drop",true)
	for reason in errors: push_error(reason)
	print("Airlift pose checks: ",errors.size()," failures")
	quit(int(not errors.is_empty()))
