extends "res://tests/cyclone_banshee_visual_smoke.gd"
## Godot presentation fixtures only. No match or simulation is constructed.

class TransferSnapshot extends Snapshot:
	var teleports: Dictionary = {}


func _projectile(kind: String, mode: int, target_kind: String) -> void:
	_clear()
	var source := _unit(11, kind, 0, Vector2(8, 9))
	var target := _unit(12, target_kind, 1, Vector2(12, 9))
	source.attack_phase = "firing"
	source.attack_target_id = target.id
	source.weapon_index = mode
	_roster([source, target])
	_sample(2.0)
	var layer = host.adepts if kind == "adept" else host.tempests
	if not host.has_model(source.id):
		_expect(false, kind + " should be visible in the shared battlefield viewport")
		return
	var actor = layer.entries[source.id].actor
	var shot := _shot(source, target, mode, 0, _time())
	var native: Dictionary = shot.native.duplicate(true)
	game.sim.projectiles.append(shot.native)
	var before: Dictionary = host.before_tick()
	_expect(_send(layer, shot, before), kind + " should claim the native launch")
	_send(layer, shot, before)
	if not layer.shots.has(shot.key):
		_expect(false, kind + " missing shot")
		return
	var flight: Dictionary = layer.shots[shot.key]
	_expect(layer.shots.size() == 1 and layer.owns_projectile(shot.native), kind + " must render a repeated event once")
	_expect(is_equal_approx(flight.impact_time, native.impact_time), kind + " should preserve native arrival time")
	_sample(flight.release_time + .001)
	var muzzle: Vector2 = actor.muzzle_screen_offset(shot.event.mode, 0)
	var diameter: float = game.sim.catalog[kind].size[0]
	_expect(flight.released and Vector2(flight.origin).distance_to(source.pos + muzzle * diameter) < .035,
		kind + " should release from the active weapon socket")
	_expect(shot.native == native, kind + " must only read the native projectile")
	var hit := {"type":"attack_hit","kind":kind,"id":target.id,"source_id":source.id,"team":source.team,
		"mode":shot.event.mode,"strike":0,"time":native.impact_time}
	layer.event(hit, before, game, host.clock)
	_expect(flight.hit, kind + " should react to the native impact once")
	_sample(float(native.impact_time) + .5)
	_expect(layer.shots.is_empty(), kind + " projectile should retire after impact")


func _adept_motion() -> void:
	_clear()
	var source := _unit(20, "adept", 0, Vector2(8, 8))
	_roster([source])
	_sample(2.9)
	if not host.has_model(source.id):
		_expect(false, "The Adept should acquire her articulated rig")
		return
	var actor = host.adepts.entries[source.id].actor
	_adept_gaze(actor)
	var left := actor.find_child("SoleL", true, false) as Node3D
	var right := actor.find_child("SoleR", true, false) as Node3D
	var wrist := actor.find_child("WristL", true, false) as Node3D
	var muzzle := actor.find_child("Muzzle", true, false) as Node3D
	if not (left and right and wrist and muzzle):
		_expect(false, "The Adept must have two feet and a physical left-hand glaive launcher")
		return
	_expect(wrist.is_ancestor_of(muzzle), "The original left gauntlet must carry the muzzle")
	var reach := [INF, -INF]
	for i in 16:
		actor.set_sprite_pose(0.0, &"move", float(i)/16.0)
		var separation: float = actor.to_local(left.global_position).x - actor.to_local(right.global_position).x
		reach[0] = minf(separation, reach[0])
		reach[1] = maxf(separation, reach[1])
	_expect(reach[0] < -.03 and reach[1] > .03, "The two feet must pass each other on a walking cycle")
	actor.set_sprite_pose(0.0, &"idle", 0.0)
	var low: float = actor.to_local(muzzle.global_position).y
	actor.set_sprite_pose(0.0, &"attack", actor.RELEASE_TIME/actor.ATTACK_DURATION)
	var high: float = actor.to_local(muzzle.global_position).y
	_expect(high > low + .07, "The weapon must rise before the shot departs")
	var release_direction: Vector3 = actor.muzzle_direction_world()
	_expect(release_direction.x > .68, "The wrist launcher should point toward its target on release")
	actor.destroy()
	for i in 30: actor.advance(.04,0.0,0.0)
	_expect(actor.is_finished(), "The Adept's blue dissolve should finish after the last ashes")


# The helmet itself is sculpted diagonally around its pivot. Measure its gold ridge
# from the rear notch to the brow tip in HeadShell mesh coordinates (both at brow height).
func _face_bearing(actor: Node3D, helmet: MeshInstance3D) -> float:
	var ridge := Vector3(0.1286, 0.0014, 0.0981)
	var ray := actor.global_basis.inverse() * helmet.global_basis * ridge
	return Vector2(ray.x, ray.z).angle()


