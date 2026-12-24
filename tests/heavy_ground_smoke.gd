extends SceneTree
## Hand-authored rendering records only. No combat controller or simulation.
const Layer = preload("res://scripts/visuals/heavy_ground_layer.gd")
const Salvo = preload("res://scripts/visuals/sentinel_effect.gd")

class Display:
	var sim := {
		"tick":0, "rules":{"tick_rate":20}, "finished":false, "by_id":{},
		"attack_sequences":[], "projectiles":[],
		"catalog":JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units
	}

	func _hidden_team(_team: int) -> bool:
		return false

	func _unit_visible(unit: Dictionary) -> bool:
		return not unit.get("hidden", false)

	func _camera_rect() -> Rect2:
		return Rect2(0, 0, 40, 24)

	func point(p: Vector2) -> Vector2:
		return p * 20.

	func pixels(distance: float) -> float:
		return distance * 20.


var layer := Layer.new()
var view := Display.new()
var units := []
var before := {}
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: ", label)
		failures += 1


func _unit(id: int, kind: String, pos: Vector2, team: int = 0) -> Dictionary:
	var unit := {"id":id, "kind":kind, "team":team, "pos":pos, "prev":pos,
			"hp":view.sim.catalog[kind].hp, "skill_states":{}, "attack_serial":0,
			"locked_target_id":0, "engage_id":0, "attack_rate":1., "attack_phase":"idle",
			"attack_emitted":false, "cooldown":0.}
	view.sim.by_id[id] = unit
	if team == 0:
		units.append(unit)
	return unit


func _frame(tick: int, events: Array = []) -> void:
	var dt := minf((tick - int(view.sim.tick)) / 20., .1)
	view.sim.tick = tick
	var inputs := [events, view.sim.by_id, view.sim.attack_sequences, view.sim.projectiles]
	var copy := inputs.duplicate(true)
	layer.observe(events, before, view)
	layer.sync(units, view, view, dt, 1.)
	_check(copy == inputs, "Rendering preserves native records")
	before = view.sim.by_id.duplicate(true)


# Sample the uploaded blade tips, not the trail particle or the cone graphic.
func _blade_contact(actor) -> void:
	var stats: Dictionary = view.sim.catalog.ultralisk
	var radius: float = stats.collision_radius
	var reach: float = stats.attack_modes[0].range
	var victim: float = view.sim.catalog.zergling.collision_radius
	var vertices: PackedVector3Array = actor.shell.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_check(Layer.Ultra.DISPLAY_LENGTH > radius * 2., "Blades overhang the collision ring")
	for side in [-1, 1]:
		var bone: int = actor.rig.find_bone("LBlade" if side < 0 else "RBlade")
		var tip := Vector3.ZERO
		for v in vertices:
			if v.x * side > 0. and v.z > tip.z:
				tip = v
		var local: Vector3 = actor.rig.get_bone_global_rest(bone).affine_inverse() * tip
		for variant in [0 if side < 0 else 1, 2]:
			for heading in [0., PI, 1.1]:
				for edge in [radius, radius + reach * .5, radius + reach]:
					actor.sample(.1, heading, .0, .0, .0, INF, .0, variant, edge)
					var point: Vector3 = actor.to_local(actor.rig.to_global(actor.rig.get_bone_global_pose(bone) * local))
					var centre := Vector2.from_angle(heading) * (float(edge) + victim)
					_check(Vector2(point.x, point.z).distance_to(centre) <= victim,
							"Blade intersects small target at impact: %s, %s, %s" % [variant, heading, edge])


