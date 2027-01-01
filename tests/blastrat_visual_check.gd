extends SceneTree
## Verify the actual claw markers, rolling pivot and seekable preview effects.
const Rat = preload("res://scripts/visuals/assimilator_blastrat.gd")
const FEET := ["ForeL", "HindR", "ForeR", "HindL"]
var actor := Rat.new()
var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, message: String) -> void:
	if not ok: errors.append(message)

func _feet(seconds: float) -> PackedVector3Array:
	actor.sample("move",seconds)
	var points := PackedVector3Array()
	for foot in FEET:
		points.append(actor.body.get_node(foot).global_position)
	return points

func _stride() -> void:
	# The same diagonal pair holds its world-space contact for half a cycle.
	for half in 2:
		var start := _feet(.24*half+.025)
		var mid := _feet(.24*half+.12)
		var end := _feet(.24*half+.215)
		for i in FEET.size():
			if i/2==half:
				_expect(mid[i].y>.12,FEET[i]+" missing lift")
			else:
				_expect(absf(mid[i].y)<.005,FEET[i]+" off the ground")
				_expect(start[i].distance_to(end[i])<.005,FEET[i]+" sliding")

func _events() -> void:
	actor.play_state("roll",.3,1.,true)
	var tip: Node3D = actor.body.get_node("ForeL")
	var start := tip.position
	actor.play_state("approach",1.6,1.+TAU*Rat.RADIUS,true)
	_expect(tip.position.distance_to(start)<.005,"travel-based rotation")
	actor.play_state("load",.25,0.,false,.3)
	_expect(actor.altitude>.5 and actor.body.scale.x<.8,"load compression")
	actor.play_state("guard",.1)
	_expect(is_zero_approx(actor.altitude) and actor.body.transform.is_equal_approx(Transform3D.IDENTITY),"load interrupt")
	actor.play_state("fuse",.12,0.,false,.15)
	_expect(actor.body.visible and actor.flash.visible and not actor.puddle.visible,"early explosion")
	_expect(actor.skin.emission_energy_multiplier>3.,"no ignition")
	actor.play_state("burst",.12)
	_expect(actor.shock.visible and actor.fragments.visible and actor.puddle.visible,"blast pressure")
	_expect(not actor.body.visible,"intact shell after detonation")
	actor.play_state("roll",.3,.56,true)
	actor.play_state("death",0.)
	_expect(actor.flash.visible and actor.shock.visible,"missing immediate death blast")
	actor.sample("death",.12)
	_expect(actor.player.assigned_animation=="burst" and not actor.body.visible,"death must use burst")
	_expect(actor.puddle.visible and actor.fragments.visible and actor.spray.visible,"missing lethal splash")
	_expect(not actor.player.has_animation("death"),"unused death clip")
	actor.play_state("release",.23,0.,false,Rat.LAND,1)
	var flight := actor.body.transform
	_expect(actor.altitude>2. and not actor.spray.visible,"flight")
	actor.play_state("release",Rat.LAND,0.,false,Rat.LAND,1)
	_expect(is_zero_approx(actor.altitude) and actor.spray.visible,"landing dust")
	_expect(actor.body.visible and not actor.puddle.visible and not actor.flash.visible,"unsafe landing")
	actor.play_state("release",Rat.LAND+.11)
	_expect(actor.altitude>.12,"secondary bounce")
	actor.play_state("standby",1.)
	_expect(is_zero_approx(actor.altitude) and not actor.spray.visible,"stale landing")
	actor.play_state("release",.23,0.,false,Rat.LAND,1)
	_expect(flight.is_equal_approx(actor.body.transform),"release seek")

func _check() -> void:
	root.add_child(actor)
	actor.setup()
	for clip in Rat.CLIPS+["load","fuse"]:
		_expect(actor.player.has_animation(clip),clip+" missing")
	for foot in FEET:
		_expect(actor.body.get_node_or_null(foot) is Node3D,foot+" marker missing")
	if errors.is_empty():
		_stride()
		_events()
		actor.sample("curl",1.)
		var tip: Node3D = actor.body.get_node("ForeL")
		var tucked := tip.position
		_expect(tucked.distance_to(Vector3.UP*Rat.RADIUS)<.73,"claw outside the shell")
		actor.sample("roll",.42)
		_expect(tip.position.distance_to(tucked)>.7,"missing half turn")
		actor.sample("roll",.84)
		_expect(tip.position.distance_to(tucked)<.005,"seam between roll and curl")
		_expect(absf(actor.body.position.z-TAU*Rat.RADIUS)<.005,"roll distance")
		actor.sample("burst",.83)
		_expect(not actor.body.visible and actor.puddle.visible,"shell did not burst")
		_expect(actor.spray.visible and actor.fragments.visible,"missing splash")
		actor.sample_ball(1.2)
		_expect((actor.body.transform*(Vector3.UP*Rat.RADIUS)).length()<.001,"projectile pivot")
		_expect(not actor.shade.visible and not actor.spray.visible,"stale projectile effects")
		actor.sample("idle",0.)
		_expect(actor.body.visible and actor.body.transform==Transform3D.IDENTITY,"body not reset")
		_expect(actor.shade.visible and not actor.puddle.visible and not actor.fragments.visible,"effects not reset")
	for message in errors: push_error(message)
	if errors.is_empty(): print("PASS blastrat gait, shell seam, rolling contact, projectile, fuse, burst, release and death")
	quit(int(not errors.is_empty()))
