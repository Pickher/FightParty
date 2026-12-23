extends RefCounted
## Presentation of known Ghosts. Instantiated models and the overflow atlas share
## a pose record; skill releases come only from the authoritative step events.
const Candidates = preload("res://scripts/visuals/view_candidates.gd")
const Actor = preload("res://scripts/visuals/ghost_actor.gd")
const Sprites = preload("res://scripts/visuals/ghost_sprites.gd")
const FX = preload("res://scripts/visuals/ghost_ordnance.gd")
const RigBounds = preload("res://scripts/visuals/rig_bounds.gd")
const RIG_PATH := "res://assets/models/ghost/ghost_rig.glb"
const MAX_LIVE := 24
const CLOAK_TIME := 0.48

var scene: Node3D
var model: PackedScene
var bounds: AABB
var entries := {}
var poses := {}
var shots: Array[Dictionary] = []
var _channels := {}
var _unseen_pulses := {}
var _time := -INF

func load_model() -> void:
	model = load(RIG_PATH) as PackedScene if ResourceLoader.exists(RIG_PATH) else null
	bounds = RigBounds.from_scene(model)
	if bounds.size.length_squared() < 0.000001:
		model = null

func _remove(id: int) -> void:
	var actor: Node3D = entries[id].actor
	actor.hide()
	actor.queue_free()
	entries.erase(id)

func reset() -> void:
	for id in entries.keys():
		_remove(id)
	poses.clear()
	shots.clear()
	_channels.clear()
	_unseen_pulses.clear()
	_time = -INF

func has_model(id: int) -> bool:
	return entries.has(id)

static func _snipe_state(unit: Dictionary) -> Dictionary:
	return unit.get("skill_states", {}).get("snipe", {})

func snapshot(unit: Dictionary, game = null) -> Dictionary:
	var result := {"kind":"ghost", "id":unit.id, "team":unit.team, "pos":unit.pos,
		"cloaked":unit.get("cloaked", false), "cloak_field_until_tick":unit.get("cloak_field_until_tick", 0),
		"revealed_until_tick":unit.get("revealed_until_tick", 0), "scan_revealed_until_tick":unit.get("scan_revealed_until_tick", 0)}
	if unit.get("channeling_skill", "") == "snipe":
		var target_id := int(_snipe_state(unit).get("target_id", _channels.get(unit.id, 0)))
		result.aim_target_id = target_id
		if game != null:
			var target: Dictionary = game.sim.by_id.get(target_id, {})
			result.target_visible = not target.is_empty() and game._unit_visible(target, false)
	return result

func render_time(sim, alpha: float) -> float:
	return maxf(_time, (float(sim.tick) - 1.0 + clampf(alpha, 0.0, 1.0)) / float(sim.rules.tick_rate))

static func _diameter(sim) -> float:
	var size: Array = sim.catalog.ghost.size
	return maxf(float(size[0]), float(size[1]))

# Both the pose at launch and the present observation must allow an identified
# shooter. Losing detection inside a step cannot disclose the departure point.
static func _observed_source(id: int, before: Dictionary, game) -> Dictionary:
	var old: Dictionary = before.get(id, {})
	var live: Dictionary = game.sim.by_id.get(id, {})
	var source: Dictionary = live if not live.is_empty() else old
	if source.get("kind") != "ghost" or not game._unit_visible(source):
		return {}
	if int(source.team) != 0 and old.is_empty():
		return {}
	return source

func _matching_snipe(data: Dictionary, before: Dictionary) -> int:
	var owner := 0
	for id in before:
		var old: Dictionary = before[id]
		if old.get("kind") != "ghost" or old.team != data.team or old.get("aim_target_id", 0) != data.id:
			continue
		# A missing or ambiguous owner retains the native target-only flash.
		if owner != 0:
			return 0
		owner = int(id)
	return owner

func _emp_area(sim, source_id: int) -> Dictionary:
	for area: Dictionary in sim.skill_areas:
		if int(area.source_id) == source_id and int(area.born) == sim.tick and area.config.get("effect") == "emp":
			return area
	return {}