func _slash(unit: Dictionary) -> void:
	_blade_contact(layer.entries[unit.id].actor)
	var start: Vector2 = unit.pos + Vector2.RIGHT * float(view.sim.catalog.ultralisk.collision_radius)
	var slash := {"type":"cone_attack", "kind":unit.kind, "source_id":unit.id, "team":0,
			"mode":"kaiser_blades", "from":start, "to":start + Vector2.RIGHT,
			"angle_degrees":90., "length":1., "target_edge":1.8, "strike":0, "time":.1}
	_frame(2, [slash])
	_check(layer.owns_effect(slash) and is_zero_approx(layer.entries[unit.id].attack_age),
			"One native cone triggers one slash")
	_check(layer.entries[unit.id].target_edge == slash.target_edge, "Use the actual distance to the target's near edge")
	units.erase(unit)
	view.sim.by_id.erase(unit.id)
	_frame(3, [{"type":"death", "id":unit.id, "team":0, "pos":unit.pos}])
	_check(not layer.has_model(unit.id) and layer.entries.has(unit.id), "Retain the falling pieces")


func _ambush(mine: Dictionary) -> void:
	var target := _unit(10, "rifle", mine.pos + Vector2.RIGHT * 3., 1)
	var weapon: Dictionary = view.sim.catalog.widow_mine.attack_modes[0]
	mine.siege_state = "deploying"
	mine.siege_until_tick = 17
	mine.cloak_when_ready = true
	_frame(4)
	var entry: Dictionary = layer.entries[mine.id]
	_check(entry.deployed > 0. and entry.deployed < 1., "Partial burrow")
	mine.siege_state = "deployed"
	mine.locked_target_id = target.id
	mine.attack_serial = 1
	view.sim.attack_sequences = [{"kind":mine.kind, "team":0, "source_id":mine.id,
			"target_id":target.id, "weapon":weapon, "elapsed":.1, "next_strike":0, "count":1,
			"goal":target.pos, "serial":1}]
	target.hidden = true
	_frame(5)
	_check(entry.laser == null, "No laser through fog")
	target.hidden = false
	_frame(6)
	_check(entry.deployed > .99 and entry.laser != null and entry.laser.visible and layer.shots.is_empty(),
			"Deployed mine tracks the target before release")
	mine.attack_cancelled_through = 1
	_frame(7)
	_check(not entry.laser.visible and layer.shots.is_empty(), "Cancelled lock goes dark without firing")
	view.sim.attack_sequences.clear()
	mine.attack_emitted = true
	mine.cooldown = weapon.interval
	var missile := {"id":41, "kind":mine.kind, "team":0, "source_id":mine.id, "target_id":10,
			"origin":mine.pos, "pos":mine.pos, "goal":target.pos, "weapon":weapon, "strike":0,
			"launch_time":.4, "impact_time":.55}
	view.sim.projectiles = [missile]
	_frame(8, [{"type":"attack", "kind":mine.kind, "mode":weapon.id, "team":0, "time":.4,
			"source_id":mine.id, "target_id":10, "from":mine.pos, "to":target.pos, "strike":0,
			"projectile":true, "projectile_id":41, "splash":weapon.splash}])
	_check(layer.owns_projectile(missile) and layer.shots.has(41)
			and (entry.laser == null or not entry.laser.visible), "Release ends the laser")
	target.pos.y += .32
	missile.goal = target.pos
	_frame(9)
	_check(layer.shots[41].node.visible, "Animated missile follows moving target")
	view.sim.projectiles.clear()
	_frame(11, [{"type":"area_impact", "kind":mine.kind, "from":target.pos, "to":target.pos,
			"source_id":mine.id, "team":0, "strike":0, "time":.55, "radius":weapon.splash}])
	_check(layer.shots[41].hit and layer.shots[41].goal == target.pos, "Use native splash position")


