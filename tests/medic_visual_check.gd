extends SceneTree
## Pure pose checks on the imported skeleton. No game node or combat tick.
const Medic := preload("res://scripts/visuals/assault/medic.gd")
const PATIENT := Vector3(.13,1.21,3.46)
const SECOND := Vector3(1.95,1.09,1.14)
var actor := Medic.new()
var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(valid: bool, label: String) -> void:
	if not valid and not errors.has(label): errors.append(label)

func _pose() -> Array[Transform3D]:
	var values: Array[Transform3D] = []
	for i in actor.skeleton.get_bone_count():
		var joint := actor.skeleton.get_bone_global_pose(i)
		_check(joint.is_finite() and absf(joint.basis.determinant()-1.)<.001,"Non-rigid joint")
		values.append(joint)
	return values

func _same(saved: Array[Transform3D], state: String) -> void:
	var now := _pose()
	for i in saved.size():
		_check(now[i].is_equal_approx(saved[i]),state+" drift in "+actor.skeleton.get_bone_name(i))

func _care() -> void:
	for heading in [0.,PI*.5,-PI*.5,PI]:
		for step in 24:
			var distance := Medic.STRIDE*step/24.
			actor.sample(.56,distance,4.,heading,0.,1.,PATIENT)
			var muzzle := actor.beam.position
			var hand := actor._joint("HandL").origin
			_check(actor.beam.visible and not actor.drug.visible,"Beam state")
			_check(muzzle.distance_to(actor._joint("HandR")*actor._nozzle)<.001,"Detached beam")
			actor.sample(.56,distance,4.,heading,0.,1.,PATIENT,.183,-1.,"",SECOND)
			_check(actor.beam.position.is_equal_approx(muzzle) and actor.drug.visible,"Dose displaced beam")
			_check(hand.distance_to(actor._joint("HandL").origin)>.12,"Inactive left wrist")
			_check(actor._joint("BootR").origin.x<actor._joint("BootL").origin.x,"Crossed ankles")
			_pose()
	actor.beam_enabled = false
	actor.sample(.42,0.,0.,0.,0.,1.,PATIENT,.27,-1.,"",SECOND)
	_check(not actor.beam.visible and actor.drug.visible,"Handoff interferes with dose")
	actor.beam_enabled = true
	actor.sample(.88)
	_check(not actor.beam.visible and not actor.drug.visible,"Lingering effect")

func _fall(age: float, style: String) -> void:
	actor.sample(age,0.,0.,0.,0.,1.,PATIENT,.16,age,style,SECOND)
	_check(not actor.beam.visible and not actor.drug.visible,"Treating after death")

func _run() -> void:
	root.add_child(actor)
	actor.setup()
	_care()
	for style in ["","burn","corrode"]:
		for age in [.09,.48,.767,1.03,1.42,1.97,2.6]:
			_fall(age,style)
			var snapshot := _pose()
			actor.pose_board(.33,1.03,.25)
			actor.pose_drop(.136)
			actor.sample(.72,.995,4.,PI,0.,1.,PATIENT,.135,-1.,"",SECOND)
			_fall(age,style)
			_same(snapshot,style)
		if style=="burn":
			_check(actor._joint("ShinR").origin.y<.22,"Burn missed knee contact")
			_fall(2.91,style)
			_check(not actor._body.visible,"Burn left a body")
		else:
			_check(actor._joint("Head").origin.y<.48 and actor._body.visible,"Missing grounded body")
			_check(actor.wounds.drops.multimesh.visible_instance_count>0 if style=="corrode" else
					actor.wounds.drops.multimesh.visible_instance_count==0,"Wrong acid residue")
	actor.sample(0.)
	_check(actor._body.visible and actor._body.material_override==null and not actor.wounds.visible,"Stale damage after seek")
	actor.free()
	for issue in errors: push_error(issue)
	if errors.is_empty(): print("PASS medic gait, hand sockets, independent skills, casualty poses and reverse seeks")
	quit(int(not errors.is_empty()))
