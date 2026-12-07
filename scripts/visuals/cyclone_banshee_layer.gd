extends "res://scripts/visuals/tracked_projectile_layer.gd"
## The live model and layered sprite use the same launch events and model-space sockets.
const Cyclone = preload("res://scripts/visuals/cyclone_actor.gd")
const Banshee = preload("res://scripts/visuals/banshee_actor.gd")
const Sprites = preload("res://scripts/visuals/cyclone_banshee_sprites.gd")
const RapidPod = preload("res://scripts/visuals/cyclone_rapid_round.gd")
const Rocket = preload("res://scripts/visuals/viking_ordnance.gd")
const ModelBounds = preload("res://scripts/visuals/rig_bounds.gd")
var _sprite_poses: Dictionary = {}
var _frame := 0
var _pose_time := 0.0
var _recent_fire: Dictionary = {} # The last released shot survives a 3D/atlas handoff.
var _neutral_shots: Dictionary = {} # Native projectile ID to expiry for anonymous visible launches.

func _init(kind: String) -> void:
	_has_sprite_fallback = true
	if kind == "banshee":
		super(kind, "backlash_rockets", "ground", Banshee, Rocket)
		_turn_to_target_at_rest = true
	else:
		super(kind, "rapid_pod", "ground", Cyclone, RapidPod)
		_weapons["typhoon_air"] = Rocket

func load_model() -> void:
	var path: String = _actor_script.RIG_PATH
	model = load(path) as PackedScene if ResourceLoader.exists(path) else null
	bounds = ModelBounds.from_scene(model)
	if maxf(bounds.size.x, bounds.size.z) < 0.0001:
		model = null

func reset() -> void:
	super()
	_sprite_poses.clear()
	_recent_fire.clear()
	_neutral_shots.clear()
	_pose_time = 0.0

func _target_layer_for(unit: Dictionary) -> String:
	return "air" if _kind == "cyclone" and int(unit.get("weapon_index", 0)) == 1 else "ground"

func _multi_strike(_mode: String) -> bool:
	return _kind == "banshee"

static func _cloak_appearance(unit: Dictionary, sim) -> bool:
	return sim.is_cloaked(unit) and int(sim.tick) >= int(unit.get("revealed_until_tick", 0))

func _sample_form(entry: Dictionary, unit: Dictionary, sim, _time: float) -> void:
	if _kind == "banshee":
		entry.height = 0.0
		entry.actor.set_cloaked(_cloak_appearance(unit, sim))

func _create(id: int, source: Dictionary, pos: Vector2) -> bool:
	var sprite: Dictionary = _sprite_poses.get(id, {})
	if not super(id, source, pos):
		return false
	if sprite.has("frame"):
		var actor = entries[id].actor
		if _kind == "banshee":
			actor.set_sprite_pose(sprite.heading, sprite.aim, sprite.phase, source.pos != source.get("prev", source.pos))
		else:
			actor.set_sprite_pose(sprite.heading, sprite.aim, sprite.phase)
		entries[id].heading = sprite.heading
		var fire: Dictionary = _recent_fire.get(id, {})
		if not fire.is_empty():
			var age := _pose_time - float(fire.time)
			if age >= 0.0 and age < 0.22:
				# Restore only the remaining muzzle pose. Its projectile already owns its launch port.
				actor.fire_at(fire.mode, fire.offset, age, fire.side)
	_sprite_poses.erase(id)
	return true

func _new_sprite(unit: Dictionary, pos: Vector2) -> Dictionary:
	if has_model(unit.id):
		# The frame that crosses the actor limit can still sample the outgoing model.
		var actor = entries[unit.id].actor
		var phase: float = actor.travel_phase(unit.pos != unit.prev) if _kind == "banshee" else actor.travel_phase()
		return {"pos":entries[unit.id].pos, "heading":actor.heading,
			"aim":actor.turret_heading if _kind == "cyclone" else actor.heading, "phase":phase}
	var heading := _initial_heading(unit.id, unit)
	return {"pos":pos, "heading":heading, "aim":heading, "phase":0.0}

func sync(game, view, dt: float, clock: float, alpha: float) -> void:
	_frame += 1
	# A restored actor is advanced by dt later in this sync; start its flash at the beginning of the frame.
	_pose_time = maxf(_pose_time, render_time(game.sim, alpha) - dt)
	super(game, view, dt, clock, alpha)
	_pose_time = render_time(game.sim, alpha)
	if not game.sim.catalog.has(_kind):
		return
	var now := render_time(game.sim, alpha)
	for id in _recent_fire.keys():
		if now - float(_recent_fire[id].time) >= 0.22:
			_recent_fire.erase(id)
	for key in _neutral_shots.keys():
		if now >= float(_neutral_shots[key]):
			_neutral_shots.erase(key)
	for id in _sprite_poses.keys():
		if _sprite_poses[id].get("frame", -1) != _frame:
			_sprite_poses.erase(id)

func _update_sprite(unit: Dictionary, game, pos: Vector2, diameter: float, dt: float, alpha: float) -> void:
	if not _sprite_poses.has(unit.id):
		_sprite_poses[unit.id] = _new_sprite(unit, pos)
	var pose: Dictionary = _sprite_poses[unit.id]
	var heading := _initial_heading(unit.id, unit)
	var bearing := _aim(unit, game, pos, alpha)
	var fire: Dictionary = _recent_fire.get(unit.id, {})
	if not fire.is_empty():
		bearing = fire.bearing
	if _kind == "banshee" and is_finite(bearing) and unit.prev == unit.pos:
		heading = bearing
	var previous_heading: float = pose.heading
	pose.heading = rotate_toward(previous_heading, heading, dt * (3.75 if _kind == "cyclone" else 6.5))
	pose.aim = rotate_toward(pose.aim, bearing if is_finite(bearing) else pose.heading, dt * 6.2)
	var traveling: bool = unit.pos != unit.prev
	var advance: float = dt * (5.0 if traveling else 3.125)
	if _kind == "cyclone":
		# The tracks also roll when the chassis pivots in place.
		advance = pos.distance_to(pose.pos) * 2.0 / diameter + absf(angle_difference(previous_heading, pose.heading)) * 0.56
	if dt > 0.0:
		pose.phase = fposmod(pose.phase + advance, 1.0)
	pose.pos = pos
	pose.frame = _frame

