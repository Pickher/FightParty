extends SceneTree
## Isolated skin, grip and sprite checks. No game or battle scene is loaded.
const Actor := preload("res://tools/art/expedition_assault_actor.gd")
const Portrait := preload("res://scripts/recruit_portrait.gd")
const Visual := preload("res://scripts/rifle_visual.gd")
const DIRECTORY := "res://assets/units/expedition_assault/"
const FALLS := ["death","burn","corrode"]
const WRISTS := {"R":Vector3(-.088,0.,.04),"L":Vector3(.24,-.047,-.078)}
const GRADE := .948/2.868
var actor := Actor.new()
var visual := Visual.new()
var errors: Array[String] = []
var samples := 0
var max_gap := 0.

func _initialize() -> void:
	call_deferred("_inspect")

func _check(ok: bool, reason: String) -> void:
	if not ok and not errors.has(reason):
		errors.append(reason)

func _joint(bone: String) -> Transform3D:
	return actor.skeleton.get_bone_global_pose(actor.skeleton.find_bone(bone))

func _check_grip() -> void:
	var gun := _joint("Carbine")
	for side in WRISTS:
		var wrist := _joint("Hand"+side).origin
		max_gap = maxf(max_gap,wrist.distance_to(gun*WRISTS[side]))

func _clearance(foot: Transform3D, slope: float) -> float:
	# Heel and toe can roll off the ground. Measure the sole instead of the ankle.
	var height := INF
	for point in [Vector3(-.0842,-.163,0),Vector3(.1773,-.163,0),Vector3(.2281,-.1552,0),Vector3(.2398,-.1474,0)]:
		var p: Vector3 = foot*point
		height = minf(height,p.y-slope*p.x)
	return height

func _check_stride(state: String) -> void:
	var slope := GRADE if state=="board" else (-GRADE if state=="exit" else 0.)
	var span := 0.
	var air := 0.
	var support_bias := 0
	# Sample more densely than the sprite sheets to catch the brief flight phase.
	for i in 64:
		actor.pose(state,i/64.)
		samples += 1
		_check_grip()
		var left := _joint("BootL")
		var right := _joint("BootR")
		var l := _clearance(left,slope)
		var r := _clearance(right,slope)
		_check(minf(l,r)>-.008,state+" foot through floor")
		air = maxf(air,minf(l,r))
		span = maxf(span,left.origin.distance_to(right.origin))
		support_bias += int(l<.01)-int(r<.01)
	_check(span>.5 and air<.045,state+" stride length or suspension")
	if state=="move":
		_check(air>.01 and abs(support_bias)<5,"run lacks symmetric toe-off")
	if state=="limp":
		_check(air<.01 and support_bias>8,"limp should favor the healthy left leg")

func _check_sheet(state: String, entry: Dictionary) -> void:
	var count := int(Visual.ASSAULT_COUNTS[state])
	var fps := float(Visual.ASSAULT_FPS[state])
	_check(int(entry.frames)==count and is_equal_approx(entry.fps,fps),state+" timing mismatch")
	var intervals := count if entry.loop else count-1
	_check(is_equal_approx(intervals/fps,entry.seconds),state+" duration mismatch")
	var atlas := visual.assault_texture(state)
	_check(atlas != null and atlas.resource_path==DIRECTORY+entry.texture,state+" texture")
	_check(atlas != null and atlas.get_size()==Vector2(192*count,192*8),state+" sheet dimensions")
	for direction in 8:
		var heading := PI*direction/4.
		for frame in count:
			actor.pose(state,float(frame)/intervals,heading)
			samples += 1
			_check(actor.flash.visible==(state=="fire"),state+" muzzle flash")
			if state in FALLS: continue
			_check_grip()
			if state=="fire":
				var forward := actor.global_basis*_joint("Carbine").basis.x
				_check(forward.dot(Vector3(cos(heading),0.,sin(heading)))>.98,"muzzle bearing")
				_check(actor.sparks.multimesh.visible_instance_count>0,"empty muzzle flash")
			if state in ["idle","fire"]:
				var support := minf(_joint("BootR").origin.y,_joint("BootL").origin.y)
				_check(absf(support-.163)<.01,state+" support foot")
	if state in FALLS:
		_check(_joint("Hips").origin.y<.32 and _joint("Head").origin.y<.38,state+" did not settle")
		_check(Visual.frame_for(Visual.ASSAULT,state,60.)==count-1,state+" death wraps")

func _check_retention(entry: Dictionary) -> void:
	_check(entry.get("hold_last_frame",false),"corrosion must retain final pose")
	var unit := {"id":7,"team":0,"kind":Visual.ASSAULT,"pos":Vector2(3,4),"prev":Vector2(3,4)}
	var death := {"type":"death","id":7,"pos":unit.pos,"death_style":"corrode"}
	visual.observe([unit])
	visual.event(death,{7:unit},[],true)
	visual.observe([])
	visual.update(float(entry.seconds)*.5)
	_check(visual.take_corroded(7).is_empty(),"early conversion handoff")
	visual.update(60.)
	var held := visual.take_corroded(7)
	_check(held.get("pos")==unit.pos and held.get("impulse")==Vector2.ZERO,"corroded body lost or displaced")
	_check(visual.take_corroded(7).is_empty(),"duplicate conversion handoff")

func _inspect() -> void:
	root.add_child(actor)
	actor.setup()
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIRECTORY+"manifest.json"))
	for thumbnail in [false,true]:
		var texture := Portrait._texture(Visual.ASSAULT,thumbnail)
		_check(texture!=null and texture!=Portrait._texture("rifle",thumbnail),"missing or shared assault portrait")
	var clips: Dictionary = spec.animations.merged(spec.transport)
	for state in Visual.ASSAULT_COUNTS.keys()+["board","exit","cabin"]:
		if not clips.has(state) or not actor.player.has_animation(state):
			errors.append(state+" clip missing")
			continue
		var entry: Dictionary = clips[state]
		var duration := actor.player.get_animation(state).length
		_check(absf(duration-float(entry.seconds))<.01,state+" clip timing")
		_check(bool(entry.loop)==(state not in FALLS),state+" loop mode")
		if Visual.ASSAULT_COUNTS.has(state):
			_check_sheet(state,entry)
		if Visual.STRIDES.has(state) or spec.transport.has(state):
			_check(is_equal_approx(entry.stride,Visual.STRIDES.get(state,1.26)),state+" stride mismatch")
			_check_stride(state)
	if spec.animations.has("corrode"): _check_retention(spec.animations.corrode)
	_check(max_gap<.012,"hand slips off weapon")
	print("Assault poses ",samples,", maximum grip error ",max_gap,", failures ",errors.size())
	for reason in errors: push_error(reason)
	quit(0 if errors.is_empty() else 1)
