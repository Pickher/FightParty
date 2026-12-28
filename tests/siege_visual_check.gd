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
	for parts in [rig.gear._rollers,rig.frame.seats,rig.frame.rests,rig.frame.steps,rig.frame.handles]:
		for part in parts: result.append(part.transform)
	for prop in rig.equipment.props: result.append(prop.transform)
	for part in [rig.frame.switch,rig.frame.dock,rig.frame.front]: result.append(part.transform)
	for person in rig.crew:
		result.append(person.root.transform)
		for i in person.bones.get_bone_count():
			result.append(person.bones.get_bone_pose(i))
	for pose in result:
		_expect(pose.is_finite(),"Non-finite pose")
	return result

func _travel() -> void:
	_expect(rig.crew.size()==3 and rig.legs.size()==3,"Missing operators or struts")
	for member in rig.crew:
		_expect(member.bones.get_bone_count()==15,"Unexpected skin layout")
	rig.sample(.1,0.,rig.speed)
	var wheels := rig.gear._rollers
	_expect(wheels.size()==3 and wheels[0].position.x>0. and is_zero_approx(wheels[0].position.z)
		and wheels[1].position.x<0. and wheels[1].position.z<0. and wheels[2].position.z>0.,"Trike layout")
	var spin: Array[Basis] = []
	for wheel in wheels: spin.append(wheel.basis)
	rig.sample(.3,.72,rig.speed,0.,Vector3(10.,0.,0.),-1.,-1.,-.06,Vector3.INF,10.,-.13)
	for i in 3:
		var rider := rig.crew[i]
		var seat := rig.frame.seats[i]
		var hips := rider.root.transform*rider.pose[0].origin
		_expect(seat.visible and hips.distance_to(seat.position+Vector3.UP*.19)<.016,"Rider off seat")
		_expect(not wheels[i].basis.is_equal_approx(spin[i]),"Wheel did not roll")
		_expect(absf(wheels[i].position.y-(.345 if i==0 else .373))<.001,"Wheel left road")
	_expect(rig.members[2].position.x>0. and rig.members[0].position.x<0. and rig.members[1].position.z<0.,"Seating order")
	var driver := rig.crew[2]
	var tablet := driver.root.transform*((driver.pose[8].origin+driver.pose[14].origin)*.5)
	_expect(tablet.distance_to(rig.frame.tablet)<.006,"Lost tablet mount")
	_expect(rig.frame.front.basis.z.x<-.1 and wheels[0].basis.z.x<-.1,"Steering not coupled")
	_expect(not wheels[1].basis.is_equal_approx(wheels[2].basis),"No outside wheel differential")
	var before := rig.tube.transform
	rig.sample(.3,.72,rig.speed,0.,Vector3(10.,0.,0.),-1.,.0,-.06,Vector3.INF,10.,-.13)
	_expect(rig.tube.transform.is_equal_approx(before),"Cannon jumped on mobile destruction")

func _setup_motion() -> void:
	var states: Array = []
	var target := Vector3(10.,0.,3.)
	var calibration := 0.
	for i in 101:
		var u := i/100.
		var ratio := rig.extension("deploying",rig.deploy_seconds*(1.-u))
		rig.sample(u,0.,0.,ratio,target)
		states.append(_poses())
		_expect(not rig.fx.visible,"Fired during placement")
		for j in 3:
			var foot: Vector3 = rig.legs[j].transform*Rig.CAPS[j]
			_expect(foot.y>.036,"Foot through floor")
			if i==0: _expect(foot.y>.115,"Support not raised")
			if i>=54: _expect(foot.is_equal_approx(Rig.CAPS[j]),"Support not set")
		if i>=44 and i<=82:
			var tech := rig.crew[1]
			var hand := tech.root.transform*tech.pose[8].origin
			_expect(hand.distance_to(rig.frame.button)<.01,"Mechanic lost control lever")
		if i>=81:
			var gunner := rig.crew[0]
			for side in 2:
				var hand := gunner.root.transform*gunner.pose[8+side*6].origin
				_expect(hand.distance_to(rig.frame.handles[side].position)<.01,"Gunner lost handle")
		if i==93: calibration = rig.yaw
		if i==100:
			_expect(absf(calibration-rig.yaw)>.05,"No final sight adjustment")
			_expect(is_equal_approx(rig.yaw,-atan2(target.z,target.x)),"Not aimed after sight adjustment")
	for wheel in rig.gear._rollers:
		_expect(wheel.position.y>.25 and absf(wheel.position.x)<.1,"Wheel not stowed")
	_expect(not rig.frame.seats[2].visible and not rig.frame.dock.visible,"Cabin still open")
	for i in range(100,-1,-1):
		var u := i/100.
		rig.sample(u,0.,0.,rig.extension("packing",rig.pack_seconds*u),target)
		var reverse := _poses()
		for k in reverse.size():
			var ref: Transform3D = states[i][k]
			_expect(reverse[k].origin.distance_to(ref.origin)<.0001 and
				reverse[k].basis.x.distance_to(ref.basis.x)<.0001 and
				reverse[k].basis.y.distance_to(ref.basis.y)<.0001 and
				reverse[k].basis.z.distance_to(ref.basis.z)<.0001,"Packing and deploying disagree")
	_expect(is_equal_approx(rig.extension("packing",rig.pack_seconds,.53),.53),"Interrupted packing")
	_expect(rig.gear.visible and rig.frame.seats[0].visible,"No wheels or seat in travel pose")

