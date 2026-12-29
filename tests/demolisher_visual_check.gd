extends SceneTree
## Inspect the actual skin in isolation. No battlefield or simulation is loaded.
const Actor := preload("res://scripts/visuals/assault/demolisher.gd")
var actor := Actor.new()
var errors: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, reason: String) -> void:
	if not ok and reason not in errors: errors.append(reason)

func _joint(bone: String) -> Transform3D:
	return actor.skeleton.get_bone_global_pose(actor.skeleton.find_bone(bone))

func _snapshot() -> Array[Transform3D]:
	var bones: Array[Transform3D] = []
	for i in actor.skeleton.get_bone_count():
		var joint := actor.skeleton.get_bone_global_pose(i)
		_expect(joint.is_finite(),"Invalid bone transform")
		bones.append(joint)
	return bones

func _same(saved: Array[Transform3D], label: String) -> void:
	var current := _snapshot()
	for i in saved.size():
		_expect(saved[i].is_equal_approx(current[i]),label+" changed "+actor.skeleton.get_bone_name(i))

func _stride() -> void:
	var stride: float = actor.pose.STRIDE
	for i in 2:
		var support := "BootL" if i==0 else "BootR"
		var swing := "BootR" if i==0 else "BootL"
		var distance := (.15+.5*i)*stride
		actor.sample(1.,distance,3.)
		var planted := _joint(support).origin.x+distance
		actor.sample(1.05,distance+.1*stride,3.)
		_expect(_joint(swing).origin.y>_joint(support).origin.y+.10,"Missing step on "+swing)
		_expect(absf(_joint(support).origin.x+distance+.1*stride-planted)<.01,"Sliding "+support)
		var walking := _snapshot()
		actor.sample(2.,0.,0.,1,.055)
		actor.sample(1.05,distance+.1*stride,3.)
		_same(walking,"Stride after recoil")

func _weapons() -> void:
	actor.sample(2.)
	var idle := _snapshot()
	var rest := actor.muzzle(1)
	actor.sample(2.,0.,0.,1,INF,.22)
	_expect(actor.pose.surge>.8 and actor.muzzle(1).distance_to(rest)>.1,"Missing overload surge")
	actor.sample(2.,0.,0.,1,INF,15.)
	_same(idle,"Expired overload")
	for side in [-1,1]:
		actor.sample(2.,.3,3.,side,0.,.22)
		var tip := actor.muzzle(side)
		_expect(tip.distance_to(Actor.launch_point(side))<.01 and tip.z*side>0.,"Incorrect launch point")
		actor.sample(2.,.3,3.,side,.055,.275)
		_expect(actor.pose.kick>.9 and actor.muzzle(side).x<tip.x-.1,"Missing recoil")
		var recoil := _snapshot()
		actor.sample(2.,0.,0.,side,.86)
		_same(idle,"Recovered weapon")
		actor.sample(2.,.3,3.,side,.055,.275)
		_same(recoil,"Overloaded recoil")

func _falls() -> void:
	for corrode in [false,true]:
		actor.sample(4.,0.,0.,1,INF,-1.,.91,corrode)
		var height := _joint("Hips").origin.y
		_expect(height>.60 if corrode else height<.60,"Kneel and blast did not separate")
		var falling := _snapshot()
		actor.sample(6.,0.,0.,1,INF,-1.,2.6,corrode)
		var chest := _joint("Chest")
		_expect(_joint("Hips").origin.y<.65 and absf(chest.basis.y.y)<.25,"Body did not settle")
		_expect(chest.basis.y.x>.9 if corrode else chest.basis.y.x<-.9,"Wrong fall direction")
		actor.sample(4.,0.,0.,1,INF,-1.,.91,corrode)
		_same(falling,"Corrosion" if corrode else "Impact")
	# Seek from an acid death back to the ordinary explosion on the same rig.
	for n in 81:
		var t := n*.04
		actor.sample(3.+t,0.,0.,1,INF,-1.,t,true)
		_snapshot()
		for rail in actor.pose.rail:
			var lip: Vector3 = rail*Vector3(Actor.Barrel.MOUTH,0.,0.)
			var lower := lip.y-.14*sqrt(maxf(0.,1.-rail.basis.x.y*rail.basis.x.y))
			_expect(lower>=-.008,"Wrist launcher buried underground")
		_expect(actor._damage._shards.visible_instance_count==0,"Acid ejected explosive debris")
		if n==26:
			_expect(actor._damage._patch.visible and actor._damage._drops.visible_instance_count>0,"Missing acid pool or drops")
	actor.sample(3.2,0.,0.,1,INF,-1.,.2,false)
	_expect(actor._damage._shards.visible_instance_count>0 and not actor._damage._patch.visible and
			actor._damage._drops.visible_instance_count==0,"Blast inherited corrosion")

func _drop() -> void:
	actor.pose_drop(-.21)
	var air := _snapshot()
	var height := _joint("Hips").origin.y
	actor.pose_drop(.16)
	var landing := _snapshot()
	var low := _joint("Hips").origin.y
	actor.pose_drop(.8)
	_expect(low+.12<minf(height,_joint("Hips").origin.y),"Missing landing compression")
	actor.sample(1.,.42,3.,-1,.055)
	actor.pose_drop(-.21)
	_same(air,"Airborne pose after ground combat")
	actor.pose_drop(.16)
	_same(landing,"Landing after ground combat")

func _run() -> void:
	root.add_child(actor)
	actor.setup()
	_drop()
	_stride()
	_weapons()
	_falls()
	actor.free()
	for error in errors: push_error(error)
	if errors.is_empty(): print("PASS demolisher stride, recoil, overload, both falls and air drop")
	quit(int(not errors.is_empty()))