func _missile_flight() -> void:
	var missile := Salvo.new()
	layer.scene.add_child(missile)
	missile.setup(41)
	var origin := Vector3(10., .16, 11.)
	var duration := .15
	for offset: Vector3 in [Vector3(-2.4, .4, 1.8), Vector3(.00001, 3., 0.)]:
		var goal := origin + offset
		missile.sample(duration * .15, origin, goal, .15)
		var rise := missile._solid.transform
		missile.sample(duration * .29, origin, goal, .29)
		var exit_point := missile._solid.transform.origin
		_check(rise.origin.y > origin.y and exit_point.y > rise.origin.y
				and origin.direction_to(rise.origin).is_equal_approx(Vector3.UP)
				and origin.direction_to(exit_point).is_equal_approx(Vector3.UP)
				and rise.basis.y.normalized().is_equal_approx(Vector3.UP), "Eject straight out of the tube")
		missile.sample(duration * .8, origin, goal, .8)
		var start := missile._solid.transform.origin
		missile.sample(duration * .9, origin, goal, .9)
		var dash := missile._solid.transform
		_check(missile.visible and missile._solid.visible and dash.is_finite()
				and dash.basis.y.normalized().dot(dash.origin.direction_to(goal)) > .99
				and start.direction_to(dash.origin).dot(dash.origin.direction_to(goal)) > .99,
				"Missile turns and flies nose-first at the target")
		var horizontal := offset.slide(Vector3.UP).length()
		if horizontal > .001:
			# In one tenth of the flight, exceed the old uniform horizontal speed.
			_check((dash.origin - start).slide(Vector3.UP).length() > .14 * horizontal,
					"Terminal dash is faster than uniform flight")
		missile.sample(duration, origin, goal, 1.)
		_check(missile._solid.transform.origin.is_equal_approx(goal), "Reach target at impact time")
		missile.sample(duration, origin, goal, 1., 0.)
		_check(missile.visible and not missile._solid.visible, "Impact replaces missile with explosion")
	missile.free()


func _buried_visibility() -> void:
	var ally := _unit(13, "widow_mine", Vector2(6., 6.))
	var enemy := _unit(14, "widow_mine", Vector2(10., 6.), 1)
	units.append(enemy)
	for mine in [ally, enemy]:
		mine.siege_state = "deploying"
		mine.siege_until_tick = 540
		mine.cloak_when_ready = true
	_frame(539)
	var old: Node3D = layer.entries[enemy.id].actor
	ally.siege_state = "deployed"
	enemy.siege_state = "deployed"
	enemy.hidden = true
	_frame(540)
	_check(not layer.has_model(enemy.id) and not old.visible, "Hide undetected enemy immediately")
	var head: Node3D = layer.entries[ally.id].actor
	_check(head.visible and head.muzzle().y > 0. and head._rocks.visible_instance_count == 0,
			"Friendly launcher remains above the settled ground")
	enemy.hidden = false
	_frame(541)
	_check(layer.has_model(enemy.id) and layer.entries[enemy.id].deployed == 1.,
			"Detection reveals the deployed head without replaying the dig")


func _intercept(mine: Dictionary) -> void:
	var target := _unit(12, "mutalisk", mine.pos + Vector2.RIGHT * 3., 1)
	var missile := {"id":58, "kind":mine.kind, "team":0, "source_id":mine.id, "target_id":12,
			"origin":mine.pos, "pos":mine.pos, "goal":target.pos, "strike":0,
			"launch_time":26., "impact_time":26.15}
	view.sim.projectiles = [missile]
	_frame(520, [{"type":"attack", "kind":mine.kind, "mode":"sentinel_missile", "team":0,
			"time":26., "source_id":mine.id, "target_id":12, "from":mine.pos, "to":target.pos,
			"strike":0, "projectile":true, "projectile_id":58, "splash":1.75}])
	_check(layer.shots[58].to_air, "Air target uses elevated path")
	units.erase(mine)
	view.sim.by_id.erase(mine.id)
	_frame(521, [{"type":"death", "id":mine.id, "team":0, "pos":mine.pos}])
	_check(layer.owns_projectile(missile), "Missile survives launcher")
	view.sim.projectiles.clear()
	_frame(522, [{"type":"point_defense_intercept", "projectile_id":58}])
	_check(layer.shots.is_empty(), "Intercepted shot leaves no false explosion")


