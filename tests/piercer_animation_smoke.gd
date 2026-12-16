extends SceneTree
## Art-only regression checks. The actor and wave use explicit sample times.
const Actor = preload("res://scripts/visuals/piercer_actor.gd")
const Wave = preload("res://scripts/visuals/piercer_wave.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func _pose(actor: Actor) -> Array[Transform3D]:
	var result: Array[Transform3D] = [actor.rig.global_transform]
	for bone in actor.rig.get_bone_count():
		var pose: Transform3D = actor.rig.get_bone_pose(bone)
		_check(pose.is_finite(), "Finite pose for %s" % actor.rig.get_bone_name(bone))
		result.append(pose)
	return result

func _matches(a: Array[Transform3D], b: Array[Transform3D]) -> bool:
	for i in a.size():
		if not a[i].is_equal_approx(b[i]):
			return false
	return true

func _walk(actor: Actor) -> void:
	var rig: Skeleton3D = actor.rig
	actor.sample(0.0, 0.0, 0.0, 1.0, 0.0)
	var initial := _pose(actor)
	# Vary only distance. The stride must follow travel, even on a paused clock.
	actor.sample(0.0, 0.0, 0.21, 1.0, 0.0)
	var step := _pose(actor)
	for name in ["LForeHip", "RForeHip", "LHindKnee", "RHindKnee", "KeelHip"]:
		var index := rig.find_bone(name) + 1
		_check(index > 0 and not step[index].is_equal_approx(initial[index]), "Stride articulates " + name)
	actor.sample(0.0, PI * 0.5, 0.21, 1.0, 0.0)
	_check(not _matches(step, _pose(actor)), "Heading turns the actor")

func _burrow(actor: Actor) -> void:
	actor.sample(1.0, 0.0, 0.0, 0.0, 0.0)
	var standing := _pose(actor)
	actor.sample(1.0, 0.0, 0.0, 0.0, 0.0, 0.03)
	_check(_matches(standing, _pose(actor)), "No attack on the surface")
	actor.sample(1.0, 0.0, 0.0, 0.0, 0.45)
	var digging := _pose(actor)
	actor.sample(1.0, 0.0, 0.0, 0.0, 0.45, 0.03)
	_check(_matches(digging, _pose(actor)), "No attack during deployment")
	actor.sample(1.0, 0.0, 0.0, 0.0, 1.0)
	var buried := _pose(actor)
	_check(not _matches(standing, digging) and not _matches(digging, buried), "Distinct dig and hold poses")
	actor.sample(1.0, 0.0, 0.0, 0.0, 1.0, -0.10)
	var charge := _pose(actor)
	actor.sample(1.0, 0.0, 0.0, 0.0, 1.0, 0.04)
	_check(not _matches(buried, charge) and not _matches(charge, _pose(actor)), "Anticipation and recoil while buried")
	actor.sample(1.5, 0.0, 0.0, 0.0, 0.5, INF, INF, true)
	_check(not _matches(buried, _pose(actor)), "Unburrowing leaves the deployed pose")
	for depth in [0.0, 1.0]:
		actor.sample(1.0, 0.0, 0.0, 0.0, depth, INF, 0.16)
		var fall := _pose(actor)
		_check(not _matches(standing if depth == 0.0 else buried, fall), "Death reacts at depth %s" % depth)
		actor.sample(4.0, 0.0, 0.0, 0.0, depth, INF, Actor.DEATH_TIME + 0.01)
		_check(not actor.shell.is_visible_in_tree(), "Remains disappear at depth %s" % depth)
		actor.sample(1.0, 0.0, 0.0, 0.0, 0.45)
		_check(actor.shell.is_visible_in_tree() and _matches(digging, _pose(actor)), "Seek restores the exact digging pose")

func _spine_scale(wave: Wave) -> void:
	# Seed zero produces a mass of 1.19 in the first cluster. At 90 ms
	# all three spines in it have cleared the soil, including the later pair.
	var first := 0.59 * wave._length / wave._groups
	wave.sample(first / wave._speed + 0.09)
	var bank: MultiMesh = wave._spines
	_check(bank.visible_instance_count >= 3, "A main spine and two side spines overlap")
	if DisplayServer.get_name() == "headless" and bank.get_instance_transform(0) == Transform3D.IDENTITY:
		print("MultiMesh transform readback unavailable. Run the art check with GL to verify spine size.")
		return
	var original := Vector3(0.92, 1.27, 1.12) * 1.19
	for j in 3:
		var relative := 1.0 if j == 0 else 0.44 + 0.09 * sin(float(j))
		var scale := bank.get_instance_transform(j).basis.get_scale()
		_check(scale.is_equal_approx(original * relative * 0.35), "All axes at 35 percent of original size for spine %d" % j)

func _wave() -> void:
	var wave := Wave.new()
	root.add_child(wave)
	wave.setup()
	_check(is_equal_approx(wave.duration(), 12.0/9.2857 + Wave.LINGER), "Travel across the configured twelve cells")
	wave.sample(-0.01)
	_check(not wave.visible, "No spikes before release")
	_spine_scale(wave)
	wave.sample(0.48)
	_check(wave.visible, "Wave travels independently after the launcher is gone")
	wave.sample(wave.duration())
	_check(not wave.visible, "Retire the wave after the last debris")
	wave.sample(0.48)
	_check(wave.visible, "Seeking back restores the wave")
	wave.free()

func _run() -> void:
	var actor := Actor.new()
	root.add_child(actor)
	actor.setup(17)
	_check(actor.rig.get_bone_count() == 21 and actor.shell.skin.get_bind_count() == 21, "Bound scan skeleton")
	_check(actor.shell.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() == 7886 * 3, "Original triangle count")
	_walk(actor)
	_burrow(actor)
	actor.free()
	_wave()
	print("Piercer art failures: ", failures)
	quit(1 if failures else 0)