func _add_shot(mode: String, id: int, source: Dictionary, origin: Vector2, goal: Vector2, time: float, sim) -> Dictionary:
	for previous in shots:
		if previous.mode == mode and previous.source_id == id and is_equal_approx(float(previous.time), time):
			return previous
	var heading := origin.direction_to(goal).angle()
	var pose: Dictionary = poses.get(id, {})
	var aim := 1.0 if mode == "snipe" else float(pose.get("aim", 0.0))
	var offset: Vector2 = Sprites.muzzle_offset(heading, float(pose.get("phase", 0.0)), false, aim, 0.0)
	var shot := {"mode":mode, "source_id":id, "team":source.team, "time":time, "body_pos":origin,
		"heading":heading, "aim":aim, "goal":goal, "origin":origin + offset * _diameter(sim),
		"bound":false, "expires":time + Actor.FIRE_DURATION}
	shots.append(shot)
	return shot

func event(data: Dictionary, before: Dictionary, game, _clock: float) -> bool:
	var type: String = data.type
	var sim = game.sim
	if type == "skill_used" and data.get("skill", "") in ["snipe", "emp"]:
		var id := int(data.id)
		var source := _observed_source(id, before, game)
		if data.skill == "snipe":
			if not source.is_empty():
				_channels[id] = int(data.target)
			return false
		var area := _emp_area(sim, id)
		if area.is_empty():
			return false
		if source.is_empty():
			# A visible but unidentified team still gets the generic projectile;
			# an unobserved launch must never acquire a beam on a later scan.
			var live: Dictionary = sim.by_id.get(id, before.get(id, {}))
			if live.is_empty() or not game._unit_visible(live, false) or not game._hidden_team(int(area.team)):
				_unseen_pulses[Vector2i(id, area.born)] = int(area.ready_tick)
			return false
		var time := (float(area.born) - 1.0) / float(sim.rules.tick_rate)
		var shot := _add_shot("emp", id, source, area.origin, area.pos, time, sim)
		shot.born = int(area.born)
		shot.ready_tick = int(area.ready_tick)
		shot.arrival = (float(area.ready_tick) - 1.0) / float(sim.rules.tick_rate)
		shot.radius = float(area.config.radius)
		shot.expires = maxf(float(shot.expires), float(shot.arrival) + FX.EMP_IMPACT_DURATION)
		return false
	if data.get("kind") != "ghost":
		return false
	if type == "attack" and data.get("mode") == "c10_rifle":
		var id := int(data.source_id)
		var source := _observed_source(id, before, game)
		if not source.is_empty():
			var victim: Dictionary = sim.by_id.get(data.get("target_id", 0), {})
			if victim.is_empty() or game._unit_visible(victim, false):
				_add_shot("rifle", id, source, data.from, data.to, float(data.time), sim)
		return true
	if type == "snipe_impact":
		var id := _matching_snipe(data, before)
		var source := _observed_source(id, before, game)
		var victim: Dictionary = sim.by_id.get(data.id, {})
		if not victim.is_empty() and not game._unit_visible(victim, false):
			return true
		if source.is_empty():
			return false
		var old: Dictionary = before[id]
		if victim.is_empty() and not old.get("target_visible", false):
			return false
		_channels.erase(id)
		_add_shot("snipe", id, source, old.pos, data.to, (float(sim.tick) - 1.0) / float(sim.rules.tick_rate), sim)
		return true
	if type == "area_impact":
		for shot in shots:
			if shot.mode != "emp" or shot.ready_tick != sim.tick or shot.team != data.team or not Vector2(shot.goal).is_equal_approx(data.to):
				continue
			if is_same(shot.get("impact_event"), data):
				return true
			if not shot.has("impact") and _visible_shot(shot, game):
				shot.impact_event = data
				shot.impact = (float(sim.tick) - 1.0) / float(sim.rules.tick_rate)
				return true
	return false

func owns_emp_area(area: Dictionary, _game) -> bool:
	if area.get("kind") != "ghost" or area.config.get("effect") != "emp":
		return false
	var id := int(area.source_id)
	if _unseen_pulses.has(Vector2i(id, area.born)):
		return true
	for shot in shots:
		if shot.mode == "emp" and shot.source_id == id and shot.born == area.born:
			return true
	return false

static func _visible_shot(shot: Dictionary, game) -> bool:
	if int(shot.team) == 0:
		return true
	var source: Dictionary = game.sim.by_id.get(shot.source_id, {})
	return not source.is_empty() and game._unit_visible(source)

