extends "res://tests/cyclone_banshee_visual_smoke.gd"
## Presentation only. Run with godot --headless --script res://tests/dark_templar_visual_smoke.gd
const Atlas = preload("res://scripts/visuals/dark_templar_sprites.gd")

class TemplarSnapshot extends Snapshot:
	var teleports: Dictionary = {}
	var attack_sequences: Array = []


func _templar(id: int, team := 0) -> Dictionary:
	var unit := _unit(id, "dark_templar", team, Vector2(8, 8))
	unit.cloaked = true
	return unit


func _poses(actor) -> void:
	var left := actor.find_child("SoleL", true, false) as Node3D
	var right := actor.find_child("SoleR", true, false) as Node3D
	var wrist := actor.find_child("WristR", true, false) as Node3D
	var hand := actor.find_child("WristL", true, false) as Node3D
	var shoulder_l := actor.find_child("ShoulderL", true, false) as Node3D
	var shoulder_r := actor.find_child("ShoulderR", true, false) as Node3D
	var near := actor.find_child("BladeBaseA", true, false) as Node3D
	var far := actor.find_child("BladeBaseB", true, false) as Node3D
	var first := actor.find_child("BladeTipA", true, false) as Node3D
	var second := actor.find_child("BladeTipB", true, false) as Node3D
	if not (left and right and wrist and hand and shoulder_l and shoulder_r and near and far and first and second):
		_expect(false, "Both feet and both blade tips must exist on the rig")
		return
	_expect(wrist.is_ancestor_of(first) and wrist.is_ancestor_of(second), "Both blades must follow the same hand")
	# Check sole contacts in local space before the top-down projection.
	var model: Node3D = actor.model_root
	var lead := Vector2(INF, -INF)
	var floor_y := INF
	for i in 16:
		actor.set_sprite_pose(0.0, &"move", float(i) / 16)
		var a := model.to_local(left.global_position)
		var b := model.to_local(right.global_position)
		if i == 0:
			floor_y = minf(a.y, b.y)
		_expect(absf(minf(a.y, b.y) - floor_y) < .002, "One foot must stay planted at each step")
		var dx := a.x - b.x
		lead = Vector2(minf(lead.x, dx), maxf(lead.y, dx))
		var shoulders := model.to_local(shoulder_r.global_position) - model.to_local(shoulder_l.global_position)
		_expect(absf(atan2(shoulders.x, shoulders.z)) < deg_to_rad(15), "Chest must face the walk direction")
		if absf(dx) > .55:
			var hands := model.to_local(wrist.global_position) - model.to_local(hand.global_position)
			_expect(hands.x * signf(dx) > .24, "The opposite hand must lead the stride")
	_expect(lead.x < -.65 and lead.y > .65, "Both legs need a full stride")

	actor.set_sprite_pose(0.0, &"attack", 0.0)
	var a := model.to_local(first.global_position)
	var b := model.to_local(second.global_position)
	var span := a.distance_to(b)
	var sweep := Vector2.ZERO
	var shaft := model.to_local(near.global_position) - model.to_local(far.global_position)
	var last_angle := atan2(shaft.z, shaft.x)
	var arc := 0.0
	var back_foot := model.to_local(right.global_position)
	for frame in 12:
		actor.set_sprite_pose(0.0, &"attack", (frame + 1) / 24.0)
		var tip_a := model.to_local(first.global_position)
		var tip_b := model.to_local(second.global_position)
		_expect(absf(tip_a.distance_to(tip_b) - span) < .002, "The double blade must remain rigid")
		_expect(model.to_local(right.global_position).distance_to(back_foot) < .002, "The back foot must stay planted in the lunge")
		shaft = model.to_local(near.global_position) - model.to_local(far.global_position)
		var angle := atan2(shaft.z, shaft.x)
		arc += angle_difference(last_angle, angle)
		last_angle = angle
		sweep = sweep.max(Vector2(a.distance_to(tip_a), b.distance_to(tip_b)))
	_expect(absf(arc) > PI, "A complete sweep must travel past the opposite flank")
	_expect(sweep.x > span * 1.25 and sweep.y > span * .65, "Both ends must sweep through the cut")

	actor.set_sprite_pose(0.0, &"idle", 0.0)
	var initial := model.global_transform
	for partner in ["dark_templar", "high_templar"]:
		_expect(actor.set_merge_pose(partner, Vector2.DOWN, .35), "Missing merge hook for " + partner)
		_expect(actor.merge_anchor().is_finite(), "The merge anchor must be a world-space point")
		_expect(not model.global_basis.is_equal_approx(initial.basis), "A merge participant must face the partner")
		actor.clear_merge_pose()
		_expect(model.global_transform.is_equal_approx(initial), "Cancelling the merge must restore the live pose")
	_expect(not actor.set_merge_pose("roach", Vector2.RIGHT, .35), "Unsupported partners must not enter a merge")


func _contact(unit: Dictionary, target: Dictionary) -> Dictionary:
	return {"event":{"type":"attack", "kind":unit.kind, "source_id":unit.id, "team":unit.team,
		"target_id":target.id, "from":unit.pos, "to":target.pos, "time":_time() + .02,
		"mode":"warp_blades", "strike":0, "projectile":false, "splash":0.0}}


