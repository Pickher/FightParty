extends SceneTree
## Presentation-only checks. Each tick and native event is supplied by the fixture.
## Run after importing the project with godot --headless -s tests/ghost_visual_smoke.gd.
const Host = preload("res://scripts/visuals/medivac_3d.gd")
const Fixtures = preload("res://tests/cyclone_banshee_visual_smoke.gd")
const ViewFixture = preload("res://tests/mech_visual_smoke.gd")
const DT := 0.05

class Snapshot extends Fixtures.Snapshot:
	func is_visible_to(team: int, unit: Dictionary) -> bool:
		return super.is_visible_to(team, unit) or tick < int(unit.get("revealed_until_tick", 0))

var game := Fixtures.Game.new()
var view := ViewFixture.FixtureView.new()
var host = Host.new()
var ghost := {"id":41, "kind":"ghost", "team":0, "prev":Vector2(8, 9), "pos":Vector2(8, 9), "hp":125.0, "cloaked":true}
var target := {"id":42, "kind":"roach", "team":1, "prev":Vector2(16, 9), "pos":Vector2(16, 9), "hp":150.0}
var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, description: String) -> void:
	if not ok:
		failures.append(description)
		printerr("FAIL: ", description)

func _units(roster: Array) -> void:
	game.sim.units = roster
	game.sim.by_id.clear()
	for unit in roster:
		game.sim.by_id[unit.id] = unit

func _frame() -> void:
	game.sim.tick += 1
	host.sync(view, DT)

func _skill(id: String, unit: Dictionary, victim: Dictionary) -> Dictionary:
	return {"type":"skill_used", "skill":id, "id":unit.id, "target":victim.id, "team":unit.team}

func _snipe_hit(victim: Dictionary) -> Dictionary:
	return {"type":"snipe_impact", "id":victim.id, "kind":"ghost", "team":0, "from":victim.pos, "to":victim.pos}

func _emp(unit: Dictionary, victim: Dictionary) -> Dictionary:
	var config: Dictionary = game.sim.catalog.ghost.skills.emp.duplicate()
	config.effect = "emp"
	config.projectile = true
	config.target_layers = ["ground", "air"]
	config.attacks_structures = true
	config.delay = unit.pos.distance_to(victim.pos) / float(config.projectile_speed)
	return {"source_id":unit.id, "team":unit.team, "kind":"ghost", "cloaked":unit.cloaked,
		"origin":unit.pos, "pos":victim.pos, "born":game.sim.tick,
		"ready_tick":game.sim.tick + maxi(1, ceili(config.delay / DT)), "config":config, "rooted":{}, "pulse":0}

func _dispatch(events: Array, before: Dictionary) -> Array:
	host.events(events, before)
	var owned := []
	for data in events:
		owned.append(host.ghosts.event(data, before, game, host.clock))
	host.sync(view, 0.0)
	return owned

func _start_snipe(shooter: Dictionary, victim: Dictionary) -> void:
	shooter.channeling_skill = "snipe"
	shooter.skill_states = {"snipe":{"target_id":victim.id, "finish_tick":game.sim.tick + 40, "channeling_skill":"snipe"}}

func _end_snipe(shooter: Dictionary) -> void:
	shooter.erase("channeling_skill")
	shooter.skill_states = {"snipe":{}}

func _rifle(shooter: Dictionary, victim: Dictionary, serial: int) -> Dictionary:
	return {"type":"attack", "kind":"ghost", "mode":"c10_rifle", "team":shooter.team, "source_id":shooter.id,
		"target_id":victim.id, "strike":0, "from":shooter.pos, "to":victim.pos, "splash":0.0,
		"projectile":true, "projectile_id":serial, "time":float(game.sim.tick) * DT}

func _find_shot(mode: String, shooter: Dictionary) -> Dictionary:
	for shot in host.ghosts.shots:
		if shot.mode == mode and int(shot.source_id) == int(shooter.id): return shot
	return {}

