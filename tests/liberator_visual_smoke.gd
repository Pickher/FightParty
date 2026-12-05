extends SceneTree
## Static presentation checks. Run with godot --headless -s tests/liberator_visual_smoke.gd
const Actor = preload("res://scripts/visuals/liberator_actor.gd")
const Layer = preload("res://scripts/visuals/liberator_layer.gd")
const Bounds = preload("res://scripts/visuals/rig_bounds.gd")
const STEPS := 24
var failures: Array[String] = []

func _initialize() -> void:
	_check_poses.call_deferred()

func _check_poses() -> void:
	var packed := load(Actor.RIG_PATH) as PackedScene
	var ship := Actor.new()
	root.add_child(ship)
	if not ship.setup(packed, Bounds.from_scene(packed), 0.0):
		push_error("Could not bind the Liberator display rig.")
		quit(1)
		return
	_check_mechanism(ship)
	_check_packing()
	var target := Vector2(8, 0)
	ship.fire_at(Actor.CANNON, target)
	_expect(ship.find_child("CannonDischarge", true, false) == null, "Flight must not fire the defender weapon.")
	ship.fire_at(Actor.AIR, target)
	var left := ship.find_child("PortFlare0", true, false) as Node3D
	var right := ship.find_child("PortFlare1", true, false) as Node3D
	_expect(left != null and right != null and left.visible and right.visible, "Both missile racks must ignite in the same frame.")
	if left != null and right != null:
		_expect(left.global_position.distance_to(right.global_position) > 0.1, "Missiles must start on opposite sides of the ship.")
	ship.advance(0.4, 0.0, 0.0)
	var wing := ship.model_root.find_child("WingP", true, false) as Node3D
	var folded := wing.transform
	ship.set_deployment_progress(0.16)
	var midpoint := wing.transform
	_expect(not midpoint.is_equal_approx(folded), "The wing must swing out from cruise.")
	ship.fire_at(Actor.CANNON, target)
	_expect(ship.find_child("CannonDischarge", true, false) == null, "A partially unfolded gun must remain silent.")
	ship.set_deployment_progress(1.0)
	_expect(not midpoint.is_equal_approx(wing.transform), "The half-open wing must continue to its deployed pose.")
	var hull := ship.model_root.find_child("Hull", true, false) as Node3D
	var gun := ship.model_root.find_child("CannonMuzzle", true, false) as Node3D
	var fixed_hull := hull.global_transform
	ship.fire_at(Actor.AIR, target)
	_expect(left != null and right != null and not left.visible and not right.visible, "A deployed ship must not launch missiles from the air racks.")
	ship.fire_at(Actor.CANNON, target)
	var flash := ship.find_child("CannonDischarge", true, false) as Node3D
	_expect(flash != null and flash.visible, "A fully deployed gun must fire.")
	var fixed_muzzle := gun.global_transform
	for i in 8:
		ship.advance(0.015, 0.0, 0.0)
		_expect(hull.global_transform.is_equal_approx(fixed_hull), "The stabilized hull must hold its pose throughout discharge.")
		_expect(gun.global_transform.is_equal_approx(fixed_muzzle), "The deployed cannon must keep its aim throughout discharge.")
	ship.set_deployment_progress(0.16)
	_expect(wing.transform.is_equal_approx(midpoint), "Packing must return through the same wing pose.")
	ship.set_deployment_progress(0.0)
	_expect(wing.transform.is_equal_approx(folded), "The wing must return to its original flight pose.")
	ship.free()
	for problem in failures:
		push_error(problem)
	if failures.is_empty():
		print("Liberator flight, reversible fold, dual launch and stabilized gun verified.")
	quit(0 if failures.is_empty() else 1)

func _expect(condition: bool, problem: String) -> void:
	if not condition and not failures.has(problem):
		failures.append(problem)

