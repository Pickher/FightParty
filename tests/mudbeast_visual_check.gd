extends SceneTree
## Isolated model and absolute-time sampling checks. No battle scene required.
const Beast := preload("res://scripts/visuals/mudbeast.gd")
const MODEL := "res://assets/models/assimilator_mudbeast/assimilator_mudbeast.glb"
const CLIPS := {"idle":2.4,"move":1.4,"spread":2.4,"hit":.8,"death":2.}
var actor := Beast.new()
var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok: issues.append(reason)

func _weights(clip: String, seconds: float) -> PackedFloat32Array:
	actor.sample(clip,seconds)
	# Exclude root travel so a sliding static mesh cannot pass as animated.
	var weights := PackedFloat32Array()
	for mesh in actor.body.find_children("*","MeshInstance3D",true,false):
		for i in mesh.get_blend_shape_count(): weights.append(mesh.get_blend_shape_value(i))
	return weights

func _inspect(player: AnimationPlayer) -> void:
	for clip in CLIPS:
		if not player.has_animation(clip):
			issues.append(clip+" clip missing")
			continue
		var animation := player.get_animation(clip)
		_expect(absf(animation.length-CLIPS[clip])<.01,clip+" duration")
		var tracks := 0
		for i in animation.get_track_count():
			if animation.track_get_type(i)==Animation.TYPE_BLEND_SHAPE: tracks += 1
		_expect(tracks>0,clip+" missing blend shape tracks")
		var late := _weights(clip,animation.length*.73)
		var early := _weights(clip,animation.length*.21)
		_expect(not late.is_empty() and late!=early,clip+" no blend shape motion")
		actor.sample("move",1.4*2.25)
		_expect(is_equal_approx(actor.body.position.z,1.10*2.25),"incorrect stride before "+clip)
		_expect(_weights(clip,animation.length*.73)==late,clip+" weights changed after seek")
		if clip!="move": _expect(is_zero_approx(actor.body.position.z),clip+" retained travel")
	actor.sample("move",0.)
	_expect(is_zero_approx(actor.body.position.z),"move rewind")
	for clip in ["idle","move"]:
		var start := _weights(clip,0.)
		_expect(start == _weights(clip,CLIPS[clip]),clip+" loop seam")
	actor.sample("spread",1.25)
	var count := actor.spray.multimesh.visible_instance_count
	_expect(count>0 and actor.spray.visible,"pressure release")
	actor.sample("death",2.)
	_expect(not actor.body.visible and actor.pool.get_shader_parameter("opacity")>0.99,"remains")
	actor.sample("spread",1.25)
	_expect(actor.body.visible and actor.spray.multimesh.visible_instance_count==count,"effect rewind")
	actor.sample("idle",0.)
	_expect(not actor.spray.visible and is_zero_approx(actor.pool.get_shader_parameter("opacity")),"stale effects")

func _check() -> void:
	root.add_child(actor)
	actor.setup()
	if not is_instance_valid(actor.body):
		push_error("missing mudbeast body")
		quit(1)
		return
	_expect(actor.body.scene_file_path==MODEL,"unexpected model")
	var players := actor.body.find_children("*","AnimationPlayer",true,false)
	_expect(not players.is_empty(),"missing animation player")
	if not players.is_empty(): _inspect(players[0])
	for reason in issues: push_error(reason)
	if issues.is_empty(): print("PASS mudbeast clips, deformation, stride and backward seeks")
	quit(int(not issues.is_empty()))
