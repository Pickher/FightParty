extends SceneTree
## No simulation or graphics context required. Run after the first Godot import.
const SHOW = preload("res://tools/art/assimilation/showcase.tscn")
var stage
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	if not ok and not failures.has(label): failures.append(label)

func _key(k: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = k
	event.pressed = true
	stage._unhandled_input(event)

func _clips() -> void:
	var total := 0
	for unit in 5:
		stage._switch(unit)
		var a = stage.actor
		_check(a.CLIPS.size()==a.LENGTHS.size() and a.NAMES.size()==a.CLIPS.size(),"tab count")
		for i in a.CLIPS.size():
			var clip: String = a.CLIPS[i]
			var label: String = stage.UNITS[unit]+" "+clip
			_check(a.player.has_animation(clip),label+" clip missing")
			stage._select(i)
			var duration: float = a.LENGTHS[i]
			for frame in 49:
				stage.elapsed = duration*frame/48.
				stage._display()
				_check(a.body.transform.is_finite(),label+" body transform")
				_check(stage.camera.transform.is_finite(),label+" camera")
			if unit==2 and clip=="guard":
				_check(a.player.assigned_animation=="roll","guard charge")
			elif unit==1:
				_check(not a.player.is_playing(),label+" layered sampling")
			else:
				_check(a.player.assigned_animation==clip,label+" playback")
			if clip=="move": _check(a.body.position.z>.6,label+" travel")
			a.sample(clip,duration*.41)
			var before: Transform3D = a.body.transform
			a.sample("death" if unit!=2 else "burst",1.4)
			a.sample(clip,duration*.41)
			_check(a.body.transform.is_equal_approx(before),label+" seek")
			total+=1
	_check(total==39,"unexpected number of solo actions")

# Compare the skinned actor's joints, not just the carrier's position.
func _pose(bones: Skeleton3D) -> Dictionary:
	var result := {}
	for i in bones.get_bone_count():
		result[bones.get_bone_name(i)] = bones.get_bone_global_pose(i)
	return result

func _same_pose(bones: Skeleton3D, expected: Dictionary, label: String) -> void:
	for i in bones.get_bone_count():
		var joint := bones.get_bone_name(i)
		_check(bones.get_bone_global_pose(i).is_equal_approx(expected[joint]),label+" "+joint)

func _hanging(bones: Skeleton3D) -> void:
	var y := {}
	for i in bones.get_bone_count():
		var pivot := bones.global_transform*bones.get_bone_global_pose(i)
		y[bones.get_bone_name(i)] = pivot.origin.y
	_check(y.Head<y.Hips-.02,"head hangs below the belt")
	for side in ["L","R"]:
		_check(y["Upper"+side]-y["Fore"+side]>.09,"elbow below shoulder "+side)
		_check(y["Fore"+side]-y["Hand"+side]>.09,"wrist below elbow "+side)
		_check(y["Thigh"+side]>y["Shin"+side],"knee below hip "+side)
		_check(y["Shin"+side]-y["Boot"+side]>.15,"boot below knee "+side)

func _suction(a) -> void:
	var center: Node3D = a.body.get_node("Hook")
	var lip: Node3D = a.body.get_node("Lip")
	var neck: Node3D = a.body.get_node("Neck")
	a.sample("hook",.91)
	var ground: Transform3D = a.cargo.transform
	var open_radius := lip.position.distance_to(center.position)
	var open_height := neck.position.y-center.position.y
	a.sample("hook",1.)
	var sealed_height := neck.position.y-center.position.y
	_check(lip.position.distance_to(center.position)>open_radius+.012,"suction rim spreads")
	_check(sealed_height<open_height*.66,"cup compresses")
	a.sample("hook",1.11)
	_check(neck.position.y-center.position.y>sealed_height+.025,"tongue takes tension")
	_check(a.cargo.transform.is_equal_approx(ground),"lift before attachment")
	for i in 64:
		a.sample("hook",1.+i/60.)
		var belt: Vector3 = a.cargo.position+a.cargo.basis.orthonormalized()*a.BELT
		_check(center.global_position.distance_to(a.to_global(belt))<.002,"disc slipped off belt")
		_check(lip.position.x-center.position.x>.073,"disc closed under load")
	a.sample("hook",2.29)
	var gripped: Vector3 = a.body.transform*Vector3(0.,.134,.196)
	_check(a.cargo.position.is_equal_approx(gripped),"load followed recoiling tongue")
	_check(center.global_position.distance_to(a.to_global(gripped+a.BELT))>.3,"suction did not release")

func _height(rig: Skeleton3D, name: String) -> float:
	return rig.to_global(rig.get_bone_global_pose(rig.find_bone(name)).origin).y

func _coroner_skills() -> void:
	stage._switch(0)
	var a = stage.actor
	var cup: Node3D = a.body.get_node("Hook")
	var live: Dictionary = a.skills.capture_tongue
	var hit: float = a.START+a.flight(live)
	var rig: Skeleton3D = a.medic_pose.bones
	for i in 51:
		var u := i/50.
		a.sample("capture",hit+u*live.pull_duration)
		var contact: Vector3 = a.medic_pose.contact()-a.medic_pose.normal()*.012
		var gap := cup.global_position.distance_to(contact)
		if u<=a.Motion.LET_GO:
			_check(gap<.002,"suction lost breastplate during lift")
		elif u>.59:
			_check(gap>.28,"cup stayed on falling victim")
		if u>=.46 and u<=.78:
			for side in ["L","R"]:
				_check(_height(rig,"Boot"+side)>.55,"boot dragged during launch")
		if u>.63 and u<=.85:
			_check(_height(rig,"Hips")>.65,"release happened after landing")
		_check(is_equal_approx(a.medic.position.z,a.CELL*lerpf(a.DISTANCE,a.LAND,u)),"pull velocity")
		_check(not a.cargo.visible,"live target turned into cargo")
	var apex: float = hit+a.Motion.LET_GO*live.pull_duration
	a.sample("capture",apex)
	var raised := _pose(rig)
	a.sample("capture",hit+live.pull_duration+.08)
	_check(_height(rig,"Hips")<.39 and _height(rig,"HandL")<.13,"missing ground brace")
	_check(a.flecks.visible_instance_count>30,"missing impact grit")
	a.sample("capture",apex)
	_same_pose(rig,raised,"airborne seek")
	_check(a.flecks.visible_instance_count<=30,"dust before landing")
	a.sample("capture",hit+live.pull_duration+.18)
	_check(cup.global_position.distance_to(a.medic_pose.contact())>.3,"failed to release live target")
	_check(a.flecks.visible_instance_count>0,"stun missing at landing")
	a.sample("capture",hit+live.stun_seconds)
	_check(a.flecks.visible_instance_count==0,"stun timer restarted at landing")

	var dead: Dictionary = a.skills.corpse_carrier
	hit = a.START+a.flight(dead)
	a.sample("retrieve",hit-.01)
	_check(is_equal_approx(a.cargo.position.y,.008),"corpse lifted before impact")
	for i in 19:
		a.sample("retrieve",hit+dead.retract_seconds*i/18.)
		var belt: Vector3 = a.to_global(a.cargo.position+a.BELT)
		_check(cup.global_position.distance_to(belt)<.002,"suction lost belt during retract")
	for dt in [0.,.24,1.15]:
		a.sample("retrieve",hit+dead.retract_seconds+dt)
		_check(a.cargo.position.is_equal_approx(a.body.transform*a.FOLD),"retract missed claws")
		_hanging(a.cargo.get_node("Skeleton3D"))

	var fog: Dictionary = a.skills.defensive_fog
	a.sample("vent",a.START-.01)
	_check(not a.cloud.visible,"fog before hit")
	a.sample("vent",a.START+.34)
	var patch: Transform3D = a.cloud.global_transform
	_check(a.cloud.visible and is_equal_approx(a.cloud.scale.x,a.CELL*fog.radius),"fog radius")
	a.sample("vent",a.START+fog.duration-.01)
	_check(a.cloud.visible and a.cloud.global_transform.is_equal_approx(patch),"fog followed caster")
	_check(a.body.position.z>a.cloud.scale.x,"caster did not leave fog")
	a.sample("vent",a.START+fog.duration)
	_check(not a.cloud.visible,"expired fog")
	a.sample("vent",a.START+.34)
	a.sample("idle",.6)
	_check(not a.cloud.visible and not a.medic.visible and a.flecks.visible_instance_count==0,"stale cast")

func _coroner() -> void:
	stage._switch(0)
	var a = stage.actor
	var m: MeshInstance3D = a.body.get_node("Coroner")
	# The GLB interpolates neighbouring wing poses. Check the direction
	# of the whole stroke instead of requiring a single shape at full weight.
	for t in [.028,.082]:
		a.sample("idle",t)
		var stroke := 0.
		for k in 8:
			var slot := m.find_blend_shape_by_name("Wing"+str(k))
			_check(slot>=0,"wing layer")
			if slot>=0: stroke += m.get_blend_shape_value(slot)*sin(TAU*k/8.)
		_check(stroke>.75 if t<.05 else stroke<-.75,"wing beat")
	_suction(a)
	var bones: Skeleton3D = a.cargo.get_node("Skeleton3D")
	a.sample("hook",.96)
	var ground := _pose(bones)
	for t in [1.8,2.05,2.38,3.4]:
		a.sample("hook",t)
		_hanging(bones)
	var lifted := _pose(bones)
	var grip: Transform3D = a.cargo.global_transform
	_check(grip.origin.y>.65,"failed lift")
	for suffix in ["L","R"]:
		var front: Vector3 = a.body.get_node("Front"+suffix).global_position
		var rear: Vector3 = a.body.get_node("Rear"+suffix).global_position
		_check(front.y<grip.origin.y+.04 and rear.y<grip.origin.y+.04,"load cradle")
	a.sample("carry",0.)
	_check(a.cargo.global_transform.is_equal_approx(grip),"carry discontinuity")
	_same_pose(bones,lifted,"claw transfer")
	for i in 25:
		a.sample("carry",.1*i)
		_hanging(bones)
	a.sample("release",0.)
	_same_pose(bones,lifted,"release start")
	a.sample("release",2.)
	_same_pose(bones,ground,"landed pose")
	_check(a.cargo.visible and a.cargo.position.y<.015,"cargo drop")
	a.sample("death",2.2)
	_check(not a.cargo.visible and is_zero_approx(a.body.position.y),"landing")

func _relay() -> void:
	stage._switch(5)
	var pair = stage.actor
	var dock: float = pair.HANDOFF
	for t in [pair.LIFT,3.,3.9,4.4,pair.RELEASE]:
		pair.sample("transfer",t)
		_hanging(pair.carrier.cargo.get_node("Skeleton3D"))
	pair.sample("transfer",dock-.55)
	var start: Vector3 = pair.carrier.cargo.global_position
	_check(absf(start.x)<.001 and start.z<-1.25,"carrier behind the mother")
	var last := start.z
	for i in 25:
		pair.sample("transfer",dock-.25+.01*i)
		var cargo: Vector3 = pair.carrier.cargo.global_position
		_check(absf(cargo.x)<.001 and cargo.z>=last-.001 and cargo.y>.08,"aligned delivery without a ground drop")
		_check(pair.mother.intake.position.z<-.93 and pair.mother.intake.position.y>.19,"mouth opens before release")
		last = cargo.z
	pair.sample("transfer",dock-.001)
	var bones: Skeleton3D = pair.carrier.cargo.get_node("Skeleton3D")
	for hand in ["HandL","HandR"]:
		var wrist := bones.global_transform*bones.get_bone_global_pose(bones.find_bone(hand))
		_check(absf(wrist.origin.x)<.23,"hands clear the valve")
	var tucked := _pose(bones)
	var progress: float = pair.mother.state.brood
	var before: Transform3D = pair.carrier.cargo.global_transform
	pair.sample("transfer",dock)
	var sample_body: Node3D = pair.mother.factory.fallen
	_check(absf(pair.mother.state.brood-progress)<.001,"brood clock at handoff")
	_check(not pair.carrier.cargo.visible and sample_body.visible,"duplicate corpse")
	_check(before.is_equal_approx(sample_body.global_transform),"handoff alignment")
	var guest: Node3D = pair.mother.factory._models[pair.mother.factory.INPUT[0]]
	_same_pose(guest.get_node("Skeleton3D"),tucked,"handoff pose")
	pair.sample("transfer",dock+5.54)
	_check(pair.mother.factory.newborn.visible and not sample_body.visible,"conversion")
	pair.sample("combined",2.07)
	_check(not pair.carrier.visible and pair.mother.shell.airborne,"retreat and fire")
	_check(pair.mother.state.hit>0. and pair.mother.state.converting>3.,"uninterrupted job")
	pair.sample("combined",4.36)
	_check(pair.mother.factory.newborn.visible,"concurrent exit")
	pair.sample("transfer",dock-.001)
	_same_pose(bones,tucked,"rewound handoff")
	_check(not pair.mother.shell.visible and pair.carrier.cargo.global_transform.is_equal_approx(before),"relay rewind")

func _blastrat() -> void:
	stage._switch(2)
	var a = stage.actor
	_key(KEY_6)
	_check(stage.clips[stage.index]=="burst" and not stage.clips.has("death"),"one explosion for both causes")
	a.sample("roll",a.MUD_AT)
	var entry: float = a.focus.z
	a.sample("roll",a.MUD_AT+.4)
	_check(is_equal_approx(a.focus.z-entry,.4*a.fast) and a.mud.visible,"speed on friendly sludge")
	a.sample("burst",a.BREAK+.096)
	for soldier in a.soldiers:
		var bones: Skeleton3D = soldier.get_node("Skeleton3D")
		var rifle := bones.find_bone("Carbine")
		var pose := _pose(bones)
		var held := bones.get_bone_global_pose(rifle)
		a.sample("burst",.22)
		_check(not held.is_equal_approx(bones.get_bone_global_pose(rifle)),"carbine did not recoil")
		a.sample("burst",a.BREAK+.096)
		_same_pose(bones,pose,"blast victim seek")
		_check(held.is_equal_approx(bones.get_bone_global_pose(rifle)),"carbine drift after seek")
	a.sample("standby",.4)
	_check(not a.mud.visible and not a.soldiers[0].visible,"stale charge scene")
	_key(KEY_F)
	_check(stage.unit==5 and stage.clips[stage.index]=="load","supply shortcut")
	_key(KEY_4)
	_check(stage.actor.nest.visible and stage.clips[stage.index]=="release","release shortcut")
	_key(KEY_F)
	_check(stage.unit==2,"return to rat")

func _run() -> void:
	stage = SHOW.instantiate()
	root.add_child(stage)
	stage.set_process(false)
	_clips()
	_blastrat()
	_coroner()
	_coroner_skills()
	_relay()
	_key(KEY_F)
	_check(stage.unit==0,"relay toggle")
	_key(KEY_E)
	_key(KEY_3)
	_key(KEY_BRACKETRIGHT)
	_check(stage.unit==1 and stage.index==2 and stage.paused,"unit and clip controls")
	_key(KEY_0)
	_check(stage.index==9,"tenth tab")
	_key(KEY_Q)
	_check(stage.unit==0 and stage.index==0 and is_zero_approx(stage.elapsed),"unit reset")
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS 39 actions, airborne release, ground brace, retract, defensive fog, suction, pickup and release, transfer, conversion, launch and burst, seek and viewer controls")
	quit(int(not failures.is_empty()))
