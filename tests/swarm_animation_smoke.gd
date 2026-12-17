extends SceneTree
## Sample the imported rigs directly. No game, clock advancement or simulation.
const Zergling = preload("res://scripts/visuals/zergling_actor.gd")
const Baneling = preload("res://scripts/visuals/baneling_actor.gd")
const Mutalisk = preload("res://scripts/visuals/mutalisk_actor.gd")
const FX = preload("res://scripts/visuals/swarm_effect.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: ", label)
		failures += 1


func _pose(rig: Skeleton3D) -> Dictionary:
	var result := {"root":rig.global_transform}
	for i in rig.get_bone_count():
		result[rig.get_bone_name(i)] = rig.get_bone_pose(i)
	for joint in result:
		_check(result[joint].is_finite(), "Finite transform for " + str(joint))
	return result


func _same(a: Dictionary, b: Dictionary) -> bool:
	for joint in a:
		if not a[joint].is_equal_approx(b[joint]):
			return false
	return true


func _claws(actor: Zergling, rig: Skeleton3D) -> void:
	actor.sample(1, 0, 0, 0, -0.08)
	var wind := _pose(rig)
	actor.sample(1, 0, 0, 0, 0)
	var left := _pose(rig)
	actor.sample(1, 0, 0, 0, 0, INF, 0, 1)
	var right := _pose(rig)
	_check(not wind.Jaw.is_equal_approx(left.Jaw) and not wind.LHook.is_equal_approx(left.LHook),
			"Jaw and leading claw snap together at contact")
	_check(not left.LScythe.is_equal_approx(right.LScythe) and not left.RScythe.is_equal_approx(right.RScythe),
			"Alternating attacks swap the leading scythe")


func _acid(actor: Baneling, rig: Skeleton3D) -> void:
	var coat := actor.shell.material_override as ShaderMaterial
	actor.sample(1, 0, 0, 0, -0.17)
	var early := _pose(rig)
	actor.sample(1, 0, 0, 0, 0)
	var armed := _pose(rig)
	_check(armed.Bladder.basis.get_scale().x > early.Bladder.basis.get_scale().x
			and coat.get_shader_parameter("age") < 0, "Charge swells the sacs without rupturing")
	actor.sample(1, 0, 0, 0, INF, 0.3)
	_check(is_equal_approx(coat.get_shader_parameter("age"), 0.3), "Death drives shell fracture")
	actor.sample(1, 0, 0, 0)
	_check(coat.get_shader_parameter("age") < 0 and coat.get_shader_parameter("pressure") == 0.0,
			"Seeking to idle restores the intact shell")


func _flight(actor: Mutalisk, rig: Skeleton3D) -> void:
	actor.sample(1, 0, 0, 0, -0.10)
	var wind := _pose(rig)
	var wound := actor.muzzle()
	actor.sample(1, 0, 0, 0, 0)
	var release := _pose(rig)
	var muzzle := actor.muzzle()
	_check(muzzle.is_finite() and muzzle.y > 0 and muzzle.distance_to(wound) > 0.05
			and not wind.Crown.is_equal_approx(release.Crown), "Tail swings open for airborne release")
	actor.sample(1, PI * 0.5, 0, 0, 0)
	_check(actor.muzzle().distance_to(muzzle.rotated(Vector3.UP, -PI * 0.5)) < 0.0001,
			"Projectile outlet follows the animated tail through a turn")
	actor.sample(1, 0, 0, 0, INF, Mutalisk.FALL_TIME)
	_check(actor.muzzle().y < muzzle.y, "The flyer drops to ground level")


func _exercise(actor, kind: String, duration: float, limbs: Array) -> void:
	root.add_child(actor)
	actor.setup(17)
	var rig := actor.find_child("Skeleton3D", true, false) as Skeleton3D
	var shell := rig.get_node("Carapace") as MeshInstance3D
	_check(shell.skin.get_bind_count() == rig.get_bone_count(), kind + " binds the full skeleton")
	actor.sample(1, 0, 0, 0)
	var idle := _pose(rig)
	actor.sample(1, 0, 0, 1)
	var start := _pose(rig)
	_check(not _same(idle, start), kind + " enters motion")
	actor.sample(1, 0, 0.23, 1)
	var travel := _pose(rig)
	for joint in limbs:
		_check(not travel[joint].is_equal_approx(start[joint]), kind + " articulates " + joint)
	actor.sample(1, 0, 0, 0, 0)
	_check(not _same(idle, _pose(rig)), kind + " attacks")
	match kind:
		"zergling": _claws(actor, rig)
		"baneling": _acid(actor, rig)
		"mutalisk": _flight(actor, rig)
	actor.sample(1, 0, 0, 0, INF, 0.38)
	_check(shell.is_visible_in_tree() and not _same(idle, _pose(rig)), kind + " death changes pose")
	actor.sample(1, 0, 0, 0, INF, duration + 0.01)
	_check(not shell.is_visible_in_tree(), kind + " disappears after death")
	actor.sample(1, 0, 0.23, 1)
	_check(shell.is_visible_in_tree() and _same(travel, _pose(rig)), kind + " rewinds to exact motion pose")
	actor.free()


func _effects() -> void:
	var acid := FX.new()
	root.add_child(acid)
	acid.setup_burst("baneling", Vector3.ZERO, 0.875, 17)
	acid.sample(-0.01)
	_check(not acid.visible, "No splash before contact")
	acid.sample(0.1)
	_check(acid.visible and acid._beads.visible_instance_count > 0, "Contact sprays acid")
	acid.sample(acid.duration())
	_check(not acid.visible, "Acid residue expires")
	acid.free()
	var blade := FX.new()
	root.add_child(blade)
	blade.setup_glaive(Vector3.UP, Vector3.RIGHT * 3, 0.15, 0, 17)
	blade.sample(0.075)
	var midway := blade._blade.global_transform
	_check(midway.is_finite() and is_equal_approx(midway.origin.x, 1.5)
			and midway.origin.y > 0.5, "Glaive arcs above the direct path")
	blade.sample(0.15, Vector3.INF, false)
	_check(not blade.visible, "No splash for a cancelled hit")
	blade.sample(0.15)
	_check(blade.visible and not blade._blade.visible, "Confirmed impact replaces the blade")
	blade.sample(0.075)
	_check(blade._blade.visible and midway.is_equal_approx(blade._blade.global_transform),
			"Seeking back restores the flying blade")
	blade.free()


func _run() -> void:
	const LEGS := ["LForeHip", "RForeHip", "LHindKnee", "RHindKnee"]
	_exercise(Zergling.new(), "zergling", Zergling.DEATH_TIME, LEGS)
	_exercise(Baneling.new(), "baneling", Baneling.DEATH_TIME, LEGS)
	_exercise(Mutalisk.new(), "mutalisk", Mutalisk.DEATH_TIME, ["LArm", "RArm", "LWrist", "RWeb"])
	_effects()
	print("Swarm animation failures: ", failures)
	quit(1 if failures else 0)