func _check_upright_stride(actor, facing: float) -> void:
	var model: Node3D = actor.model_root
	var pelvis := model.find_child("Pelvis", true, false) as Node3D
	var knees := [model.find_child("KneeL", true, false), model.find_child("KneeR", true, false)]
	var ankles := [model.find_child("AnkleL", true, false), model.find_child("AnkleR", true, false)]
	var soles := [model.find_child("SoleL", true, false), model.find_child("SoleR", true, false)]
	var height: float = host.ghosts.bounds.size.y

	actor.set_sprite_pose(facing, 0.0, false, 1.0)
	var braced_height := model.to_local(pelvis.global_position).y - minf(
		model.to_local(soles[0].global_position).y, model.to_local(soles[1].global_position).y)
	actor.set_sprite_pose(facing, 0.0, true)
	var lowest_hips := INF
	var support_samples := PackedInt32Array([0, 0])
	var support_angles := PackedFloat32Array([0.0, 0.0])
	for frame in 32:
		actor.advance(1.0 / 32.0, facing, actor.WALK_CYCLE / 32.0)
		var left_y := model.to_local(soles[0].global_position).y
		var right_y := model.to_local(soles[1].global_position).y
		lowest_hips = minf(lowest_hips, model.to_local(pelvis.global_position).y - minf(left_y, right_y))
		if absf(left_y - right_y) < height * 0.02:
			continue # Both soles are near the ground during weight transfer.
		var side := 0 if left_y < right_y else 1
		var knee: Node3D = knees[side]
		var to_hip := knee.to_local(knee.get_parent_node_3d().global_position)
		var to_ankle := knee.to_local(ankles[side].global_position)
		support_angles[side] += to_hip.angle_to(to_ankle)
		support_samples[side] += 1
	for side in 2:
		_expect(support_samples[side] >= 4, "Each foot must take its turn carrying the moving Ghost")
		if support_samples[side] > 0:
			var mean_angle := rad_to_deg(support_angles[side] / support_samples[side])
			_expect(mean_angle > 145.0, "The loaded knee should approach extension through single support")
	_expect(lowest_hips > braced_height + height * 0.15, "Walking should stay clearly taller than the held snipe pose")

func _movement_and_cloak() -> void:
	var layer = host.ghosts
	if not host.has_model(ghost.id):
		_expect(false, "The Ghost must share the live battlefield viewport")
		return
	var actor = layer.entries[ghost.id].actor
	var left := actor.find_child("KneeL", true, false) as Node3D
	var right := actor.find_child("KneeR", true, false) as Node3D
	if left == null or right == null:
		_expect(false, "The combat model should expose both articulated knees")
		return
	var first := 0.0
	var last := 0.0
	for step in 32:
		ghost.prev = ghost.pos
		ghost.pos += Vector2(0.065, 0.0)
		_frame()
		var swing := left.rotation.z - right.rotation.z
		first = minf(swing, first)
		last = maxf(swing, last)
	_expect(last - first > 0.14, "The two legs should visibly alternately flex during travel")
	ghost.prev = ghost.pos
	ghost.cloaked = false
	for index in 14: _frame()
	var clear: float = actor.cloak_amount
	ghost.cloaked = true
	_frame()
	var midway: float = actor.cloak_amount
	for index in 14: _frame()
	_expect(clear < midway and midway < float(actor.cloak_amount), "Cloaking should cross intermediate shimmer phases")
	var before_pause: Transform3D = left.global_transform
	var before_clock: float = host.clock
	game.paused = true
	host.sync(view, 0.075)
	game.paused = false
	_expect(left.global_transform.is_equal_approx(before_pause) and is_equal_approx(host.clock, before_clock), "Pause should freeze both rig and rendering clock")