func _register(key: Array, data: Dictionary, source: Dictionary, side: int, origin: Vector2, direction: Vector2, sim) -> void:
	super(key, data, source, side, origin, direction, sim)
	if has_model(key[0]):
		return
	if not _sprite_poses.has(key[0]):
		_sprite_poses[key[0]] = _new_sprite(source, origin)
	var pose: Dictionary = _sprite_poses[key[0]]
	_bind_sprite_port(shots[key], pose, origin, _diameter(sim), source.pos != source.get("prev", source.pos))

func _bind_sprite_port(shot: Dictionary, pose: Dictionary, origin: Vector2, diameter: float, moving: bool) -> void:
	var bearing: float = pose.aim if _kind == "cyclone" else pose.heading
	# Both the texture and its port table use the same eight rendered bearings.
	var frame_heading := snappedf(bearing, TAU / Sprites.DIRECTIONS)
	shot.origin = origin + Sprites.muzzle_offset(_kind, pose.heading, bearing, shot.mode, shot.side, moving) * diameter
	shot.direction = Vector2.from_angle(frame_heading)

func _release_shot(id: int, shot: Dictionary, sim, now: float, diameter: float) -> void:
	super(id, shot, sim, now, diameter)
	var source: Dictionary = sim.by_id.get(id, {})
	if source.is_empty() or not sim.is_visible_to(0, source):
		return
	if not has_model(id) and _sprite_poses.has(id):
		var pose: Dictionary = _sprite_poses[id]
		_bind_sprite_port(shot, pose, pose.pos, diameter, source.pos != source.prev)
	if now - float(shot.release_time) < 0.22:
		var pos: Vector2 = source.get("pos", shot.origin)
		var offset: Vector2 = (Vector2(shot.goal) - pos) / diameter
		_recent_fire[id] = {"time":shot.release_time, "mode":shot.mode, "side":shot.side,
			"bearing":offset.angle(), "offset":offset}

func draw_fallback(canvas: CanvasItem, center: Vector2, diameter: float, unit: Dictionary, game, alpha: float) -> void:
	var pose: Dictionary = _sprite_poses.get(unit.id, {})
	if pose.is_empty():
		pose = _new_sprite(unit, unit.pos)
	var stamp := render_time(game.sim, alpha)
	var fire: Dictionary = _recent_fire.get(unit.id, {})
	var shot_age: float = stamp - float(fire.get("time", -INF))
	var opacity := 0.55 if _cloak_appearance(unit, game.sim) else 1.0
	Sprites.draw_unit(canvas, _kind, center, diameter, pose.heading, pose.aim, pose.phase,
			shot_age if shot_age >= 0.0 else INF, fire.get("side", 0), opacity, fire.get("mode", ""), unit.pos != unit.prev)

func _legal_target(data: Dictionary, source: Dictionary, before: Dictionary, sim) -> bool:
	var mode: String = data.get("mode", "")
	if not _weapons.has(mode):
		return false
	var target_id := int(data.get("target_id", source.get("attack_target_id", 0)))
	if target_id == 0:
		target_id = int(source.get("locked_target_id", 0))
	var target_layer := "air" if mode == "typhoon_air" else "ground"
	if target_id <= 0:
		return target_id < 0 and target_layer == "ground"
	var target: Dictionary = sim.by_id.get(target_id, before.get(target_id, {}))
	# The victim can already have died and been removed in this step. Its native
	# launch remains valid and _record_hit will require a matching native hit.
	return target.is_empty() or (target.team != source.team and sim.catalog.get(target.kind, {}).get("layer", "ground") == target_layer)

func event(data: Dictionary, before: Dictionary, game, clock: float) -> bool:
	if data.type == "point_defense_intercept":
		if data.get("projectile_kind") == _kind:
			_neutral_shots.erase(data.projectile_id)
		return super(data, before, game, clock)
	if data.type in ["death", "expired"]:
		if entries.has(data.id):
			_remove(data.id)
		_last_headings.erase(data.id)
		_sprite_poses.erase(data.id)
		_recent_fire.erase(data.id)
		next_sides.erase(data.id)
		return false
	if data.get("kind") != _kind:
		return false
	if data.type == "attack":
		var id := int(data.get("source_id", -1))
		var source: Dictionary = game.sim.by_id.get(id, before.get(id, {}))
		if source.get("kind") != _kind or not game._unit_visible(source, false) or not _legal_target(data, source, before, game.sim):
			return true # Suppress generic dots and instantaneous tracers from invalid or undetected sources.
		if game._hidden_team(int(data.team)):
			var key := [id, int(data.get("strike", 0)), float(data.time)]
			var native := _native_projectile(key, game.sim)
			if not native.is_empty():
				_neutral_shots[native.id] = native.impact_time
			return false
	return super(data, before, game, clock)

func show_native_projectile(projectile: Dictionary, _game) -> bool:
	# All identified launches already have a rendered projectile. A hidden
	# shooter's launch can only leave the anonymous dot recorded at launch.
	return _neutral_shots.has(projectile.get("id", -1))