func _contact_and_death() -> void:
	_clear()
	var unit := _templar(11)
	var target := _unit(12, "roach", 1, unit.pos + Vector2.RIGHT * .8)
	unit.locked_target_id = target.id
	_roster([unit, target])
	_sample(2.0)
	var layer = host.dark_templars
	if not host.has_model(unit.id):
		_expect(false, "An allied cloaked Templar needs a visible rig")
		return
	var actor = layer.entries[unit.id].actor
	_poses(actor)
	var shot := _contact(unit, target)
	var before: Dictionary = host.before_tick()
	_expect(_send(layer, shot, before) and _send(layer, shot, before), "The layer must own repeated contact events")
	_sample(2.01)
	_expect(actor.slash_age >= actor.SLASH_DURATION, "No cut before the native contact")
	_sample(2.03)
	_expect(is_equal_approx(actor.slash_age, .01) and layer._strikes.get(unit.id, []).size() == 1,
		"A single contact should release one sweep at the interpolated time")
	var age: float = actor.slash_age
	game.paused = true
	host.sync(view, .1)
	game.paused = false
	_expect(is_equal_approx(actor.slash_age, age), "Pause must freeze the cut")
	_roster([])
	layer.event({"type":"death", "id":unit.id, "team":unit.team, "pos":unit.pos}, before, game, host.clock)
	_expect(not host.has_model(unit.id) and actor.death_age >= 0.0, "Death must interrupt the live pose")
	for i in 24:
		_sample(2.05 + i / float(RATE))
	_expect(layer.entries.is_empty() and layer._flat_wrecks.is_empty(), "Dissolve must release the rig and ashes")


func _blink(enemy: bool) -> void:
	_clear()
	var layer = host.dark_templars
	var unit := _templar(31, int(enemy))
	var target := _unit(32, "roach", 1 - unit.team, unit.pos + Vector2(8.8, 0))
	_roster([unit, target])
	_sample(4.0)
	var before: Dictionary = host.before_tick()
	var event := {"type":"mobility", "team":unit.team, "kind":unit.kind, "from":unit.pos, "to":unit.pos + Vector2(8, 0)}
	unit.pos = event.to
	game.sim.teleports[unit.id] = true
	game.sim.tick += 1
	if enemy:
		_expect(not host.has_model(unit.id) and not before.has(unit.id), "An undetected unit must stay hidden")
		_expect(layer.event(event, before, game, host.clock) and layer._blinks.is_empty(), "A concealed blink must not draw either endpoint")
		_expect(_send(layer, _contact(unit, target), before) and layer.shots.is_empty(),
			"An undetected attacker must not expose a slash")
		unit.scan_revealed_until_tick = game.sim.tick + 2
	_expect(layer.event(event, before, game, host.clock), "A blink without source_id must be claimed")
	var blink: Dictionary = layer._blinks.get(unit.id, {})
	var start: Vector2 = event.to if enemy else event.from
	_expect(blink.get("from") == start and blink.get("to") == event.to, "Only previously visible departures may leave an echo")
	for alpha in [0.0, .3, .7, 1.0]:
		game.accumulator = alpha / RATE
		host.sync(view, .01)
		_expect(host.has_model(unit.id) and layer.entries[unit.id].pos == event.to
			and layer.display_position(unit, alpha, game.sim.tick) == event.to, "No interpolation across a teleport")
	if host.has_model(unit.id):
		var actor = layer.entries[unit.id].actor
		_expect(actor.blink_age >= 0.0 and actor.blink_age < actor.BLINK_DURATION, "A live arrival must materialize")
	game.sim.teleports.clear()
	unit.prev = unit.pos
	_sample(4.2)
	if enemy:
		_expect(not host.has_model(unit.id) and layer._blinks.is_empty(), "Loss of detection must remove the actor and its echo")
	_sample(4.6)
	_expect(layer._blinks.is_empty(), "Blink effects must expire")


func _atlas() -> void:
	var texture := load(Atlas.PATH) as Texture2D
	if texture == null:
		_expect(false, "Missing Templar fallback atlas")
		return
	var sheet := Rect2i(Vector2i.ZERO, Vector2i(texture.get_size()))
	for action: StringName in Atlas.CLIPS:
		var clip: Vector2i = Atlas.CLIPS[action]
		for i in clip.y:
			var frame := Atlas.frame_at(action, Atlas.sample_phase(action, i))
			_expect(frame == i and sheet.encloses(Atlas.tile(Atlas.BEARINGS - 1, clip.x + frame)),
				"Invalid fallback frame for %s %d" % [action, i])
	_clear()
	var layer = host.dark_templars
	var units := []
	for i in layer.MAX_LIVE + 1:
		units.append(_templar(100 + i))
	var last: Dictionary = units.back()
	var target := _unit(200, "roach", 1, last.pos + Vector2.RIGHT * .8)
	units.append(target)
	_roster(units)
	_sample(5.0)
	_expect(layer.entries.size() == layer.MAX_LIVE and not host.has_model(last.id), "Overflow units must use the atlas")
	_expect(_send(layer, _contact(last, target), host.before_tick()), "A capped Templar still needs to claim its attack")
	_sample(5.05)
	var sample := preload("res://tests/protoss_walker_visual_smoke.gd").FallbackSample.new()
	sample.layer = layer
	sample.game = game
	sample.unit = last
	root.add_child(sample)
	await process_frame
	await process_frame
	_expect(sample.sampled and layer._steps.has(last.id), "A capped Templar must reach the 2D draw path")
	sample.free()
	units.erase(last)
	units.push_front(last)
	_roster(units)
	_sample(5.1)
	_expect(host.has_model(last.id) and is_equal_approx(layer.entries[last.id].actor.slash_age, .08),
		"Promotion from the atlas must preserve the original release time")


func _run() -> void:
	game.sim = TemplarSnapshot.new()
	game.sim.catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units
	host.game = game
	root.add_child(host)
	_contact_and_death()
	_blink(false)
	_blink(true)
	await _atlas()
	host.free()
	for failure in failures: printerr("FAIL: ", failure)
	print("Dark Templar presentation snapshots: ", failures.size(), " failures")
	quit(0 if failures.is_empty() else 1)