func _channels() -> void:
	var layer = host.ghosts
	var actor = layer.entries[ghost.id].actor
	var before: Dictionary = host.before_tick()
	_start_snipe(ghost, target)
	_dispatch([_skill("snipe",ghost,target)], before)
	for i in 16: _frame()
	_expect(actor.aim_weight > 0.8 and layer.shots.is_empty(), "A channel holds a rifle-up pose, with no early discharge")
	var sole := actor.find_child("SoleL", true, false) as Node3D
	var planted := actor.to_local(sole.global_position) as Vector3
	for i in 5: _frame()
	_expect(actor.to_local(sole.global_position).distance_to(planted) < 0.012, "Aiming should hold the settled stance")
	before = host.before_tick()
	_end_snipe(ghost)
	_dispatch([], before)
	for i in 12: _frame()
	_expect(actor.aim_weight < .15 and layer.shots.is_empty(), "Losing a channel releases aim without manufacturing a shot")

	var second := ghost.duplicate(true)
	second.id = 44
	second.prev += Vector2(0, 2)
	second.pos = second.prev
	var other := target.duplicate(true)
	other.id = 45
	other.prev += Vector2(0, 2)
	other.pos = other.prev
	_units([ghost, second, target, other])
	_frame()
	before = host.before_tick()
	_start_snipe(ghost, target)
	_start_snipe(second, other)
	_dispatch([_skill("snipe",ghost,target), _skill("snipe",second,other)], before)
	for i in 39: _frame()
	before = host.before_tick()
	game.sim.tick += 1
	_end_snipe(second)
	_end_snipe(ghost)
	var hit := {"type":"attack_hit", "id":target.id, "kind":"ghost", "team":0, "strike":0, "amount":170}
	var other_hit := hit.duplicate()
	other_hit.id = other.id
	var claimed := _dispatch([other_hit, _snipe_hit(other), hit, _snipe_hit(target)], before)
	var a := _find_shot("snipe", ghost)
	var b := _find_shot("snipe", second)
	_expect(not a.is_empty() and not b.is_empty() and claimed[1] and claimed[3],
		"Simultaneous completed channels should each own their target's native impact")
	if not a.is_empty() and not b.is_empty():
		_expect(a.goal == target.pos and b.goal == other.pos and not is_equal_approx(a.origin.y,b.origin.y),
			"Target-only snipes must resolve back to distinct muzzle sockets")
	_expect(actor.shot_age < actor.FIRE_DURATION, "Snipe release should trigger rifle recoil")
	_units([ghost, target])
	for i in 10: _frame()

