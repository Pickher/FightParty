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


func _zergling(actor: Zergling, rig: Skeleton3D) -> void:
	actor.sample(1, 0, 0.23, 1)
	var wings := _pose(rig)
	actor.sample(1.08, 0, 0.23, 1)
	var flap := _pose(rig)
	for joint in ["LWing", "RWing"]:
		_check(not wings[joint].is_equal_approx(flap[joint]), "Running flaps " + joint)
	actor.sample(1, 0, 0, 0, -0.08)
	var wind := _pose(rig)
	actor.sample(1, 0, 0, 0, 0)
	var left := _pose(rig)
	actor.sample(1, 0, 0, 0, 0, INF, 0, 1)
	var right := _pose(rig)
	_check(not wind.LHook.is_equal_approx(left.LHook), "Leading claw snaps at contact")
	_check(not left.LScythe.is_equal_approx(right.LScythe) and not left.RScythe.is_equal_approx(right.RScythe),
			"Alternating attacks swap the leading scythe")
	var bites := []
	for variant in [2, 3]:
		actor.sample(1, 0, 0, 0, -0.08, INF, 0, variant)
		var open := _pose(rig)
		actor.sample(1, 0, 0, 0, 0, INF, 0, variant)
		var snap := _pose(rig)
		_check(open.Jaw.basis.get_euler().x > snap.Jaw.basis.get_euler().x + 0.15
				and not open.Gullet.is_equal_approx(snap.Gullet),
				"Bite %d closes the jaw on contact" % variant)
		actor.sample(1, 0, 0, 0, 0.09, INF, 0, variant)
		bites.append(_pose(rig))
	_check(not bites[0].Skull.is_equal_approx(bites[1].Skull)
			and not bites[0].Thorax.is_equal_approx(bites[1].Thorax), "Twisting bite wrenches after contact")
	var shell := rig.get_node("Carapace") as MeshInstance3D
	actor.sample(1, 0, 0, 0, INF, 0.3)
	var fracture := (shell.material_override as ShaderMaterial).shader
	actor.sample(1, 0, 0, 0, INF, 0.3, 0, 0, true)
	_check((shell.material_override as ShaderMaterial).shader != fracture
			and actor._remains._fire.visible_instance_count > 0, "Fire chars the shell instead of splitting it")
	actor.sample(1, 0, 0, 0, INF, Zergling.DEATH_TIME + 0.01, 0, 0, true)
	_check(shell.is_visible_in_tree(), "Charred remains outlast the ordinary death")
	actor.sample(1, 0, 0, 0, INF, Zergling.BURN_TIME + 0.01, 0, 0, true)
	_check(not shell.is_visible_in_tree(), "Burned remains disappear")
	actor.sample(1, 0, 0, 0)
	_check(shell.material_override == null and not actor._remains.visible, "Rewind restores unburnt carapace")


func _acid(actor: Baneling, rig: Skeleton3D) -> void:
	var coat := actor.shell.material_override as ShaderMaterial
	actor.sample(1, 0, 0, 0)
	var idle := _pose(rig)
	actor.sample(1, 0, 0, 1)
	var tucked := _pose(rig)
	actor.sample(1, 0, 0.23, 1)
	var rolled := _pose(rig)
	var roll: Basis = tucked.Thorax.basis.inverse() * rolled.Thorax.basis
	_check(absf(roll.get_euler().x - 0.23 / Baneling.ROLL_RADIUS) < 0.05,
			"Forward roll follows distance and shell radius")
	_check(tucked.Head.basis.get_euler().x > 1.0, "Tuck the head inside the rolling shell")
	for joint in ["LForeHip", "RForeHip", "LHindKnee", "RHindKnee"]:
		_check(not idle[joint].is_equal_approx(tucked[joint]), "Tuck " + joint)
	var arc := Baneling.advance(0.23, TAU * Baneling.ROLL_RADIUS, 1, 1)
	_check(is_equal_approx(arc, 0.23), "A full revolution restores the same roll angle")
	var braking := Baneling.advance(arc, 0, 1, 0.65)
	_check(braking > 0 and braking < arc and Baneling.advance(braking, 0, 0.65, 0) == 0,
			"Braking settles the shell upright")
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
	var shell := rig.get_node("Carapace") as MeshInstance3D
	var breakup := shell.material_override as ShaderMaterial
	_check(breakup != null and is_equal_approx(breakup.get_shader_parameter("age"), Mutalisk.FALL_TIME),
			"Fragments reach the ground on the landing clock")
	actor.sample(1, 0, 0, 0)
	_check(shell.material_override == null, "Seeking back restores the intact flyer")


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
		"zergling": _zergling(actor, rig)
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
	_exercise(Baneling.new(), "baneling", Baneling.DEATH_TIME, ["Thorax"])
	_exercise(Mutalisk.new(), "mutalisk", Mutalisk.DEATH_TIME, ["LArm", "RArm", "LWrist", "RWeb"])
	_effects()
	print("Swarm animation failures: ", failures)
	quit(1 if failures else 0)
