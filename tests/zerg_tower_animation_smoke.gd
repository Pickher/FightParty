## Art-only fixture. Drive the model clock directly, without loading a battle.
extends SceneTree

const Actor = preload("res://scripts/visuals/zerg_tower_actor.gd")
const SLOTS := ["SpineC", "SporeL", "SpineL", "SpineR", "SporeR"]
const GROUND := Vector3(5.8, 0.28, -2.0)
const AIR := Vector3(-4.4, 3.0, -3.8)

var tower := Actor.new()
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> bool:
	if not ok:
		printerr("FAIL: ", label)
		failures += 1
	return ok


func _part(part: String) -> Node3D:
	return tower.find_child(part, true, false) as Node3D


func _frames(count: int) -> void:
	for _i in count:
		tower.advance(1.0 / 60.0)


func _levels() -> void:
	_check(tower.fire(1, AIR) == null, "A locked sac cannot fire")
	for level in range(1, 5):
		if level > 1:
			tower.set_level(level)
			var growing := _part(SLOTS[[0, 0, 1, 2, 4][level]])
			_frames(16)
			var short_stalk := growing.basis.y.length()
			_frames(60)
			_check(short_stalk > 0.03 and short_stalk < growing.basis.y.length() * 0.6,
					"A new stalk emerges gradually at level %d" % level)
		_frames(90)
		for index in SLOTS.size():
			var node := _part(SLOTS[index])
			var unlocked: bool = index < [1, 2, 4, 5][level - 1]
			_check(node != null and node.is_visible_in_tree() == unlocked,
					"Level %d visibility for %s" % [level, SLOTS[index]])
	var head := _part("SpineCHead")
	var pose := head.global_transform
	tower.advance(0.0)
	_check(head.global_transform.is_equal_approx(pose), "Pausing holds the idle pose")


func _pointing() -> void:
	# Sweep opposite bearings, including across the yaw wrap. Verify that
	# the ivory tip (not the local X axis of the arched shell) points at it.
	var head := _part("SpineCHead")
	var rest_height := tower.to_local(head.global_position).y
	var pivot := _part("SpineC").position
	for i in 8:
		var ground := GROUND.rotated(Vector3.UP, TAU*i/8)
		var air := AIR.rotated(Vector3.UP, TAU*i/8)
		for slot in [0, 2, 3]:
			tower.aim(slot, ground)
		for slot in [1, 4]:
			tower.aim(slot, air)
		_frames(36)
		for key in ["SpineC", "SpineL", "SpineR"]:
			var origin := _part(key+"Needle").global_position
			var axis := origin.direction_to(_part(key+"Tip").global_position)
			_check(axis.dot(origin.direction_to(tower.to_global(ground))) > 0.999, key+" aim")
		for key in ["SporeL", "SporeR"]:
			var origin := _part(key+"Bulb").global_position
			var axis := origin.direction_to(_part(key+"Vent").global_position)
			_check(axis.dot(origin.direction_to(tower.to_global(air))) > 0.7, key+" aim")
		_check(_part("SpineC").position.is_equal_approx(pivot), "Stem does not leave its socket")
	_check(tower.to_local(head.global_position).y > rest_height+0.08, "Stalk rises while tracking")
	for slot in SLOTS.size():
		tower.aim(slot, Vector3.INF)
	_frames(48)
	_check(absf(tower.to_local(head.global_position).y-rest_height) < 0.06, "Stalk retracts")
	var front := head.global_basis.x
	var sweep := 0.0
	for i in 55:
		_frames(10)
		sweep = maxf(sweep, head.global_basis.x.angle_to(front))
	_check(sweep > 0.28, "Idle surveillance includes a turn")


func _volley() -> void:
	tower.aim(0, GROUND)
	tower.aim(1, AIR)
	_frames(60)
	var needle := _part("SpineCNeedle") as MeshInstance3D
	var head := _part("SpineCHead")
	var release := needle.global_transform
	var neck := head.global_position
	var bolt := tower.fire(0, GROUND, 0.32)
	var spore := tower.fire(1, AIR, 0.35)
	if not _check(bolt != null and spore != null, "Air and ground can fire together"):
		return
	var payload := bolt.get_node_or_null("Payload") as MeshInstance3D
	if not _check(payload != null and payload.mesh == needle.mesh, "The white needle becomes the projectile"):
		return
	_check(payload.global_transform.is_equal_approx(release), "No jump between attached and flying needle")
	_check(not needle.is_visible_in_tree() and head.is_visible_in_tree(), "The head stays while its needle leaves")
	tower.aim(0, Vector3.INF)
	_frames(6)
	var travel := payload.global_position - release.origin
	_check(travel.dot(release.origin.direction_to(tower.to_global(GROUND))) > 0.6,
			"Detached needle flies toward the ground target")
	_check(head.global_position.distance_to(neck) < 0.6, "The head does not travel with the needle")
	_frames(9)
	var next_spore := tower.fire(1, AIR, 0.35)
	_check(is_instance_valid(spore) and spore.is_visible_in_tree() and next_spore != null and next_spore != spore,
			"Two independent spores can overlap in flight at the 0.25 second cadence")
	_frames(9)
	_check(needle.is_visible_in_tree() and needle.scale.length() > 1.5, "Needle regrows by the next ground shot")
	tower.aim(1, Vector3.INF)