func _herc(unit: Dictionary) -> void:
	var target := _unit(11, "rifle", unit.pos + Vector2.RIGHT * 1.5, 1)
	var entry: Dictionary = layer.entries[unit.id]
	for i in 3:
		var tick := 15 + 23*i
		unit.attack_serial = i+1
		_frame(tick, [{"type":"attack", "kind":unit.kind, "mode":"herc_weapon", "team":0,
				"from":unit.pos, "to":target.pos, "source_id":unit.id, "target_id":target.id,
				"projectile":false, "projectile_id":42+i, "time":tick/20., "strike":0, "splash":0.}])
		_check(entry.variant == i%2 and is_zero_approx(entry.attack_age), "Alternate HERC strikes")
	# A cancelled windup and an exit/re-entry into view must not change the turn.
	var weapon: Dictionary = view.sim.catalog.herc.attack_modes[0]
	view.sim.attack_sequences = [{"kind":unit.kind, "source_id":unit.id, "target_id":target.id,
			"weapon":weapon, "elapsed":.05, "next_strike":0, "goal":target.pos, "serial":4}]
	_frame(62)
	_check(entry.attack_age < 0. and entry.variant == 1, "Prepare shotgun")
	unit.attack_cancelled_through = 4
	_frame(63)
	view.sim.attack_sequences.clear()
	unit.hp = 4.
	_frame(64)
	unit.skill_states.fatal_guard = {"spent":true, "protected_until":83}
	unit.hp = 25.
	_frame(65)
	_frame(66)
	_check(entry.recovery != null and entry.recovery.visible, "Fatal guard shatters the shield")
	unit.hp = view.sim.catalog.herc.hp
	_frame(90)
	_check(entry.recovery == null or not entry.recovery.visible, "Full health does not retrigger recovery")
	unit.hidden = true
	_frame(91)
	_check(not layer.has_model(unit.id), "Hidden unit retired")
	unit.hidden = false
	_frame(92)
	var origin: Vector2 = unit.pos
	unit.pos += Vector2(3., 0.)
	unit.prev = unit.pos
	var grapple := {"type":"mobility", "kind":"herc", "from":origin, "to":unit.pos, "team":0}
	_frame(93, [grapple])
	entry = layer.entries[unit.id]
	_check(layer.owns_effect(grapple) and entry.cable.visible and entry.pos.x < unit.pos.x
			and entry.pos.x > origin.x, "Grapple cable connects during travel")
	_check(layer.display_position(unit, 1.) == entry.pos, "HUD follows grapple")
	_frame(96)
	_check(entry.pos == unit.pos and not entry.cable.visible, "Release on landing")
	_frame(97, [{"type":"attack", "kind":"herc", "mode":"herc_weapon", "team":0,
			"source_id":unit.id, "target_id":target.id, "time":4.85, "from":unit.pos,
			"to":target.pos, "strike":0, "projectile_id":50, "projectile":false, "splash":0.}])
	_check(entry.variant == 1, "Keep pending shotgun after cancellation, culling and grapple")


func _run() -> void:
	layer.scene = Node3D.new()
	root.add_child(layer.scene)
	var beast := _unit(1, "ultralisk", Vector2(10, 6))
	var mine := _unit(2, "widow_mine", Vector2(10, 11))
	var herc := _unit(3, "herc", Vector2(10, 16))
	_frame(1)
	for unit in units:
		_check(layer.has_model(unit.id), "Create " + unit.kind)
	if layer.entries.size() == 3:
		_slash(beast)
		_ambush(mine)
		_missile_flight()
		_herc(herc)
		_intercept(mine)
		_buried_visibility()
		_check(not layer.entries.has(beast.id) and layer.shots.is_empty(), "Clear debris and missile")
	layer.reset()
	layer.scene.free()
	print("Heavy ground animation failures: ", failures)
	quit(1 if failures else 0)
