extends SceneTree
## Isolated skin, grip and sprite checks. No game or battle scene is loaded.
const Actor := preload("res://tools/art/expedition_assault_actor.gd")
const Portrait := preload("res://scripts/recruit_portrait.gd")
const Visual := preload("res://scripts/rifle_visual.gd")

func _initialize() -> void:
	call_deferred("_inspect")

func _joint(rig: Skeleton3D, bone: String) -> Transform3D:
	return rig.get_bone_global_pose(rig.find_bone(bone))

func _inspect() -> void:
	var actor := Actor.new()
	root.add_child(actor)
	actor.setup()
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/units/expedition_assault/manifest.json"))
	var errors: Array[String] = []
	for thumbnail in [false, true]:
		var texture := Portrait._texture(Visual.ASSAULT, thumbnail)
		if texture == null or texture == Portrait._texture("rifle", thumbnail):
			errors.append("missing or shared assault portrait")
	var samples := 0
	var max_gap := 0.
	var max_height := 0.
	var stride := 0.
	var rig := actor.skeleton
	var wrists := {"R":Vector3(-.088,.0,.04), "L":Vector3(.24,-.047,-.078)}
	for state in Visual.COUNTS:
		var animation: Dictionary = spec.animations[state]
		var count := int(Visual.COUNTS[state])
		if int(animation.frames) != count or float(animation.fps) != Visual.FPS[state]:
			errors.append(state+" timing mismatch")
		if not actor.player.has_animation(state):
			errors.append(state+" clip missing")
			continue
		var duration := float(count if animation.loop else count-1)/float(animation.fps)
		if absf(actor.player.get_animation(state).length-duration) > .01:
			errors.append(state+" clip timing")
		var atlas: Texture2D = Visual.ASSAULT_TEXTURES[state]
		if atlas.get_size() != Vector2(192*count,192*8):
			errors.append(state+" sheet dimensions")
		for direction in 8:
			var heading := PI*direction/4.
			for frame in count:
				var phase := float(frame)/(count if animation.loop else count-1)
				actor.pose(state,phase,heading)
				samples += 1
				if state=="death":
					continue
				var right := _joint(rig,"BootR").origin
				var left := _joint(rig,"BootL").origin
				var support := minf(right.y, left.y)
				max_height = maxf(max_height,absf(support-.163))
				if state=="move":
					stride = maxf(stride,left.distance_to(right))
				var gun := _joint(rig,"Carbine")
				for side in wrists:
					var wrist := _joint(rig,"Hand"+side).origin
					max_gap = maxf(max_gap, wrist.distance_to(gun*wrists[side]))
				if state=="fire":
					var forward := actor.global_basis*gun.basis.x
					if forward.dot(Vector3(cos(heading),0.,sin(heading))) < .98 or not actor.flash.visible:
						errors.append("muzzle bearing or flash")
	if max_gap>.012:
		errors.append("hand slips off weapon")
	if max_height>.01 or stride<.60:
		errors.append("support foot or stride")
	if actor.flash.visible or _joint(rig,"Hips").origin.y>.24:
		errors.append("death pose")
	print("Assault poses ",samples,", grip error ",max_gap,", planted foot error ",max_height,", stride ",stride)
	for reason in errors:
		push_error(reason)
	quit(0 if errors.is_empty() else 1)