func _reload(slot: int) -> void:
	var key: String = SLOTS[slot]
	var head := _part(key+"Head")
	var needle := _part(key+"Needle")
	var tip := _part(key+"Tip")
	var lip := _part(key+"Lip")
	if not _check(lip != null and lip.get_parent() == head, key+" lip stays on the head"):
		return
	tower.aim(slot, GROUND)
	_frames(36)
	# Measure the arc relative to the skull, independent of recoil and breathing.
	var rest := needle.transform
	var end := head.to_local(tip.global_position)
	var axis := lip.position.direction_to(end)
	if not _check(tower.fire(slot, GROUND) != null, key+" launches"):
		return
	var path: Array[Vector3] = []
	var elapsed := 0.0
	for age: float in [0.105, 0.155, 0.205, 0.255, 0.30, 0.35]:
		tower.advance(age-elapsed)
		elapsed = age
		_check(needle.scale.is_equal_approx(rest.basis.get_scale()), key+" reloads at full size")
		var point := head.to_local(tip.global_position)
		if age >= 0.155:
			_check(needle.is_visible_in_tree() and (point-lip.position).dot(axis) > 0.0,
					key+" emerges through the lip")
		if not path.is_empty() and age < 0.35:
			_check((point-path[-1]).dot(axis) >= -0.002, key+" advances until seating")
		if age == 0.35:
			var seat := (path[-1]-point).dot(axis) / lip.position.distance_to(end)
			_check(seat > 0.0 and seat < 0.04, key+" seats with a small recoil")
		path.append(point)
	var chord := path[0].direction_to(end)
	_check(path[0].distance_to(end) > 0.35*lip.position.distance_to(end), key+" starts inside the mouth")
	var halfway := (path[2]-lip.position).dot(axis) / lip.position.distance_to(end)
	_check(halfway > 0.08 and halfway < 0.9, key+" is partway out at 0.205 s")
	_check(chord.cross(path[2]-path[0]).length() > 0.005, key+" follows a curved path")
	_check(needle.transform.is_equal_approx(rest), key+" returns to the socket by 0.35 s")
	tower.aim(slot, Vector3.INF)


func _death_at(age: float) -> void:
	var dt := age-tower.wreck_age
	# Integrate the fall at frame cadence, then sample the precise boundary.
	_frames(floori(dt*60.0))
	tower.advance(maxf(0.0, age-tower.wreck_age))


func _collapse() -> void:
	tower.start_death()
	_check(tower.fire(0, GROUND) == null, "A collapsing tower cannot launch new shots")
	var origins := {}
	for key: String in ["SpineL", "SpineR", "SpineC"]:
		if tower.level == 1 and key != "SpineC":
			continue
		var at: float = {"SpineL":0.34, "SpineR":0.50, "SpineC":0.69}[key]
		var neck := _part(key+"Neck")
		var cyst := _part(key+"Cyst")
		if not _check(neck != null and cyst != null, key+" neck and cyst exist"):
			return
		var size := cyst.scale.length() if cyst.is_visible_in_tree() else 0.0
		_death_at(at-0.04)
		_check(cyst.is_visible_in_tree() and cyst.scale.length() > size+0.02, key+" cyst swells before rupture")
		_check(neck.get_parent() == _part(key), key+" stays attached until rupture")
		_death_at(at+0.01)
		_check(neck.get_parent() == tower and neck.is_ancestor_of(_part(key+"Head")), key+" detaches at the neck")
		_check(not cyst.is_visible_in_tree(), key+" internal spore ruptures on detachment")
		origins[key] = neck.global_transform
	_check(origins.size() == (1 if tower.level == 1 else 3), "Only the unlocked arms break away")
	_death_at(0.95)
	for key: String in origins:
		var neck := _part(key+"Neck")
		var release: Transform3D = origins[key]
		_check(neck.is_visible_in_tree() and neck.global_position.distance_to(release.origin) > 0.15,
				key+" falls independently of the base")
		_check(neck.global_basis.get_rotation_quaternion().angle_to(release.basis.get_rotation_quaternion()) > 0.1,
				key+" tumbles after breaking away")
	_death_at(2.51)
	_check(not tower.is_visible_in_tree(), "The collapsed tower disappears")


func _run() -> void:
	root.add_child(tower)
	tower.position = Vector3(4, 0, -3)
	tower.rotation.y = 0.41
	if _check(tower.setup(load(Actor.RIG_PATH), 1, 17), "Articulated tower imports"):
		_levels()
		if failures == 0:
			_pointing()
			_volley()
			for slot in [0, 2, 3]:
				_reload(slot)
			_collapse()
	tower.free()
	tower = Actor.new()
	root.add_child(tower)
	if _check(tower.setup(load(Actor.RIG_PATH), 1, 24), "Level one tower imports"):
		tower.fire(0, GROUND)
		tower.advance(0.19)
		var partial := _part("SpineCNeedle")
		var interrupted := partial.transform
		_collapse()
		_check(partial.transform.is_equal_approx(interrupted), "Death interrupts extrusion")
	tower.free()
	print("Zerg tower animation failures: ", failures)
	quit(1 if failures else 0)
