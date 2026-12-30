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

func _check() -> void:
	root.add_child(actor)
	actor.setup()
	for clip in Rat.CLIPS:
		_expect(actor.player.has_animation(clip),clip+" missing")
	for foot in FEET:
		_expect(actor.body.get_node_or_null(foot) is Node3D,foot+" marker missing")
	if errors.is_empty():
		_stride()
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
	if errors.is_empty(): print("PASS blastrat gait, shell seam, rolling contact, projectile and burst")
	quit(int(not errors.is_empty()))