func _adept_gaze(actor) -> void:
	var helmet := actor.find_child("HeadShell", true, false) as MeshInstance3D
	if helmet == null:
		_expect(false, "The Adept needs the visible helmet on her neck rig")
		return
	for heading: float in [0.0, PI * 0.5, PI, -PI * 0.5]:
		actor.set_sprite_pose(heading, &"idle", 0.0)
		var resting := _face_bearing(actor, helmet)
		_expect(angle_difference(heading, resting) > deg_to_rad(25.0), "The idle pose should retain the sculpted sidelong gaze")
		actor.advance(1.0 / 60.0, heading, 0.02)
		_expect(absf(angle_difference(resting, _face_bearing(actor, helmet))) < deg_to_rad(17.0), "The neck should ease out of its idle pose")
		for i in 40:
			actor.advance(1.0 / 60.0, heading, 0.02)
		_expect(absf(angle_difference(heading, _face_bearing(actor, helmet))) < deg_to_rad(12.0), "The moving Adept should face her travel direction")
		for i in 60:
			actor.advance(1.0 / 60.0, heading, 0.0)
		_expect(absf(angle_difference(resting, _face_bearing(actor, helmet))) < deg_to_rad(4.0), "Stopping should return the Adept to her original gaze")
		for clip: StringName in [&"move", &"shade"]:
			var largest_error := 0.0
			for frame in 8:
				actor.set_sprite_pose(heading, clip, float(frame) / 8.0)
				largest_error = maxf(largest_error, absf(angle_difference(heading, _face_bearing(actor, helmet))))
			_expect(largest_error < deg_to_rad(12.0), "Both the walking and shade atlas should face their actual heading")
	for side: float in [-1.0, 1.0]:
		actor.set_sprite_pose(0.0, &"move", 0.0)
		var initial := _face_bearing(actor, helmet)
		for i in 3:
			actor.advance(1.0 / 60.0, side * PI * 0.5, 0.02)
		var lead := angle_difference(actor.heading, _face_bearing(actor, helmet)) - initial
		_expect(lead * side > deg_to_rad(5.0), "The moving Adept should look into turns on either side")
	actor.set_sprite_pose(0.0, &"idle", 0.0)


func _transfer() -> void:
	_clear()
	var adept := _unit(21, "adept", 0, Vector2(8, 8))
	_roster([adept])
	_sample(3.0)
	var before: Dictionary = host.before_tick()
	adept.shade_previous = adept.pos
	adept.shade_position = adept.pos + Vector2(.6, .2)
	host.events([], before)
	_sample(3.075)
	var projection = host.adepts.projection
	if not projection.entries.has(adept.id):
		_expect(false, "A visible psionic transfer should acquire a separate shade actor")
		return
	var shade = projection.entries[adept.id].actor
	var body = host.adepts.entries[adept.id].actor
	_expect(shade != body and shade.get_viewport() == host.viewport, "Caster and shade must be two independent actors")
	var held: Vector3 = shade.global_position
	adept.shade_previous = adept.shade_position
	adept.shade_position += Vector2(1.2, .4)
	_sample(3.125)
	_expect(shade.global_position.distance_to(held) > 1.0, "The shade must follow its interpolated simulation path")
	var frozen := shade.global_transform as Transform3D
	var time: float = host.clock
	game.paused = true
	host.sync(view, .08)
	game.paused = false
	_expect(shade.global_transform.is_equal_approx(frozen) and is_equal_approx(host.clock, time), "Pause should freeze the transfer")
	before = host.before_tick()
	adept.pos = adept.shade_position
	adept.prev = adept.pos
	adept.erase("shade_position")
	adept.erase("shade_previous")
	game.sim.teleports[adept.id] = true
	host.events([], before)
	_sample(3.175)
	_expect(projection.entries.is_empty() and host.has_model(adept.id), "Transfer arrival should leave exactly one caster")
	game.sim.teleports.clear()


func _concealed_projection() -> void:
	_clear()
	var unit := _unit(24, "adept", 1, Vector2(8, 8))
	_roster([unit])
	_sample(3.0)
	var before: Dictionary = host.before_tick()
	unit.shade_previous = unit.pos
	unit.shade_position = unit.pos + Vector2.LEFT
	host.events([], before)
	_sample(3.075)
	var projection = host.adepts.projection
	_expect(projection.entries.has(unit.id), "A revealed opposing caster can display its shade")
	game.fog = true
	_sample(3.125)
	_expect(not projection.entries.has(unit.id) and not host.has_model(unit.id), "Concealment should hide both shade and caster")


