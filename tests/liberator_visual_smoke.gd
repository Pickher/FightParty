extends SceneTree
## Static presentation checks. Run with godot --headless -s tests/liberator_visual_smoke.gd
const Actor = preload("res://scripts/visuals/liberator_actor.gd")
const Bounds = preload("res://scripts/visuals/rig_bounds.gd")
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
	ship.set_deployment_progress(0.5)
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
	ship.set_deployment_progress(0.5)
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
