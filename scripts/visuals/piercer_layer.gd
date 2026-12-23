extends RefCounted
## Reads deployment and native line waves. A wave can cross the camera after
## its launcher has died, left the view, or started to emerge.
const Actor = preload("res://scripts/visuals/piercer_actor.gd")
const Wave = preload("res://scripts/visuals/piercer_wave.gd")
const KIND := "piercer"
const MAX_LIVE := 32
const FLOOR_Y := -100.0

var scene: Node3D
var entries := {}
var shots := {}
var _partial := {}
var _origins := {}
var _time := -INF

func reset() -> void:
	for entry in entries.values():
		_retire(entry.actor)
	for shot in shots.values():
		_retire(shot.node)
	entries.clear()
	shots.clear()
	_partial.clear()
	_origins.clear()
	_time = -INF

static func _retire(node: Node3D) -> void:
	if node:
		node.hide()
		node.queue_free()

func active() -> bool:
	return not entries.is_empty() or not _origins.is_empty()

func has_model(id: int) -> bool:
	return entries.has(id) and not entries[id].dead

# Each native wave emits a 2D segment every tick, including the tick it ends.
# Suppress only segments with a corresponding rendered spike trail.
func owns_segment(effect: Dictionary) -> bool:
	return effect.get("type") == "line_attack" and effect.get("kind") == KIND and effect.get("effect") == "spike" \
			and _origins.get(effect.get("source")) == effect.team

func _depth(unit: Dictionary, sim, tick: float) -> float:
	var state: String = unit.get("siege_state", "mobile")
	if state == "deployed":
		return 1.0
	if state not in ["deploying", "packing"]:
		return 0.0
	var config: Dictionary = sim.catalog[KIND].skills.deployment
	var seconds: float = config.deploy_seconds if state == "deploying" else config.pack_seconds
	var duration := maxi(1, ceili(seconds * sim.rules.tick_rate))
	var left := clampf((float(unit.siege_until_tick) - tick) / duration, 0.0, 1.0)
	return 1.0 - left if state == "deploying" else left * float(_partial.get(unit.id, 1.0))

func observe(events: Array, before: Dictionary, game) -> void:
	var sim = game.sim
	if not sim.catalog.has(KIND):
		return
	var rate := float(sim.rules.tick_rate)
	# An aborted dig starts returning from its actual depth, even between frames.
	for id in before:
		var old: Dictionary = before[id]
		if old.kind != KIND:
			continue
		var current: Dictionary = sim.by_id.get(id, {})
		if current.get("siege_state") != "packing":
			_partial.erase(id)
		elif old.get("siege_state") == "deploying":
			_partial[id] = _depth(old, sim, sim.tick)
	for event in events:
		if event.type != "death":
			continue
		_partial.erase(event.id)
		if not has_model(event.id) or not before.has(event.id):
			continue
		var entry: Dictionary = entries[event.id]
		entry.dead = true
		entry.died = (sim.tick - 1.0) / rate
		entry.pos = event.pos
	# Copy geometry only. The simulation retires the wave before the dust settles.
	var waves = sim.get("attack_waves")
	if waves == null:
		return
	for wave in waves:
		if wave.kind != KIND or wave.effect != "spike" or game._hidden_team(wave.team):
			continue
		var key := Vector3i(wave.source_id, wave.born, wave.strike)
		if shots.has(key):
			continue
		var start: float = (wave.born - 1.0) / rate + float(wave.get("launch_offset", 0.0))
		shots[key] = {"node":null, "start":start, "origin":wave.origin, "team":wave.team,
				"direction":wave.direction, "length":wave.length, "speed":wave.speed, "width":wave.half_width}

static func _place(node: Node3D, view, pos: Vector2) -> void:
	var p: Vector2 = view.point(pos)
	node.position = Vector3(p.x, FLOOR_Y, p.y)
	node.scale = Vector3.ONE * view.pixels(1.0)

func _waves(view, game, area: Rect2) -> void:
	_origins.clear()
	for key in shots.keys():
		var shot: Dictionary = shots[key]
		var age: float = _time - shot.start
		if age >= shot.length / shot.speed + Wave.LINGER or game._hidden_team(shot.team):
			_retire(shot.node)
			shots.erase(key)
			continue
		var end: Vector2 = shot.origin + shot.direction * shot.length
		if not area.intersects(Rect2(shot.origin, Vector2.ZERO).expand(end).grow(shot.width + 1.0)):
			_retire(shot.node)
			shot.node = null
			continue
		if not shot.node:
			shot.node = Wave.new()
			scene.add_child(shot.node)
			shot.node.setup(shot.length, shot.speed, shot.width, key.x + key.y)
			shot.node.rotation.y = -shot.direction.angle()
		_place(shot.node, view, shot.origin)
		shot.node.sample(age)
		_origins[shot.origin] = shot.team
		if has_model(key.x) and age < 0.55:
			entries[key.x].fire = shot.start
			entries[key.x].heading = shot.direction.angle()

func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	if units.is_empty() and entries.is_empty() and shots.is_empty():
		return
	var sim = game.sim
	var rate := float(sim.rules.tick_rate)
	var tick := maxf(0.0, float(sim.tick) - 1.0 + alpha)
	var now := tick / rate
	if sim.get("finished") == true:
		now = maxf(now, _time + dt)
	_time = now
	var area: Rect2 = game._camera_rect().grow(1.5)
	var retained := {}
	for unit in units:
		var pos: Vector2 = unit.prev.lerp(unit.pos, alpha)
		if not area.has_point(pos) or not game._unit_visible(unit) or retained.size() >= MAX_LIVE:
			continue
		var id: int = unit.id
		retained[id] = true
		var motion: Vector2 = unit.pos - unit.prev
		var walking := motion.length_squared() > 0.000001
		var facing := motion.angle() if walking else (0.0 if unit.team == 0 else PI)
		if not entries.has(id):
			var actor := Actor.new()
			scene.add_child(actor)
			actor.setup(id)
			entries[id] = {"actor":actor, "team":unit.team, "pos":pos, "heading":facing,
					"distance":0.0, "dead":false, "fire":-INF, "moving":0.0}
		var entry: Dictionary = entries[id]
		entry.distance += pos.distance_to(entry.pos)
		entry.pos = pos
		entry.moving = move_toward(entry.moving, 1.0 if walking else 0.0, dt * 10.0)
		entry.depth = _depth(unit, sim, tick)
		entry.emerging = unit.get("siege_state") == "packing"
		if walking:
			entry.heading = rotate_toward(entry.heading, facing, dt * 12.0)
		if unit.get("attack_phase") == "firing":
			var target: Dictionary = sim.by_id.get(unit.get("attack_target_id", 0), {})
			if not target.is_empty() and game._unit_visible(target):
				entry.heading = rotate_toward(entry.heading, pos.angle_to_point(target.pos), dt * 16.0)
			entry.fire = float(sim.tick) / rate + float(unit.attack_phase_left) / maxf(0.001, unit.get("attack_rate", 1.0))
		elif entry.fire > _time:
			entry.fire = -INF
	_waves(view, game, area)
	for id in entries.keys():
		var entry: Dictionary = entries[id]
		var age: float = _time - entry.died if entry.dead else INF
		var show_death: bool = age < Actor.DEATH_TIME and area.has_point(entry.pos) and not game._hidden_team(entry.team)
		if not retained.has(id) and not show_death:
			_retire(entry.actor)
			entries.erase(id)
			continue
		_place(entry.actor, view, entry.pos)
		entry.actor.sample(_time, entry.heading, entry.distance, entry.moving, entry.depth,
				_time - entry.fire, age, entry.emerging)
