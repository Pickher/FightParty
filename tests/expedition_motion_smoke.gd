extends SceneTree
## Standalone clip sampling. Does not instantiate a battle or advance simulation.
const Actor = preload("res://tools/art/expedition/expedition_actor.gd")
const Stage = preload("res://tools/art/expedition/showcase.gd")
var failures := 0
var clips := 0
var frames := 0

func _initialize() -> void:
	call_deferred("_check")

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error(reason)

func _check() -> void:
	for n in Actor.UNIT_KEYS.size():
		var actor := Actor.new()
		root.add_child(actor)
		actor.setup(Actor.UNIT_KEYS[n])
		var bones := actor.rig.get_bone_count()
		check(bones >= 10,actor.key+" skeleton")
		for clip in Stage.CLIPS[n]:
			var label: String = actor.key+"/"+clip
			check(actor.player.has_animation(clip),label+" animation")
			if not actor.player.has_animation(clip): continue
			clips += 1
			var initial: Array[Transform3D] = []
			var travel := 0.
			var burst := 0
			var loop_gap := 0.
			for frame in 41:
				frames += 1
				actor.sample(clip,frame/40.)
				burst = maxi(burst,actor.fx.glow.multimesh.visible_instance_count)
				for bone in bones:
					var pose := actor.rig.get_bone_global_pose(bone)
					check(pose.is_finite(),label+" invalid pose")
					if not frame: initial.append(pose)
					var diff := initial[bone].origin.distance_to(pose.origin)
					diff += (pose.basis.x-initial[bone].basis.x).length()+(pose.basis.y-initial[bone].basis.y).length()
					travel = maxf(travel,diff)
					if frame==40: loop_gap = maxf(loop_gap,diff)
				for socket in actor.sockets:
					check(actor.mount(socket).is_finite(),label+" invalid attachment")
			check(travel > .01,label+" static clip")
			if clip in ["idle","move"]:
				check(loop_gap < .012,label+" loop seam "+str(loop_gap))
			if clip not in ["idle","move","turn"]:
				check(burst > 0,label+" empty effect")
		for shot in Actor.Effects.salvos(actor.key):
			actor.sample(shot[0],shot[1])
			var p := actor.mount(shot[2]).origin
			check(p.distance_to(actor.origins[shot[3]])<.002,actor.key+" muzzle drift")
		print(actor.key," | ",bones," bones | ",actor.player.get_animation_list())
		actor.free()
	print("Clip checks: ",clips," actions, ",frames," samples, ",failures," failures.")
	quit(1 if failures else 0)