func _check_mechanism(ship: Actor) -> void:
	# Owned nodes are the imported hardware. The actor creates its jet flames separately.
	var parts: Array[Node] = ship.model_root.find_children("*", "Node3D", true, true)
	var solids := {}
	for part: Node3D in parts:
		if part is MeshInstance3D:
			solids[part] = part.mesh
			_expect(part.get_blend_shape_count() == 0, "%s must keep its cast shape." % part.name)
	_expect(not solids.is_empty(), "Expected imported armour and weapon meshes.")
	var poses: Array[Dictionary] = []
	for step in range(STEPS + 1):
		ship.set_deployment_progress(float(step) / STEPS)
		var pose := {}
		for part: Node3D in parts:
			pose[part] = part.transform
			if step > 0:
				var rest: Basis = poses[0][part].basis
				var now := part.basis
				_expect((rest.transposed() * rest).is_equal_approx(now.transposed() * now),
						"%s changed scale or sheared while folding." % part.name)
		for part: MeshInstance3D in solids:
			_expect(part.is_visible_in_tree() and part.mesh == solids[part], "%s must stay on the same visible casting." % part.name)
		poses.append(pose)
	for stop: Node3D in ship.model_root.find_children("Defender*", "Node3D", true, true):
		var joint := ship.model_root.find_child(String(stop.name).trim_prefix("Defender"), true, true) as Node3D
		_expect(joint != null and joint.global_transform.is_equal_approx(stop.global_transform),
				"%s must reach its authored defender stop." % stop.name)
	var link := ship.model_root.find_child("GunLink", true, false) as Node3D
	var slide := ship.model_root.find_child("CannonSlide", true, false) as Node3D
	var muzzle := ship.model_root.find_child("CannonMuzzle", true, false) as Node3D
	if link != null and slide != null and muzzle != null:
		var lower := _halfway(poses, link, false)
		var extend := _halfway(poses, slide, true)
		_expect(lower > 0 and extend > lower, "The gun link must lower the carriage before the barrel runs out.")
		_check_pin(poses, link)
		var slide_start: Transform3D = poses.front()[slide]
		var track := slide_start.origin.direction_to(slide.position)
		for pose in poses:
			var barrel: Transform3D = pose[slide]
			_expect(barrel.basis.is_equal_approx(slide_start.basis) and track.cross(barrel.origin - slide_start.origin).length() < 0.0001,
					"The barrel must slide straight along its carriage.")
		_expect(slide.is_ancestor_of(muzzle) and muzzle.transform.is_equal_approx(poses[0][muzzle]),
				"The defender muzzle must travel with its slide.")
		for suffix in ["P", "N"]:
			var wing := ship.model_root.find_child("Wing" + suffix, true, false) as Node3D
			var nozzle := ship.model_root.find_child("Nozzle" + suffix, true, false) as Node3D
			var exhaust := ship.model_root.find_child("Exhaust" + suffix, true, false) as Node3D
			var hover := ship.model_root.find_child("HoverJet" + suffix, true, false) as Node3D
			if wing == null or nozzle == null or exhaust == null or hover == null:
				_expect(false, "Each wing needs its own articulated nozzle and exhaust socket.")
				continue
			var swing := _halfway(poses, wing, false)
			_expect(swing > 0 and swing < lower, "The wing on side %s must swing clear ahead of the gun link." % suffix)
			_check_pin(poses, wing)
			_check_pin(poses, nozzle)
			_expect(wing.is_ancestor_of(nozzle) and nozzle.is_ancestor_of(exhaust) and nozzle.is_ancestor_of(hover),
					"The exhaust must follow the nozzle and wing.")
			var down := (ship.model_root.global_basis.inverse() * hover.global_basis.x).normalized()
			ship.set_deployment_progress(0.25)
			var sideways := (ship.model_root.global_basis.inverse() * exhaust.global_basis.x).normalized()
			_expect(sideways.dot(Vector3.BACK if suffix == "P" else Vector3.FORWARD) > 0.75,
					"The nozzle must first swing out horizontally past the wing root.")
			ship.set_deployment_progress(0.0)
			var aft := (ship.model_root.global_basis.inverse() * exhaust.global_basis.x).normalized()
			_expect(aft.dot(Vector3.LEFT) > 0.70 and down.dot(Vector3.DOWN) > 0.70,
					"The same nozzle must vector thrust from aft in cruise to down in hover.")
			_expect(hover.global_transform.is_equal_approx(exhaust.global_transform),
					"The cruise and hover flames must originate at the same vent.")
			ship.set_deployment_progress(1.0)
	else:
		_expect(false, "Expected a hinged belly mount, cannon slide and physical muzzle.")
	# Disconnect the action from the sample order: pack, interrupt to deploy again,
	# then complete the return to cruise, always through the recorded joint poses.
	for step in [18, 9, 13, 20, 24, 12, 6, 0]:
		ship.set_deployment_progress(float(step) / STEPS)
		for part: Node3D in parts:
			_expect(part.transform.is_equal_approx(poses[step][part]),
					"%s did not retrace its original pose on reversal." % part.name)

func _check_pin(poses: Array[Dictionary], joint: Node3D) -> void:
	var rest: Vector3 = poses.front()[joint].origin
	for pose in poses:
		var bearing: Transform3D = pose[joint]
		_expect(rest.distance_to(bearing.origin) < 0.0001, "%s must stay on its parent pin." % joint.name)

func _halfway(poses: Array[Dictionary], joint: Node3D, sliding: bool) -> int:
	var rest: Transform3D = poses.front()[joint]
	var start_rotation := rest.basis.orthonormalized().get_rotation_quaternion()
	var distances := PackedFloat32Array()
	for pose in poses:
		var frame: Transform3D = pose[joint]
		distances.append(rest.origin.distance_to(frame.origin) if sliding else
				start_rotation.angle_to(frame.basis.orthonormalized().get_rotation_quaternion()))
	var travel := distances[-1]
	if travel < (0.02 if sliding else deg_to_rad(10.0)):
		return -1
	for i in distances.size():
		if distances[i] >= travel * 0.5:
			return i
	return -1

func _check_packing() -> void:
	for start in [0.25, 0.63, 1.0]:
		var last: float = Layer.packing_progress(1.0, start)
		_expect(is_equal_approx(last, start), "An interrupted deploy must start packing at the same pose.")
		for step in range(1, STEPS + 1):
			var phase := Layer.packing_progress(1.0 - float(step) / STEPS, start)
			_expect(phase <= last and phase >= 0.0, "Packing must move monotonically back towards cruise.")
			last = phase
		_expect(is_zero_approx(last), "Packing must end at cruise for every starting pose.")
	_expect(Layer.packing_progress(0.5) < 0.5, "The first half of packing must clear the barrel early.")