static func _cloak_target(unit: Dictionary, sim) -> float:
	if not sim.is_cloaked(unit) or sim.tick < int(unit.get("revealed_until_tick", 0)) or sim.tick < int(unit.get("scan_revealed_until_tick", 0)):
		return 0.0
	# A detected enemy retains a light optical sheen. The surrounding visibility
	# gate removes the actor immediately when the detector loses the contact.
	return 1.0 if int(unit.team) == 0 else 0.25

func _make_pose(unit: Dictionary, pos: Vector2, sim) -> Dictionary:
	var motion: Vector2 = unit.pos - unit.get("prev", unit.pos)
	var heading := motion.angle() if not motion.is_zero_approx() else (0.0 if int(unit.team) == 0 else PI)
	var cloak := _cloak_target(unit, sim)
	if int(unit.team) == 0 and sim.is_cloaked(unit):
		cloak *= clampf((float(sim.tick) - float(unit.get("born", sim.tick))) / (float(sim.rules.tick_rate) * CLOAK_TIME), 0.0, 1.0)
	elif int(unit.team) != 0 and sim.is_cloaked(unit):
		cloak = 1.0
	return {"pos":pos, "heading":heading, "phase":0.0, "moving":false, "aim":0.0,
		"cloak":cloak, "age":INF, "shot_aim":0.0}

func _aim_direction(unit: Dictionary, game, pos: Vector2, alpha: float, channel: bool) -> float:
	var id: int
	if channel:
		id = int(_snipe_state(unit).get("target_id", _channels.get(unit.id, 0)))
	else:
		id = int(unit.get("attack_target_id", 0))
		if id == 0:
			id = int(unit.get("locked_target_id", 0))
	var goal: Vector2
	if id < 0 and not channel:
		goal = game.sim.base_pos(1 - int(unit.team))
	else:
		var target: Dictionary = game.sim.by_id.get(id, {})
		if target.is_empty() or not game._unit_visible(target, false):
			return NAN
		goal = Vector2(target.get("prev", target.pos)).lerp(target.pos, alpha)
	return pos.direction_to(goal).angle() if not pos.is_equal_approx(goal) else NAN

func _create(id: int, pose: Dictionary) -> bool:
	var actor = Actor.new()
	scene.add_child(actor)
	if not actor.setup(model, bounds, pose.heading):
		actor.hide()
		actor.queue_free()
		model = null
		return false
	actor.set_sprite_pose(pose.heading, pose.phase, pose.moving, pose.aim, pose.age, pose.cloak)
	entries[id] = {"actor":actor}
	return true

func _place_and_animate(pose: Dictionary, shot: Dictionary, unit: Dictionary, view, dt: float,
		diameter: float, distance: float, heading: float, bearing: float, channel: bool) -> void:
	var actor = entries[unit.id].actor
	var center: Vector2 = view.point(pose.pos)
	actor.position = Vector3(center.x, -100.0, center.y)
	actor.scale = Vector3.ONE * view.pixels(diameter)
	actor.set_cloak_amount(pose.cloak)
	actor.set_aiming(channel)
	actor.advance(dt, heading, distance / diameter, bearing)
	if not shot.is_empty() and not shot.bound:
		actor.fire_at((Vector2(shot.goal) - Vector2(shot.body_pos)) / diameter, pose.age)
		var muzzle: Vector3 = actor.muzzle_position()
		var offset: Vector2 = (Vector2(muzzle.x, muzzle.z) - center) / view.pixels(1.0)
		shot.origin = Vector2(shot.body_pos) + offset
		shot.bound = true
	pose.heading = actor.heading
	pose.phase = actor.travel_phase()
	pose.aim = actor.aim_weight

