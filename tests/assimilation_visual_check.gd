extends SceneTree
## No simulation or graphics context required. Run after the first Godot import.
const SHOW = preload("res://tools/art/assimilation/showcase.tscn")
var stage
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	if not ok and not failures.has(label): failures.append(label)

func _key(k: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = k
	event.pressed = true
	stage._unhandled_input(event)

func _clips() -> void:
	var total := 0
	for unit in 5:
		stage._switch(unit)
		var a = stage.actor
		_check(a.CLIPS.size()==a.LENGTHS.size() and a.NAMES.size()==a.CLIPS.size(),"tab count")
		for i in a.CLIPS.size():
			var clip: String = a.CLIPS[i]
			var label: String = stage.UNITS[unit]+" "+clip
			_check(a.player.has_animation(clip),label+" clip missing")
			stage._select(i)
			var duration: float = a.LENGTHS[i]
			for frame in 49:
				stage.elapsed = duration*frame/48.
				stage._display()
				_check(a.body.transform.is_finite(),label+" body transform")
				_check(stage.camera.transform.is_finite(),label+" camera")
			_check(a.player.assigned_animation==clip,label+" playback")
			if clip=="move": _check(a.body.position.z>.6,label+" travel")
			a.sample(clip,duration*.41)
			var before: Transform3D = a.body.transform
			a.sample("death" if unit!=2 else "burst",1.4)
			a.sample(clip,duration*.41)
			_check(a.body.transform.is_equal_approx(before),label+" seek")
			total+=1
	_check(total==29,"unexpected number of solo actions")

func _coroner() -> void:
	stage._switch(0)
	var a = stage.actor
	var m: MeshInstance3D = a.body.get_node("Coroner")
	# The GLB interpolates neighbouring wing poses. Check the direction
	# of the whole stroke instead of requiring a single shape at full weight.
	for t in [.028,.082]:
		a.sample("idle",t)
		var stroke := 0.
		for k in 8:
			var slot := m.find_blend_shape_by_name("Wing"+str(k))
			_check(slot>=0,"wing layer")
			if slot>=0: stroke += m.get_blend_shape_value(slot)*sin(TAU*k/8.)
		_check(stroke>.75 if t<.05 else stroke<-.75,"wing beat")
	a.sample("hook",.96)
	var tip: Vector3 = a.body.get_node("Hook").global_position
	var plate: Vector3 = a.cargo.global_transform*Vector3(0.,.24,0.)
	_check(tip.distance_to(plate)<.11,"hook missed armour")
	a.sample("hook",3.4)
	var grip: Transform3D = a.cargo.global_transform
	_check(grip.origin.y>.65,"failed lift")
	for suffix in ["L","R"]:
		var front: Vector3 = a.body.get_node("Front"+suffix).global_position
		var rear: Vector3 = a.body.get_node("Rear"+suffix).global_position
		_check(front.y<grip.origin.y+.04 and rear.y<grip.origin.y+.04,"load cradle")
	a.sample("carry",0.)
	_check(a.cargo.global_transform.is_equal_approx(grip),"carry discontinuity")
	a.sample("release",2.)
	_check(a.cargo.visible and a.cargo.position.y<.015,"cargo drop")
	a.sample("death",2.2)
	_check(not a.cargo.visible and is_zero_approx(a.body.position.y),"landing")

func _relay() -> void:
	stage._switch(5)
	var pair = stage.actor
	pair.sample("transfer",7.249)
	var before: Transform3D = pair.carrier.cargo.global_transform
	pair.sample("transfer",7.25)
	var sample_body: Node3D = pair.mother.cargo[pair.mother.HUMAN]
	_check(not pair.carrier.cargo.visible and sample_body.visible,"duplicate corpse")
	_check(before.is_equal_approx(sample_body.global_transform),"handoff alignment")
	pair.sample("transfer",9.74)
	_check(pair.mother.cargo[pair.mother.BROOD].visible and not sample_body.visible,"conversion")
	pair.sample("launch",2.0899)
	var ball: Node3D = pair.mother.cargo[pair.mother.RAT]
	var center := ball.global_transform*Vector3(0.,.65,0.)
	pair.sample("launch",2.09)
	_check(pair.rat.visible and not ball.visible,"duplicate projectile")
	_check(center.distance_to(pair.rat.global_position)<.002,"launch to bounce")
	pair.sample("launch",2.32999)
	center = pair.rat.global_position
	pair.sample("launch",2.33)
	var rolled: Vector3 = pair.rat.body.global_transform*Vector3(0.,.65,0.)
	_check(rolled.distance_to(center)<.002,"bounce to roll")
	pair.sample("launch",6.14)
	_check(pair.rat.spray.visible and not pair.rat.body.visible,"burst")
	pair.sample("transfer",7.249)
	_check(not pair.rat.visible and pair.carrier.cargo.global_transform.is_equal_approx(before),"relay rewind")

func _run() -> void:
	stage = SHOW.instantiate()
	root.add_child(stage)
	stage.set_process(false)
	_clips()
	_coroner()
	_relay()
	_key(KEY_F)
	_check(stage.unit==0,"relay toggle")
	_key(KEY_E)
	_key(KEY_3)
	_key(KEY_BRACKETRIGHT)
	_check(stage.unit==1 and stage.index==2 and stage.paused,"unit and clip controls")
	_key(KEY_Q)
	_check(stage.unit==0 and stage.index==0 and is_zero_approx(stage.elapsed),"unit reset")
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS 29 actions, pickup and release, transfer, conversion, launch and burst, seek and viewer controls")
	quit(int(not failures.is_empty()))