func _model_budget(kind: String) -> void:
	_clear()
	var layer = host.adepts if kind == "adept" else host.tempests
	var units := []
	for i in range(layer.MAX_LIVE + 1):
		units.append(_unit(50+i,kind,0,Vector2(6+i%5,8+floori(i/5.0))))
	var source: Dictionary = units.back()
	var target := _unit(200,"roach",1,source.pos+Vector2.RIGHT*4.0)
	source.attack_target_id = target.id
	units.append(target)
	_roster(units)
	_sample(5.0)
	_expect(not host.has_model(source.id) and layer.entries.size() == layer.MAX_LIVE,kind + " should have a 2D overflow actor")
	var shot := _shot(source,target,0,0,_time())
	game.sim.projectiles.append(shot.native)
	_send(layer,shot,host.before_tick())
	if not layer.shots.has(shot.key):
		_expect(false, kind + " fallback must render launches")
		return
	var flight: Dictionary = layer.shots[shot.key]
	_sample(flight.release_time+.001)
	_expect(flight.released and layer.owns_projectile(shot.native), kind + " overflow should own exactly its original projectile")
	var port: Vector2 = flight.origin
	units.erase(source)
	units.push_front(source)
	_roster(units)
	_sample(flight.release_time+.02)
	_expect(host.has_model(source.id) and flight.origin.is_equal_approx(port),kind + " restoring the live actor should preserve the launched round")


func _tempest_changes_target() -> void:
	_clear()
	var source := _unit(28,"tempest",0,Vector2(8,9))
	var floor_target := _unit(29,"roach",1,Vector2(13,9))
	var air_target := _unit(30,"banshee",1,Vector2(11,11))
	_roster([source,floor_target,air_target])
	_sample(5.0)
	var layer = host.tempests
	var loaded_actor = layer.entries[source.id].actor
	for index in 2:
		var target := floor_target if index == 0 else air_target
		source.attack_target_id = target.id
		source.weapon_index = index
		source.attack_phase = "firing"
		var when := 5.0 + index * .10
		_sample(5.05 if index == 1 else when)
		var shot := _shot(source,target,index,0,when)
		game.sim.projectiles.append(shot.native)
		_send(layer,shot,host.before_tick())
		if index == 1:
			game.accumulator = .025
			host.sync(view,.025)
			_expect(not layer.shots[shot.key].released and loaded_actor.recharge_age() > loaded_actor.RECHARGE_START,
				"The disc should visibly re-form before an immediate air follow-up without firing early")
		_sample(when+.001)
		if index == 1:
			_expect(layer.shots.size() == 2, "A quick air follow-up must retain the ground projectile")
		if not layer.shots.has(shot.key):
			_expect(false,"Swapping between ground and air targets must preserve both native attack modes")
			return
		var flight: Dictionary = layer.shots[shot.key]
		_expect(layer.entries[source.id].actor == loaded_actor and flight.target_id == target.id and flight.released,
			"The same ship and its disc must release the correct native round for each target layer")


func _orb_and_wreck() -> void:
	_clear()
	var ship := _unit(31, "tempest", 0, Vector2(8, 9))
	_roster([ship])
	_sample(4.0)
	if not host.has_model(ship.id):
		_expect(false, "The Tempest should acquire its rig")
		return
	var actor = host.tempests.entries[ship.id].actor
	var orb := actor.find_child("ChargeOrb", true, false) as Node3D
	if orb == null:
		_expect(false, "The original bow sphere should be independently animated")
		return
	var full: float = orb.scale.length()
	actor.fire_at("tectonic_disruptor", Vector2.RIGHT)
	_expect(not orb.is_visible_in_tree() or orb.scale.length() < full * .1, "The docked round must leave the disc at release")
	for frame in 16: actor.advance(.04, 0.0, 0.0)
	_expect(orb.is_visible_in_tree() and orb.scale.length() > full*.1 and orb.scale.length() < full*.98,
		"A partially condensed replacement round should be visible")
	for frame in 30: actor.advance(.04, 0.0, 0.0)
	_expect(orb.is_visible_in_tree() and absf(orb.scale.length()-full) < full*.06, "The replacement round should reach full size")
	var before: Dictionary = host.before_tick()
	_roster([])
	var death := {"type":"death","id":ship.id,"team":ship.team,"pos":ship.pos}
	host.events([death], before)
	host.tempests.event(death, before, game, host.clock)
	for frame in 7: _sample(4.05 + frame*.05)
	_expect(not orb.is_visible_in_tree() or orb.scale.length() < full*.04, "The remaining charge must dissipate during the first blast")
	for frame in 25: _sample(4.4 + frame*.05)
	_expect(not host.tempests.entries.has(ship.id), "The spent wreck must release its shared-view actor")


func _run() -> void:
	game.sim = TransferSnapshot.new()
	game.sim.catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units
	host.game = game
	root.add_child(host)
	_projectile("adept", 0, "roach")
	_projectile("tempest", 0, "roach")
	_projectile("tempest", 1, "banshee")
	_adept_motion()
	_transfer()
	_concealed_projection()
	_tempest_changes_target()
	_model_budget("adept")
	_model_budget("tempest")
	_orb_and_wreck()
	host.free()
	for failure in failures: printerr("FAIL: ", failure)
	print("Adept and Tempest presentation snapshots: ", failures.size(), " failures")
	quit(0 if failures.is_empty() else 1)