func _first_round() -> void:
	var target := Vector3(15.,0.,0.)
	for age: float in [.03,.62,.77,.98,1.26,1.56,1.8]:
		rig.sample(age,0.,0.,1.,target,-1.,-1.,0.,Vector3.INF,10.,0.,age)
		_expect(not rig.fx.visible and not rig.lamp.visible and is_zero_approx(rig.recoil),"Shot during loading")
		_expect(rig.load_round.visible==(age>.568 and age<1.341),"First load timing")
		if age==.98:
			_expect(rig.load_round.position.distance_to(rig.crew[1].round_in_hand)<.02,"Lost first round")
	rig.sample(1.,0.,0.,1.,target,.067,-1.,0.,Vector3.INF,10.,0.,.91)
	_expect(not rig.load_round.visible and rig.recoil>.9,"First load blocked shot")
	rig.sample(1.,0.,0.,.72,target,-1.,-1.,0.,Vector3.INF,10.,0.,.91)
	_expect(not rig.load_round.visible,"Loaded before lock")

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

func _hit(t: float, mobile: bool, kind: int) -> void:
	rig.sample(.46+t,1.78,rig.speed if mobile else 0.,0. if mobile else 1.,
		Vector3(14.,0.,2.14),-.1,t,0.,Vector3.INF,10.,0.,-1.,kind)
	_expect(not rig.fx.visible and not rig.load_round.visible,"Live round during death")

func _hip(i: int) -> Vector3:
	return rig.members[i].transform*rig.crew[i].pose[0].origin

func _compare_poses(before: Array[Transform3D], message: String) -> void:
	var current := _poses()
	for i in before.size(): _expect(before[i].is_equal_approx(current[i]),message)

func _casualties() -> void:
	var impact := Rig.Death.IMPACT
	var burn := Rig.Death.FIRE
	var reserve := Rig.Death.ASSIMILATION
	_expect(rig.equipment.props.size()==2,"Missing throwable equipment")
	for riding: bool in [false,true]:
		_hit(.0,riding,impact)
		var start := _poses()
		var release := rig.equipment.props[0].position
		_hit(.274,riding,impact)
		var flight := _poses()
		_expect(release.distance_to(rig.equipment.props[0].position)>.23,"Case stuck to glove")
		if riding:
			_expect(rig.wreck.visible and not rig.gun.visible and not rig.gear.visible,"Double vehicle")
			for i in 3:
				_expect(_hip(i).y>1.22,"Rider did not leave seat")
		for i in 3:
			var contact := Rig.Fall.touchdown(i,riding)
			_hit(contact,riding,impact)
			var wrist := rig.crew[i].pose[8]
			var ankle := rig.crew[i].pose[11]
			_hit(contact+.33,riding,impact)
			_expect(not wrist.is_equal_approx(rig.crew[i].pose[8]),"Rigid wrist on landing")
			_expect(not ankle.is_equal_approx(rig.crew[i].pose[11]),"Rigid leg on landing")
		_hit(2.32,riding,impact)
		for i in 3:
			_expect(_hip(i).y>.16 and _hip(i).y<.31,"Resting pelvis height")
			_expect(absf(rig.members[i].basis.y.normalized().y)<.18,"Standing after impact")
		var rest := _poses()
		_hit(6.,riding,impact)
		_compare_poses(rest,"Body drift after impact")
		_hit(.274,riding,impact)
		_compare_poses(flight,"Non-deterministic ejection")
		_hit(0.,riding,impact)
		_compare_poses(start,"Non-deterministic release")

	_hit(.86,false,burn)
	_expect(rig.fire.visible and not rig.damage.visible and not rig.wreck.visible,"Mixed fire and blast")
	var mid := _poses()
	var hips := [_hip(0),_hip(1),_hip(2)]
	_hit(1.72,false,burn)
	for i in 3: _expect(_hip(i).distance_to(hips[i])>1.,"Missing escape run")
	_hit(4.23,false,burn)
	_expect(not rig.fire.visible and rig.gun.visible,"Lingering flames or missing gun")
	for i in 3: _expect(_hip(i).y<.31,"Did not collapse after burning")
	_hit(.86,false,burn)
	_compare_poses(mid,"Fire cannot be scrubbed")
	_hit(1.31,false,reserve)
	_expect(not rig.conversion_ready and rig.conversion_anchors().is_empty(),"Early conversion")
	_hit(1.98,false,reserve)
	var anchors := rig.conversion_anchors()
	_expect(anchors.size()==3 and not rig.damage.visible and not rig.fire.visible,"Missing hold pose")
	_hit(20.,false,reserve)
	for i in anchors.size():
		_expect(anchors[i].is_equal_approx(rig.conversion_anchors()[i]),"Anchor drift")
		_expect(anchors[i].origin.is_equal_approx(_hip(i)),"Misplaced conversion origin")
	_hit(.274,true,burn)
	_expect(rig.wreck.visible and rig.damage.visible and not rig.fire.visible,"Wrong vehicle variant")
	rig.sample(1.)
	_expect(rig.gun.visible and rig.frame.visible and rig.gear.visible and not rig.wreck.visible,"Stale wreck")
	_expect(not rig.conversion_ready and rig.conversion_anchors().is_empty(),"Stale hold")
	for member in rig.members:
		for mesh in member.find_children("*","MeshInstance3D",true,false):
			if mesh.skin: _expect(not mesh.material_override,"Stale burn material")

func _check() -> void:
	root.add_child(rig)
	rig.setup()
	_travel()
	_setup_motion()
	_first_round()
	_shoot()
	_interruptions()
	_casualties()
	rig.free()
	for issue in issues: push_error(issue)
	if issues.is_empty(): print("Siege crew visual samples passed.")
	quit(0 if issues.is_empty() else 1)