func sync(game, view, dt: float, _clock: float, alpha: float) -> void:
	var sim = game.sim
	if not sim.catalog.has("ghost"):
		return
	var now := render_time(sim, alpha)
	if sim.get("finished") == true and is_finite(_time):
		now = maxf(now, _time + dt)
	_time = now
	var releases := {}
	for index in range(shots.size() - 1, -1, -1):
		var shot := shots[index]
		if now >= float(shot.expires):
			shots.remove_at(index)
		elif now >= float(shot.time) and now - float(shot.time) < Actor.FIRE_DURATION and not releases.has(shot.source_id):
			releases[shot.source_id] = shot
	for key in _unseen_pulses.keys():
		if int(_unseen_pulses[key]) <= int(sim.tick):
			_unseen_pulses.erase(key)
	var diameter := _diameter(sim)
	var camera: Rect2 = game._camera_rect().grow(diameter * 2.0)
	var retained := {}
	var onscreen := {}
	for unit: Dictionary in Candidates.units(game):
		if unit.kind != "ghost" or not game._unit_visible(unit):
			continue
		var channel: bool = unit.get("channeling_skill", "") == "snipe"
		if not channel:
			_channels.erase(unit.id)
		var pos := Vector2(unit.get("prev", unit.pos)).lerp(unit.pos, alpha)
		if not camera.has_point(pos):
			continue
		onscreen[unit.id] = true
		var pose: Dictionary = poses.get(unit.id, {})
		if pose.is_empty():
			pose = _make_pose(unit, pos, sim)
			poses[unit.id] = pose
		var distance := pos.distance_to(pose.pos) if dt > 0.0 else 0.0
		pose.pos = pos
		pose.cloak = move_toward(pose.cloak, _cloak_target(unit, sim), dt / CLOAK_TIME)
		var motion: Vector2 = unit.pos - unit.get("prev", unit.pos)
		var bearing := _aim_direction(unit, game, pos, alpha, channel)
		var shot: Dictionary = releases.get(unit.id, {})
		pose.age = INF if shot.is_empty() else now - float(shot.time)
		pose.shot_aim = float(shot.get("aim", 0.0))
		if not shot.is_empty():
			bearing = float(shot.heading)
		var heading := motion.angle() if not motion.is_zero_approx() else float(pose.heading)
		pose.moving = not motion.is_zero_approx() and not channel
		if is_finite(bearing) and not pose.moving:
			heading = bearing
		if scene != null and model != null and retained.size() < MAX_LIVE and (entries.has(unit.id) or _create(unit.id, pose)):
			retained[unit.id] = true
			_place_and_animate(pose, shot, unit, view, dt, diameter, distance, heading, bearing, channel)
		else:
			pose.heading = rotate_toward(float(pose.heading), heading, dt * 8.0) if shot.is_empty() else float(shot.heading)
			pose.aim = move_toward(float(pose.aim), 1.0 if channel else 0.0, dt / Actor.AIM_RAISE_TIME)
			if pose.moving:
				pose.phase = Actor.next_walk_phase(float(pose.phase), distance / diameter, dt)
			if not shot.is_empty() and not shot.bound:
				var offset: Vector2 = Sprites.muzzle_offset(pose.heading, pose.phase, pose.moving, maxf(pose.shot_aim, pose.aim), pose.age)
				shot.origin = Vector2(shot.body_pos) + offset * diameter
				shot.bound = true
	for id in entries.keys():
		if not retained.has(id):
			_remove(id)
	for id in poses.keys():
		if not onscreen.has(id):
			poses.erase(id)
	for id in _channels.keys():
		var owner: Dictionary = sim.by_id.get(id, {})
		if owner.is_empty() or not game._unit_visible(owner):
			_channels.erase(id)

func draw_fallback(canvas: CanvasItem, center: Vector2, diameter: float, unit: Dictionary, game, _alpha: float) -> void:
	var pose: Dictionary = poses.get(unit.id, {})
	if pose.is_empty():
		pose = _make_pose(unit, unit.pos, game.sim)
	var aim := maxf(float(pose.aim), float(pose.shot_aim)) if is_finite(pose.age) else float(pose.aim)
	Sprites.draw(canvas, center, diameter, pose.heading, pose.phase, pose.moving, aim, pose.age, pose.cloak)

func draw_effects(canvas: CanvasItem, view, game, alpha: float) -> void:
	if shots.is_empty():
		return
	var now := render_time(game.sim, alpha)
	var area: Rect2 = game._camera_rect().grow(1.5)
	for shot in shots:
		if shot.mode == "emp" and shot.has("impact") and area.grow(shot.radius).has_point(shot.goal):
			FX.draw_emp_impact(canvas, view, shot.goal, shot.radius, now - float(shot.impact))
		if not area.intersects(Rect2(shot.origin, Vector2.ZERO).expand(shot.goal), true):
			continue
		if not _visible_shot(shot, game):
			continue
		var age := now - float(shot.time)
		FX.draw_shot(canvas, view, shot.mode, shot.origin, shot.goal, age)
		if shot.mode == "emp" and age >= 0.0 and now < float(shot.arrival):
			var progress := clampf(age / maxf(0.001, float(shot.arrival) - float(shot.time)), 0.0, 1.0)
			FX.draw_emp_flight(canvas, view, shot.origin, shot.goal, progress)