func _emp_and_visibility() -> void:
	var layer = host.ghosts
	var before: Dictionary = host.before_tick()
	var area := _emp(ghost,target)
	var goal: Vector2 = area.pos
	var cast := {"type":"area_cast", "from":ghost.pos, "to":goal, "team":0, "kind":"ghost", "radius":area.config.radius}
	game.sim.skill_areas.assign([area])
	_dispatch([cast, _skill("emp",ghost,target)],before)
	var shot := _find_shot("emp",ghost)
	_expect(not shot.is_empty() and layer.owns_emp_area(area,game),
		"Only the named EMP caster should own its native travelling pulse")
	if not shot.is_empty():
		_expect(shot.goal == goal and int(shot.ready_tick) == int(area.ready_tick), "EMP should travel to its original ground position on native time")
	_expect(layer.entries[ghost.id].actor.shot_age < layer.entries[ghost.id].actor.FIRE_DURATION, "EMP should use the same rifle recoil")
	target.prev = target.pos
	target.pos += Vector2(1.5,0.3)
	while game.sim.tick + 1 < area.ready_tick: _frame()
	before = host.before_tick()
	game.sim.tick = area.ready_tick
	game.sim.skill_areas.clear()
	var impact := {"type":"area_impact", "from":goal, "to":goal, "team":0,"kind":"ghost","radius":area.config.radius}
	var claim := _dispatch([impact], before)
	_expect(shot.get("goal", Vector2.INF) == goal and shot.has("impact"), "EMP contact must use the locked ground position even if the target moved")
	_expect(claim[0], "The arrival should consume the matching native ring at its ground position")
	for i in 10: _frame()
	before = host.before_tick()
	_dispatch([_rifle(ghost,target,300)],before)
	_expect(not _find_shot("rifle",ghost).is_empty(), "Basic attacks should emit one ordinary rifle flash")
	for i in 10: _frame()
	ghost.team = 1
	target.team = 0
	game.sim.detected = false
	_frame()
	_expect(not layer.has_model(ghost.id) and not layer.poses.has(ghost.id), "An undetected enemy immediately loses both 3D actor and 2D pose")
	before = host.before_tick()
	_dispatch([_rifle(ghost,target,301)],before)
	_expect(layer.shots.is_empty(), "Undetected fire must not publish the shooter's muzzle or tracer")
	var hidden_emp := _emp(ghost,target)
	game.sim.skill_areas.assign([hidden_emp])
	_dispatch([_skill("emp",ghost,target)], before)
	_expect(layer.shots.is_empty() and layer.owns_emp_area(hidden_emp,game),
		"An undetected EMP launch must suppress the default area projectile and keep the muzzle private")
	ghost.scan_revealed_until_tick = game.sim.tick + 12
	_frame()
	_expect(layer.has_model(ghost.id), "Scanning should restore the visible enemy Ghost")
	_expect(layer.shots.is_empty() and layer.owns_emp_area(hidden_emp,game),
		"Detecting the Ghost after launch must not retroactively reveal the EMP flight")
	game.sim.skill_areas.clear()
	ghost.erase("scan_revealed_until_tick")
	_frame()
	_expect(not layer.has_model(ghost.id), "Scan expiry must remove the actor immediately")

func _fallback() -> void:
	var layer = host.ghosts
	host.reset()
	var previous_model = layer.model
	layer.model = null
	ghost.team = 0
	target.team = 1
	_frame()
	_expect(not layer.has_model(ghost.id) and layer.poses.has(ghost.id), "A missing model should retain an animated fallback")
	var before: Dictionary = host.before_tick()
	_start_snipe(ghost,target)
	_dispatch([_skill("snipe",ghost,target)],before)
	for i in 12: _frame()
	if layer.poses.has(ghost.id):
		_expect(layer.poses[ghost.id].aim > 0.8, "The sprite fallback reflects the channel")
	before = host.before_tick()
	_end_snipe(ghost)
	_dispatch([_snipe_hit(target)],before)
	var shot := _find_shot("snipe",ghost)
	_expect(not shot.is_empty(), "The fallback should fire the completed channel")
	if not shot.is_empty():
		var offset: Vector2 = layer.Sprites.muzzle_offset(shot.heading, layer.poses[ghost.id].phase, false, 1.0, layer.poses[ghost.id].age)
		var from_sprite: Vector2 = ghost.pos + offset * float(game.sim.catalog.ghost.size[0])
		_expect(shot.origin.distance_to(from_sprite) < 0.002, "The fallback tracer must begin at the muzzle of the sampled braced pose")
	host.reset()
	_expect(layer.poses.is_empty() and layer.shots.is_empty() and layer.entries.is_empty(), "Reset releases all sprite, model and weapon states")
	layer.model = previous_model

func _run() -> void:
	game.sim = Snapshot.new()
	game.fog = false
	game.sim.catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units
	game.accumulator = DT * 0.99
	host.game = game
	root.add_child(host)
	_units([ghost,target])
	_frame()
	if host.has_model(ghost.id):
		var actor = host.ghosts.entries[ghost.id].actor
		for facing in [0.0, PI]:
			_check_upright_stride(actor, facing)
		actor.set_sprite_pose(0.0, 0.0, false)
		_movement_and_cloak()
		_channels()
		_emp_and_visibility()
		_fallback()
	else:
		_expect(false,"Ghost combat rig did not load into the battlefield")
	host.free()
	print("Ghost visual snapshots: ", failures.size(), " failures")
	quit(0 if failures.is_empty() else 1)
