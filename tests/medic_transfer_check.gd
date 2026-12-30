extends SceneTree
## Fixed transport snapshots, independent of the match and its cargo planner.
const Boarding := preload("res://scripts/visuals/assault/boarding.gd")
const Transport := preload("res://scripts/visuals/assault/transport_layer.gd")
const Medic := preload("res://scripts/visuals/assault/medic_layer.gd")
const RANGE_M := 1.8*Transport.LENGTH_METRES/3.2
var layer := Transport.new()
var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, issue: String) -> void:
	if not ok: errors.append(issue)

func _ship() -> Boarding:
	var ship := Boarding.new()
	root.add_child(ship)
	ship.setup(0)
	return ship

func _sample(ship: Boarding, phase: String, t: float, kind := Medic.KIND) -> void:
	var snapshot := {"airlift_phase":phase,"airlift_passenger":kind}
	layer.sample_aircraft(ship,snapshot,Transport.TransferHistory.new(),3.,t,
			Vector3.INF,0.,false,RANGE_M,Basis.IDENTITY)

func _joint(actor, bone: String) -> Vector3:
	var rig: Skeleton3D = actor.skeleton
	return rig.get_bone_global_pose(rig.find_bone(bone)).origin

func _check_boarding(ship: Boarding) -> void:
	_sample(ship,"boarding",.24)
	_expect(ship.has_medic_passenger() and ship.crew.is_empty(),"medic replaced by assault soldier")
	if not ship.medic: return
	var ramp: Vector3 = ship.medic.position
	var boot := _joint(ship.medic,"BootL")
	_expect(ship.door==1. and ship.lift==0. and ramp.is_equal_approx(
			Boarding.TOE.lerp(Boarding.HINGE,.24*Boarding.PASSAGE/(Boarding.HINGE.z-Boarding.TOE.z))),"missed ramp")
	_sample(ship,"boarding",.74)
	_expect(is_equal_approx(ship.medic.position.y,Boarding.HINGE.y),"cabin height")
	_expect(not _joint(ship.medic,"BootL").is_equal_approx(boot),"static stride")
	_sample(ship,"boarding",1.)
	_expect(not ship.has_medic_passenger(),"passenger retained in cabin")
	_sample(ship,"boarding",.18,Transport.TROOPER)
	_expect(ship.crew[0].visible and not ship.has_medic_passenger(),"overlapping boarders")
	_sample(ship,"boarding",.24)
	_expect(not ship.crew[0].visible and ship.medic.position.is_equal_approx(ramp)
			and _joint(ship.medic,"BootL").is_equal_approx(boot),"ramp seek drift")

func _check_release(ship: Boarding) -> void:
	_sample(ship,"dropping",0.)
	_expect(ship.has_medic_passenger() and ship.door==0. and not ship.medic.visible,"wrong passenger at hatch")
	if not ship.releases.has(Medic.KIND): return
	var drop: Boarding.Drop = ship.releases[Medic.KIND]
	var belly := ship.craft.transform*ship.craft.hull_frame().origin
	_expect(is_equal_approx(drop.offset.position.y,belly.y),"did not leave from belly")
	_expect(drop.offset.basis.z.is_equal_approx(Vector3.FORWARD),"wrong release direction")
	_sample(ship,"dropping",.32)
	var descent := drop.offset.transform
	_expect(descent.origin.y>0. and descent.origin.y<belly.y,"missing descent")
	_sample(ship,"dropping",Boarding.CONTACT)
	var contact := _joint(drop.actor,"Hips").y
	_expect(drop.offset.position.is_zero_approx() and drop.position.is_equal_approx(Vector3.FORWARD*RANGE_M),"wrong landing mark")
	_sample(ship,"dropping",Boarding.CONTACT+.125)
	var compressed := _joint(drop.actor,"Hips").y
	_sample(ship,"dropping",1.)
	_expect(compressed<contact-.06 and _joint(drop.actor,"Hips").y>compressed+.06,"missing landing compression")
	_sample(ship,"dropping",.32,Transport.TROOPER)
	_expect(not drop.visible,"stale medic during next drop")
	_sample(ship,"dropping",.32)
	_expect(drop.visible and not ship.releases[Transport.TROOPER].visible and drop.offset.transform.is_equal_approx(descent),"drop seek drift")
	ship.sample_release(Medic.KIND,-1.,RANGE_M)
	_expect(not ship.has_medic_passenger(),"negative preview time did not hide drop")
	var fresh := _ship()
	_sample(fresh,"dropping",.32)
	_expect(fresh.releases[Medic.KIND].offset.transform.is_equal_approx(descent),"drop restarted on camera return")
	fresh.free()

func _check() -> void:
	var ship := _ship()
	_check_boarding(ship)
	if errors.is_empty(): _check_release(ship)
	ship.free()
	for reason in errors: push_error(reason)
	print("Medic transport snapshots, failures ",errors.size())
	quit(int(not errors.is_empty()))
