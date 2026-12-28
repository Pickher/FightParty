extends SceneTree
## Regression checks for the isolated visual sampler. No match scene or combat.
const Rig := preload("res://scripts/visuals/assault/siege.gd")
const Drop := preload("res://scripts/visuals/assault/siege_release.gd")
var rig := Rig.new()
var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, label: String) -> void:
	if not ok and label not in issues: issues.append(label)

func _poses() -> Array[Transform3D]:
	var result: Array[Transform3D] = [rig.mount.transform,rig.tube.transform,rig.trunnion.transform]
	for leg in rig.legs: result.append(leg.transform)
	for person in rig.crew:
		result.append(person.root.transform)
		for i in person.bones.get_bone_count():
			result.append(person.bones.get_bone_pose(i))
	for pose in result:
		_expect(pose.is_finite(),"Non-finite pose")
	return result

func _setup_motion() -> void:
	_expect(rig.crew.size()==3 and rig.legs.size()==3,"Missing operators or struts")
	for member in rig.crew:
		_expect(member.bones.get_bone_count()==15,"Unexpected skin layout")
	rig.sample(.1,0.,rig.speed)
	var leg := rig.crew[0].pose[5]
	var wheel: Transform3D = rig.gear.get_child(0).transform
	rig.sample(.3,.72,rig.speed)
	_expect(not leg.is_equal_approx(rig.crew[0].pose[5]),"Boot did not lift")
	_expect(not wheel.is_equal_approx(rig.gear.get_child(0).transform),"Wheel did not roll")
	var states: Array[Transform3D] = []
	for i in 41:
		var u := i/40.
		var ratio := rig.extension("deploying",rig.deploy_seconds*(1.-u))
		rig.sample(u,0.,0.,ratio,Vector3(10.,0.,3.))
		states.append(rig.tube.transform)
		_expect(not rig.fx.visible,"Fired during placement")
		_poses()
		for j in 3:
			var foot: Vector3 = rig.legs[j].transform*Rig.CAPS[j]
			_expect(foot.y>.036,"Foot through floor")
			if i==0: _expect(foot.y>.115,"Support not raised")
			if i==40: _expect(foot.is_equal_approx(Rig.CAPS[j]),"Support not set")
	_expect(not rig.gear.visible,"Wheels still visible")
	for i in range(40,-1,-1):
		rig.sample(2.,0.,0.,rig.extension("packing",rig.pack_seconds*i/40.),Vector3(10.,0.,3.))
		_expect(rig.tube.transform.is_equal_approx(states[i]),"Packing and deploying disagree")
	_expect(is_equal_approx(rig.extension("packing",rig.pack_seconds,.53),.53),"Interrupted packing")
	_expect(rig.gear.visible,"No wheels in travel pose")

func _shoot() -> void:
	var other := Vector3(14.,0.,-2.3)
	for distance: float in [3.,6.,12.]:
		var target := Vector3(distance*Rig.CELLS_TO_METRES,0.,0.).rotated(Vector3.UP,-.29)
		var flight := distance/float(rig.weapon.delivery.speed)
		rig.sample(0.,0.,0.,1.,target,0.)
		var lip := Vector3(0.,sin(Rig.REST_ANGLE),cos(Rig.REST_ANGLE))*Rig.BARREL/Rig.SCALE
		var tip := rig.tube.global_transform*(Rig.AXLE+lip)
		_expect(rig.muzzle.distance_to(tip)<.001,"Misaligned muzzle")
		_expect(absf(Rig.Shot.angle_at(tip,target)-rig.elevation)<.001,"Incorrect pitch")
		_expect(Rig.Shot.point_at(tip,target,.5).y>tip.y+1.,"Flat trajectory")
		_expect(Rig.Shot.point_at(tip,target,1.).is_equal_approx(target),"Missed ground mark")
		for age: float in [-.02,0.,.069,flight-.001,flight+.001,.79,.98,1.21,1.67,1.99]:
			rig.sample(age,0.,0.,1.,target,age,-1.,0.,other)
			_poses()
			_expect(rig.fx.shell_visible==(age>=0. and age<flight),"Round lifetime")
			_expect(rig.fx.burst_visible==(age>=flight and age<flight+Rig.Shot.LIFE),"Impact timing")
			_expect(tip.distance_to(rig.muzzle)<.001,"Recoil changed the flight path")
			if age==.069: _expect(rig.recoil>.9,"No kick")
			if age==.98:
				_expect(rig.load_round.visible,"Missing reload")
				_expect(rig.load_round.position.distance_to(rig.crew[1].round_in_hand)<.02,"Hand lost round")
			if age>1.95:
				_expect(not rig.load_round.visible and rig.yaw>0.,"Aim did not transfer")
	rig.sample(1.,.0,.0,.42,other,.063)
	_expect(not rig.fx.visible and not rig.lamp.visible,"Firing while packed")

func _interruptions() -> void:
	rig.sample(.919,0.,0.,1.,Vector3(12.,0.,2.),.919)
	var before := _poses()
	for age: float in [.02,.29,.65,.8,1.31,2.16]:
		rig.sample(age,0.,0.,1.,Vector3(12.,0.,2.),.919,age)
		_expect(rig.damage.visible and not rig.load_round.visible and not rig.fx.visible,"Broken gun still firing")
		_poses()
	var drop := Drop.new()
	root.add_child(drop)
	drop.configure()
	for t: float in [-1.6,-.52,-.217,0.,.088,.319,.75]:
		drop.sample(t,4.2,Vector3(3.65,0.,0.))
		if t< -1.: _expect(not drop.visible,"Visible before release")
		elif t<0.: _expect(drop.offset.position.y>0.,"Invalid fall")
		else: _expect(drop.offset.position.y==0.,"Landing height")
	drop.free()
	rig.sample(.919,0.,0.,1.,Vector3(12.,0.,2.),.919)
	var after := _poses()
	for i in after.size(): _expect(before[i].is_equal_approx(after[i]),"Seek changed pose")
	_expect(not rig.damage.visible and rig.load_round.visible,"Stale destruction state")

func _check() -> void:
	root.add_child(rig)
	rig.setup()
	_setup_motion()
	_shoot()
	_interruptions()
	rig.free()
	for issue in issues: push_error(issue)
	if issues.is_empty(): print("Siege crew visual samples passed.")
	quit(0 if issues.is_empty() else 1)
