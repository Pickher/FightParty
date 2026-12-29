extends SceneTree
## Isolated mudtongue poses, tip sockets and effects. No battle scene required.
const Actor := preload("res://scripts/visuals/mudtongue.gd")
const MODEL := "res://assets/models/assimilator_mudtongue/assimilator_mudtongue.glb"
const CLIPS := {"idle":2.8,"move":1.6,"ambush":2.8,"hit":.8,"death":2.6,"burn":3.4}
const TIPS := ["FrontL","FrontR","MiddleL","MiddleR","RearL","RearR"]
var actor := Actor.new()
var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok and not issues.has(reason): issues.append(reason)

func _weights(clip: String, seconds: float) -> PackedFloat32Array:
	actor.sample(clip,seconds)
	var weights := PackedFloat32Array()
	for i in actor.mesh.get_blend_shape_count():
		weights.append(actor.mesh.get_blend_shape_value(i))
	return weights

func _clips() -> void:
	for clip in CLIPS:
		if not actor.player.has_animation(clip):
			issues.append(clip+" clip missing")
			continue
		var animation: Animation = actor.player.get_animation(clip)
		_expect(absf(animation.length-CLIPS[clip])<.01,clip+" duration")
		var late := _weights(clip,animation.length*.73)
		var early := _weights(clip,animation.length*.21)
		_expect(not late.is_empty() and late!=early,clip+" no blend shape motion")
		actor.sample("idle",.4)
		_expect(_weights(clip,animation.length*.73)==late,clip+" weights changed after seek")
		if clip in ["idle","move"]:
			# Check the baked endpoint directly, before sample() wraps the time.
			var start := _weights(clip,0.)
			actor.player.seek(animation.length,true)
			for i in start.size():
				_expect(is_equal_approx(start[i],actor.mesh.get_blend_shape_value(i)),clip+" loop seam")

func _travel() -> void:
	actor.sample("move",1.6*2.25)
	_expect(is_equal_approx(actor.body.position.z,1.10*2.25),"incorrect stride")
	actor.sample("move",.8)
	var submerged: Vector3 = actor.body.position
	_expect(submerged.y<0. and is_equal_approx(submerged.z,.55),"underwater travel")
	actor.exposed = true
	actor.sample("move",.8)
	_expect(actor.body.position.is_equal_approx(Vector3(0.,0.,.55)),"exposed travel")
	actor.exposed = false
	actor.sample("move",.8)
	_expect(actor.body.position.is_equal_approx(submerged),"exposure reset")
	actor.sample("idle",0.)
	_expect(is_zero_approx(actor.body.position.z),"travel reset")

func _tips(seconds: float, clip := "ambush") -> PackedVector3Array:
	actor.sample(clip,seconds)
	var points := PackedVector3Array()
	for tip in TIPS:
		var socket: Node3D = actor.body.get_node(tip)
		points.append(socket.global_position)
	return points

func _ambush() -> void:
	var idle := _tips(0.,"idle")
	var hidden := _tips(.4)
	var splash := false
	for i in range(12,23):
		actor.sample("ambush",i*.05)
		if actor.drops.visible and actor.drops.multimesh.visible_instance_count>0: splash = true
	_expect(splash,"missing mud splash")
	# Five frames at 60 Hz. All three rows accelerate together and lock
	# briefly at the top, even when the preview seeks across the impact.
	var braced := _tips(2./3.)
	var midway := _tips(17./24.)
	var strike := _tips(.75)
	var locked := _tips(.80)
	var recoil := _tips(.875)
	var retracted := _tips(1.78)
	var submerged := _tips(2.16)
	var settled := _tips(2.8)
	for i in TIPS.size():
		_expect(hidden[i].y<idle[i].y,TIPS[i]+" missing windup dive")
		var rise := strike[i].y-braced[i].y
		_expect(rise>1.35,TIPS[i]+" short or slow strike")
		var travel := midway[i].y-braced[i].y
		_expect(travel>.35*rise and travel<.48*rise,TIPS[i]+" out of sync on thrust")
		_expect(locked[i].distance_to(strike[i])<.01,TIPS[i]+" no impact hold")
		var drop := strike[i].y-recoil[i].y
		_expect(drop>.07 and drop<.25,TIPS[i]+" incorrect recoil")
		_expect(retracted[i].y<lerpf(idle[i].y,strike[i].y,.5),TIPS[i]+" late retraction")
		_expect(submerged[i].y<strike[i].y-.75,TIPS[i]+" failed to dive")
		_expect(settled[i].distance_to(idle[i])<.01,TIPS[i]+" did not settle")
	for row in 3:
		var left := strike[2*row]
		var right := strike[2*row+1]
		_expect(left.x<0. and right.x>0.,"crossed horn pair")
		if row>0:
			_expect(strike[2*row-2].z > left.z+.3,"overlapping horn rows")
	_expect(not actor.drops.visible or actor.drops.multimesh.visible_instance_count==0,"lingering splash")
	_expect(_tips(.75)==strike,"strike rewind")

func _deaths() -> void:
	actor.sample("idle",0.)
	var skin: ShaderMaterial = actor.mesh.material_override
	var glow: float = skin.get_shader_parameter("glow")
	actor.sample("death",2.6)
	_expect(not actor.body.visible and not actor.fire.visible,"body did not sink")
	actor.sample("burn",1.)
	_expect(actor.body.visible and actor.fire.visible,"missing flames")
	actor.sample("burn",3.4)
	_expect(actor.body.visible and not actor.fire.visible,"burnt shell")
	_expect(is_zero_approx(skin.get_shader_parameter("glow")),"glowing remains")
	actor.sample("burn",1.)
	_expect(actor.fire.visible,"flames missing after rewind")
	actor.sample("idle",0.)
	_expect(actor.body.visible and not actor.fire.visible and not actor.drops.visible,"stale effects")
	_expect(is_equal_approx(skin.get_shader_parameter("glow"),glow),"glow reset")

func _check() -> void:
	root.add_child(actor)
	actor.setup()
	_expect(is_instance_valid(actor.body) and actor.body.scene_file_path==MODEL,"unexpected model")
	if issues.is_empty():
		for tip in TIPS:
			_expect(actor.body.get_node_or_null(tip) is Node3D,tip+" missing")
		_clips()
	if issues.is_empty():
		_travel()
		_ambush()
		_deaths()
	for reason in issues: push_error(reason)
	if issues.is_empty(): print("PASS mudtongue clips, travel, six spines, splash, sinking and burn")
	quit(int(not issues.is_empty()))
