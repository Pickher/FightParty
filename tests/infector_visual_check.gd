extends SceneTree
## Isolated morph, stride and mouth-to-impact checks. No battle scene required.
const Infector := preload("res://scripts/visuals/infector.gd")
const MODEL := "res://assets/models/assimilator_infector/assimilator_infector.glb"
const CLIPS := {"idle":2.6,"move":1.6,"spit":2.2,"hit":.8,"death":2.4}
const TARGET := Vector3(0.,0.,4.6)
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
	actor.sample("spit",.4)
	var windup: Vector3 = actor.mouth.global_position
	actor.sample("spit",.799)
	_expect(not actor.bolt.visible and actor.drops.visible,"missing or premature mouth release")
	_expect(actor.drops.multimesh.visible_instance_count==1,"unexpected droplets before release")
	# Godot's headless dummy renderer returns identity for every MultiMesh transform.
	if DisplayServer.get_name() != "headless":
		var bead := actor.drops.multimesh.get_instance_transform(0).origin
		_expect(bead.distance_to(actor.mouth.position)<.01,"detached bead")
	actor.sample("spit",.8)
	var launch: Vector3 = actor.mouth.global_position
	_expect(windup.distance_to(launch)>.001,"static mouth")
	_expect(actor.bolt.visible and actor.bolt.global_position.distance_to(launch)<.01,"mouth release")
	var previous := launch
	var halfway := Vector3.ZERO
	for i in range(1,66):
		actor.sample("spit",.8+i*.01)
		var point: Vector3 = actor.bolt.global_position
		_expect(actor.bolt.visible and point.distance_to(previous)<.2,"broken flight")
		if i==33: halfway = point
		previous = point
	# Check the final visible position before the actor hides the projectile.
	actor.sample("spit",1.459)
	_expect(actor.bolt.global_position.distance_to(previous)<.2,"jump at impact")
	_expect(actor.bolt.visible and actor.bolt.global_position.distance_to(TARGET)<.02,"missed impact")
	actor.sample("spit",1.46)
	_expect(not actor.bolt.visible,"projectile past impact")
	_expect(actor.patch.visible and actor.patch.position.distance_to(TARGET)<.01,"impact patch")
	actor.sample("spit",1.62)
	var count := actor.drops.multimesh.visible_instance_count
	_expect(actor.drops.visible and count>0,"missing splash")
	actor.sample("death",2.4)
	_expect(not actor.drops.visible and not actor.patch.visible,"splash persisted into death")
	_expect(is_equal_approx(actor.skin.get_shader_parameter("expired"),1.),"reservoirs still glowing")
	actor.sample("spit",1.62)
	_expect(actor.drops.visible and count==actor.drops.multimesh.visible_instance_count,"splash rewind")
	actor.sample("spit",1.13)
	_expect(actor.bolt.visible and actor.bolt.global_position.is_equal_approx(halfway),"flight rewind")
	actor.sample("idle",0.)
	_expect(actor.body.visible and not actor.bolt.visible,"stale projectile or hidden actor")
	_expect(not actor.patch.visible and not actor.drops.visible,"stale liquid effects")

func _check() -> void:
	root.add_child(actor)
	actor.setup()
	_expect(is_instance_valid(actor.body) and actor.body.scene_file_path==MODEL,"unexpected model")
	if issues.is_empty():
		var players := actor.body.find_children("*","AnimationPlayer",true,false)
		_expect(not players.is_empty(),"missing animation player")
		if not players.is_empty(): _inspect(players[0])
	if issues.is_empty(): _check_spit()
	for reason in issues: push_error(reason)
	if issues.is_empty(): print("PASS infector clips, stride, mouth release, flight and backward seeks")
	quit(int(not issues.is_empty()))
