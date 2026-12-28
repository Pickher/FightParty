extends SceneTree
## Isolated motion, continuous spray and two mutually exclusive death effects.
const Infector := preload("res://scripts/visuals/infector.gd")
const MODEL := "res://assets/models/assimilator_infector/assimilator_infector.glb"
const CLIPS := {"idle":2.6,"move":1.6,"spit":3.4,"hit":.8,"death":2.8,"burn":4.2}
const Liquid := Infector.Liquid
var actor := Infector.new()
var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok and not issues.has(reason): issues.append(reason)

func _weights(clip: String, seconds: float) -> PackedFloat32Array:
	actor.sample(clip,seconds)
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
		actor.sample("move",1.6*2.25)
		_expect(is_equal_approx(actor.body.position.z,1.10*2.25),"incorrect stride")
		_expect(_weights(clip,animation.length*.73)==late,clip+" weights changed after seek")
		if clip!="move": _expect(is_zero_approx(actor.body.position.z),clip+" retained travel")
	for clip in ["idle","move"]:
		# Sample the baked endpoint directly. sample() would wrap back to zero.
		var start := _weights(clip,0.)
		var socket: Vector3 = actor.mouth.position
		player.seek(player.current_animation_length,true)
		for i in start.size():
			_expect(is_equal_approx(start[i],actor.mesh_node.get_blend_shape_value(i)),clip+" loop seam")
		_expect(socket.is_equal_approx(actor.mouth.position),clip+" mouth loop seam")
	actor.sample("move",0.)
	_expect(is_zero_approx(actor.body.position.z),"move rewind")

func _check_spit() -> void:
	var fx := actor.liquid
	actor.sample("spit",.70)
	_expect(not fx.jet.visible and fx.drops.visible,"missing or premature mouth release")
	_expect(fx.drops.multimesh.visible_instance_count==1,"unexpected droplets before release")
	if DisplayServer.get_name() != "headless":
		var bead := fx.drops.multimesh.get_instance_transform(0).origin
		_expect(bead.distance_to(actor.mouth.position)<.01,"detached bead")
	for i in range(1,80):
		var t := Liquid.RELEASE+i*.02
		actor.sample("spit",t)
		_expect(fx.jet.visible,"interrupted spray")
		_expect(fx.stream_point(t,0.).distance_to(actor.mouth.position)<.003,"detached stream")
		_expect(fx.patch.visible==(t>=Liquid.RELEASE+Liquid.TRAVEL),"mistimed pool")
		# Track the same parcel through its flight. At Z=2.40 the highest
		# spread pose of the mudbeast is 1.53. Leave room for the jet and beads.
		var mouth := fx.stream_point(t,0.)
		var end := fx.stream_point(t+Liquid.TRAVEL,1.)
		var u := (2.4-mouth.z)/(end.z-mouth.z)
		var over := fx.stream_point(t+u*Liquid.TRAVEL,u)
		_expect(absf(over.z-2.4)<.001 and over.y>2.,"low arc over front rank")
		var velocity := INF
		for j in 8:
			var a := j/8.
			var b := (j+1)/8.
			var dy := fx.stream_point(t+b*Liquid.TRAVEL,b).y-fx.stream_point(t+a*Liquid.TRAVEL,a).y
			_expect(dy<velocity,"spray lost downward acceleration")
			velocity = dy
		if t>=Liquid.RELEASE+Liquid.TRAVEL:
			var tip := fx.stream_point(t,1.)
			_expect(absf(tip.y)<.001 and tip.distance_to(Liquid.TARGET)<.285,"missed target")
	actor.sample("spit",2.52)
	_expect(fx.jet.visible and fx.patch.visible,"missing tail after recoil")
	var count := fx.drops.multimesh.visible_instance_count
	var mid := fx.stream_point(2.52,.6)
	actor.sample("spit",Liquid.STOP+Liquid.TRAVEL-.01)
	_expect(fx.jet.visible,"tail disappeared before impact")
	actor.sample("spit",Liquid.STOP+Liquid.TRAVEL)
	_expect(not fx.jet.visible and fx.drops.visible and fx.patch.visible,"tail failed to land")
	actor.sample("death",1.2)
	actor.sample("spit",2.52)
	_expect(fx.jet.visible and count==fx.drops.multimesh.visible_instance_count,"jet rewind")
	_expect(mid.is_equal_approx(fx.stream_point(2.52,.6)),"spray changed on rewind")

func _check_deaths() -> void:
	var fx := actor.liquid
	var left: Node3D = actor.body.get_node("CapLeft")
	var right: Node3D = actor.body.get_node("CapRight")
	actor.sample("death",.54)
	_expect(not fx.drops.visible and left.scale.x<.01 and right.scale.x<.01,"early rupture")
	actor.sample("death",.56)
	_expect(actor.left.position.distance_to(fx.tanks[0])<.002,"left tank drift")
	_expect(actor.right.position.distance_to(fx.tanks[1])<.002,"right tank drift")
	actor.sample("death",.68)
	_expect(fx.drops.visible and fx.flash.visible and fx.patch.visible,"missing acid splash")
	_expect(left.scale.x>.99 and right.scale.x>.99 and not actor.fire.visible,"lid release")
	_expect(Infector.splash_reaches("death",.5,.7,Vector2(1.4,0.)),"missed nearby unit")
	_expect(not Infector.splash_reaches("death",.5,.7,Vector2(1.4,1.4)),"splash too far")
	_expect(not Infector.splash_reaches("death",.56,.7,Vector2.ZERO),"duplicate splash")
	_expect(not Infector.splash_reaches("burn",.4,.7,Vector2.ZERO),"burn hit nearby unit")
	var burst_pose := _weights("death",2.8)
	_expect(left.position.x < -1. and right.position.x>1.,"caps did not separate")
	_expect(not fx.drops.visible and not fx.flash.visible,"burst failed to dissipate")
	actor.sample("burn",.9)
	_expect(left.scale.x<.01 and right.scale.x<.01,"burn ejected caps")
	_expect(actor.fire.visible and not fx.drops.visible and not fx.patch.visible,"stale burst")
	var husk := _weights("burn",4.2)
	_expect(not actor.fire.visible and husk!=burst_pose and actor.left.position.y<.75,"missing husk")
	_expect(is_equal_approx(actor.skin.get_shader_parameter("scorch"),1.),"missing char")
	actor.sample("idle",0.)
	_expect(is_zero_approx(actor.skin.get_shader_parameter("scorch")),"persistent char")
	_expect(not fx.jet.visible and not fx.drops.visible and not fx.patch.visible,"stale effects")

func _check() -> void:
	root.add_child(actor)
	actor.setup()
	_expect(is_instance_valid(actor.body) and actor.body.scene_file_path==MODEL,"unexpected model")
	if issues.is_empty():
		var players := actor.body.find_children("*","AnimationPlayer",true,false)
		_expect(not players.is_empty(),"missing animation player")
		if not players.is_empty(): _inspect(players[0])
	if issues.is_empty():
		_check_spit()
		_check_deaths()
	for reason in issues: push_error(reason)
	if issues.is_empty(): print("PASS infector motion, spray, splash radius, lids, burn and backward seeks")
	quit(int(not issues.is_empty()))
