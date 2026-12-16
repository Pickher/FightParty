extends SceneTree
## Sample the player's uploaded rig directly, without a match or gameplay clock.
const Insect = preload("res://scripts/visuals/broodling_actor.gd")
const Death = preload("res://scripts/visuals/broodling_death.gd")
const FEET := Vector3(2, 0, 5)
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: ", label)
		failures += 1

func _insect() -> Insect:
	var bug := Insect.new()
	root.add_child(bug)
	bug.setup()
	bug.ground_pose(FEET, 0, 0, INF, INF, 1.0)
	return bug

func _plates() -> void:
	var bug := _insect()
	var surface := bug._surface.mesh.surface_get_arrays(0)
	var ids: PackedInt32Array = surface[Mesh.ARRAY_INDEX]
	var pivots: PackedVector2Array = surface[Mesh.ARRAY_TEX_UV2]
	var centers := {}
	for j in range(0,ids.size(),3):
		var pivot := pivots[ids[j]]
		if pivot != pivots[ids[j+1]] or pivot != pivots[ids[j+2]]:
			_check(false, "Every triangle stays on a single plate")
			break
		centers[pivot] = true
	_check(centers.size() > 8, "Separate shell, hooks, limbs and tail sections")
	bug.free()

func _movement_and_bite() -> void:
	var bug := _insect()
	var rest := bug.transform
	bug.ground_pose(FEET, 0, 0, INF, INF, 0.001)
	_check(bug.visible and bug.transform.is_equal_approx(rest), "No shrinking before expiry")
	var arm := bug._rig.get_bone_pose_rotation(bug._arms[0])
	bug.ground_pose(FEET, 0, 0.14, INF, INF, 1.0)
	_check(not arm.is_equal_approx(bug._rig.get_bone_pose_rotation(bug._arms[0])), "Travel drives the foreleg")
	bug.ground_pose(FEET, 0, 0, -0.10, INF, 1.0)
	var open: Array[Quaternion] = []
	for jaw in bug._jaws:
		open.append(bug._rig.get_bone_pose_rotation(jaw))
	bug.ground_pose(FEET, 0, 0, 0.0, INF, 1.0)
	for side in 2:
		var closed := bug._rig.get_bone_pose_rotation(bug._jaws[side])
		_check(not closed.is_equal_approx(open[side]), "Both jaws close at contact")
	var reach := bug.position.x - FEET.x
	_check(reach > 0.0 and reach < Insect.WIDTH * 0.5, "A short bite within the footprint")
	bug.ground_pose(FEET, 0, 0, 0.5, INF, 1.0)
	_check(bug.transform.is_equal_approx(rest), "Recover before the next bite")
	bug.free()

func _ending(kind: int) -> void:
	var bug := _insect()
	var death := Death.new()
	root.add_child(death)
	death.setup(bug, FEET, 0.0, kind, 17)
	_check(bug.get_parent() == death and death.kind == kind, "Reuse the insect for the requested ending")
	var mid := 0.55 if kind == Death.WITHER else 0.3
	death.sample(mid)
	var pose := bug.global_transform
	_check(death.visible and pose.is_finite(), "Valid mid-death pose %d" % kind)
	if kind == Death.WITHER:
		_check(bug.scale.y < 0.5 and bug.scale.y < bug.scale.x, "Expiry collapses the body toward the floor")
	else:
		var coat := bug._surface.material_override as ShaderMaterial
		_check(bug._surface.is_visible_in_tree() and coat != null, "The original shell takes the death shader")
		if kind == Death.BURN and coat != null:
			var age = coat.get_shader_parameter("age")
			_check(age is float and is_equal_approx(age, mid), "Charring follows the animation clock")
	death.sample(mid)
	_check(pose.is_equal_approx(bug.global_transform), "Pause holds death pose %d" % kind)
	death.sample(death.duration())
	_check(not death.visible, "No residue after death %d" % kind)
	death.free()

func _run() -> void:
	_plates()
	_movement_and_bite()
	for kind in [Death.BURST, Death.BURN, Death.WITHER]:
		_ending(kind)
	print("Broodling animation failures: ", failures)
	quit(1 if failures else 0)
