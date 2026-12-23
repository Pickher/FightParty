extends "res://scripts/visuals/tracked_projectile_layer.gd"
## Native strikes drive releases. Only a real summon can inherit the flying mesh.
const Lord = preload("res://scripts/visuals/brood_lord_actor.gd")
const Insect = preload("res://scripts/visuals/broodling_actor.gd")
const Throw = preload("res://scripts/visuals/brood_lord_flight.gd")
const Death = preload("res://scripts/visuals/broodling_death.gd")
const MODE := "broodling_strike"
const MAX_GROUND := 64
const MAX_DEATHS := 24
const FLOOR_Y := -100.0
class Payload:
	const IMPACT_DURATION := Throw.Burst.LIGHT_DURATION

var ground: Dictionary = {}
var deaths: Dictionary = {}
var _field: Node3D
var _frame_start := -INF
var _pending: Dictionary = {}
var _area: Rect2
var _visible_flight := false

func _init() -> void:
	super("brood_lord", MODE, "ground", Lord, Payload)
	_turn_to_target_at_rest = true

func load_model() -> void:
	model = load(Lord.MODEL_PATH) as PackedScene if ResourceLoader.exists(Lord.MODEL_PATH) else null

func reset() -> void:
	if is_instance_valid(_field):
		_field.hide()
		_field.queue_free()
		_field = null
	ground.clear()
	deaths.clear()
	_pending.clear()
	_visible_flight = false
	super()

func has_model(id: int) -> bool:
	return super(id) or ground.has(id)

func active() -> bool:
	return not entries.is_empty() or not ground.is_empty() or _visible_flight or not deaths.is_empty()

func owns_attack(data: Dictionary) -> bool:
	if data.get("kind") == "broodling":
		return ground.has(data.get("source_id"))
	return data.get("kind") == _kind and shots.has([data.source_id, data.get("strike", 0), data.time])

func observe(events: Array, before: Dictionary, game, clock: float) -> void:
	if model == null:
		return
	var sim = game.sim
	var step_end := float(sim.tick) / float(sim.rules.tick_rate)
	var lost := {}
	var burned := {}
	for data in events:
		match data.type:
			"attack":
				if data.kind == "broodling" and ground.has(data.source_id):
					ground[data.source_id].bite = data.time
				elif data.kind == _kind and event(data, before, game, clock):
					var key := [data.source_id, data.get("strike", 0), data.time]
					shots[key].prior = before.get(data.source_id, {}).get("skill_states", {}).get("ammo_reserve", {})
			"attack_hit":
				# Line and cone attacks both report their actual victims. Only
				# fire in this damage step can char a body, never a previous hit.
				if data.kind in ["hellbat", "hellbat_mech"] and data.get("amount", 1.0) > 0.0:
					burned[data.id] = true
				if ground.has(data.id):
					ground[data.id].hurt = data.get("time", step_end)
				if data.kind == _kind:
					event(data, before, game, clock)
			"point_defense_intercept":
				if data.projectile_kind == _kind:
					for shot in shots.values():
						if shot.projectile_id == data.projectile_id:
							# A short flight can be intercepted before its first rendered frame.
							shot.intercepted = true
							break
			"death", "expired", "structure_destroyed":
				lost[data.id] = true
				if data.type != "structure_destroyed":
					_note_death(data, burned.has(data.id), before, game, step_end)
					event(data, before, game, clock)
	if shots.is_empty():
		return
	var arrivals := {}
	for key in shots:
		var shot: Dictionary = shots[key]
		if shot.get("intercepted", false) or shot.get("lost", false) or shot.has("settled"):
			continue
		if shot.target_id < 0 and step_end + 0.000001 >= shot.impact_time:
			# Direct base damage has no attack_hit event.
			shot.hit = true
		if shot.hit:
			shot.settled = true
			if not arrivals.has(key[0]):
				arrivals[key[0]] = []
			arrivals[key[0]].append(shot)
		elif lost.has(shot.target_id):
			# Keep ownership of the native dot until the service retires it.
			shot.lost = true
	if arrivals.is_empty():
		return
	# The summon queue is flushed in impact order. New IDs are already in
	# units at step end, but are absent from by_id until the following step.
	for list in arrivals.values():
		list.sort_custom(func(a, b):
			return a.projectile_id < b.projectile_id if a.impact_time == b.impact_time else a.impact_time < b.impact_time)
	for unit in sim.units:
		if unit.kind != "broodling" or unit.get("born") != sim.tick:
			continue
		var list: Array = arrivals.get(unit.get("owner_id"), [])
		if not list.is_empty():
			var shot: Dictionary = list.pop_front()
			# hit_pos remains the projectile contact, not the offset spawn.
			# The same insect springs to the new unit as it opens.
			shot.child_id = unit.id

func _note_death(data: Dictionary, burned: bool, before: Dictionary, game, at: float) -> void:
	var id: int = data.id
	var entry: Dictionary = ground.get(id, {})
	# A summon can be born and killed between display frames. A spent
	# lifetime, however, removes the unit before the ID lookup is rebuilt.
	var unit: Dictionary = game.sim.by_id.get(id, before.get(id, {}))
	if entry.is_empty() and unit.get("kind") != "broodling":
		return
	if not unit.is_empty() and not game._unit_visible(unit):
		return
	var pos: Vector2 = data.get("pos", unit.get("pos", entry.get("last_pos")))
	if deaths.has(id) or not game._camera_rect().grow(1.0).has_point(pos):
		return
	var team: int = unit.get("team", entry.get("team"))
	var kind := Death.BURN if burned else Death.BURST
	if data.type == "expired":
		kind = Death.WITHER
	if deaths.size() >= MAX_DEATHS:
		_drop_death(deaths.keys().front())
	deaths[id] = {"kind":kind, "at":at, "node":null, "pos":pos, "team":team,
			"heading":entry.get("heading", 0.0 if team == 0 else PI)}

func _drop_death(id: int) -> void:
	var node: Death = deaths[id].node
	if node:
		node.hide()
		node.queue_free()
	deaths.erase(id)

func _update_deaths(opening: Dictionary, game) -> void:
	for id in deaths.keys():
		var end: Dictionary = deaths[id]
		var age := maxf(0.0, _presented_at - float(end.at))
		if not _area.has_point(end.pos) or game._hidden_team(end.team):
			_drop_death(id)
			continue
		if not end.node:
			var body: Insect = ground.get(id, {}).get("larva")
			if not body and opening.has(id):
				# A contact burst can outlast a summon. Stop the flight's
				# opening pose from writing to the dying mesh on later frames.
				var shot: Dictionary = opening[id]
				shot.transferred = true
				shot.flight.opened = true
				body = shot.flight.larva
				opening.erase(id)
			if not body:
				body = Insect.new()
				_field.add_child(body)
				body.setup()
				body.ground_pose(_cells(end.pos), end.heading, 0.0, INF, INF, INF)
			ground.erase(id)
			end.node = Death.new()
			_field.add_child(end.node)
			end.node.setup(body, _cells(end.pos), end.heading, end.kind, id)
		if age >= end.node.duration():
			_drop_death(id)
		else:
			end.node.sample(age)

func _sample_form(entry: Dictionary, unit: Dictionary, sim, _now: float) -> void:
	entry.height = 0.0
	# The base also samples sockets during event collection. Only update the
	# incubation clock on the interpolated frame, never ahead of a release.
	if not is_finite(_frame_start):
		return
	var actor: Lord = entry.actor
	var queued: Dictionary = _pending.get(unit.id, {})
	var side := int(next_sides.get(unit.id, {}).get(MODE, 0))
	var stock: Dictionary = unit.get("skill_states", {}).get("ammo_reserve", {})
	if not entry.has("restored"):
		var prior: Dictionary = queued.get("prior", stock)
		if not prior.is_empty():
			actor.restore_reserves(prior.ammo_count, queued.get("side", side), prior.next_ammo_at - _frame_start)
		entry.restored = true
	var until := float(sim.tick) / float(sim.rules.tick_rate) - _frame_start
	if unit.get("attack_phase") == "firing":
		var rate := maxf(0.001, float(unit.get("attack_rate", 1.0)))
		var last := until + float(unit.attack_phase_left) / rate
		if stock.get("ammo_count", 2) == 2:
			var gap := float(sim.catalog[_kind].attack_modes[0].attack_duration) * 0.5 / rate
			actor.prepare(side, last - gap)
			actor.prepare(1 - side, last)
		else:
			actor.prepare(side, last)
	elif queued.is_empty():
		actor.cancel_preparation()
		if stock.get("ammo_count") == 0 and (unit.get("locked_target_id", 0) != 0 or unit.get("engage_id", 0) != 0):
			actor.prepare(side, float(stock.next_ammo_at) - _frame_start)
	if not queued.is_empty():
		actor.prepare(queued.side, float(queued.release_time) - _frame_start)

func sync(game, view, dt: float, clock: float, alpha: float) -> void:
	if model == null or not game.sim.catalog.has(_kind):
		return
	_area = game._camera_rect().grow(1.0)
	var now := render_time(game.sim, alpha)
	_frame_start = _presented_at if is_finite(_presented_at) else now
	var elapsed := maxf(0.0, now - _frame_start)
	if game.sim.get("finished") == true:
		elapsed = dt
	if not _field:
		_field = Node3D.new()
		scene.add_child(_field)
	var origin: Vector2 = view.point(Vector2.ZERO)
	_field.position = Vector3(origin.x, FLOOR_Y, origin.y)
	_field.scale = Vector3.ONE * view.pixels(1.0)
	_pending.clear()
	for key in shots:
		if not shots[key].released and not _pending.has(key[0]):
			_pending[key[0]] = shots[key]
	super(game, view, elapsed, clock, alpha)
	_frame_start = -INF
	_pending.clear()
	_update_insects(game, alpha, elapsed)

static func _cells(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)

func _release_shot(id: int, shot: Dictionary, sim, now: float, diameter: float) -> void:
	# Defer allocating an off-camera skeleton until its path enters the view.
	if not entries.has(id) and not _area.intersects(Rect2(shot.origin, Vector2.ZERO).expand(shot.goal).grow(1.5)):
		return
	_start_flight(id, shot, sim, now, diameter)

func _start_flight(id: int, shot: Dictionary, sim, now: float, diameter: float) -> void:
	var flight := Throw.new()
	_field.add_child(flight)
	shot.flight = flight
	var goal := _goal(shot, sim, now)
	var start := Transform3D(Basis(Vector3.UP, PI * 0.5 - shot.direction.angle()), _cells(shot.origin))
	start.origin.y = Lord.HEIGHT * diameter
	if id >= 0 and entries.has(id) and not entries[id].dead:
		var entry: Dictionary = entries[id]
		var actor: Lord = entry.actor
		if actor.fire_at(shot.mode, (goal - entry.pos) / diameter, now - shot.release_time, shot.side, flight):
			start = actor.launch_pose(shot.side)
			start.origin = _cells(entry.pos) + start.origin * diameter
	flight.launch(start, _cells(goal), shot.impact_time - shot.release_time, shot.side)

func _forget(key: Array, shot: Dictionary) -> void:
	if shot.has("flight"):
		shot.flight.hide()
		shot.flight.queue_free()
	super(key, shot)

func _update_insects(game, alpha: float, dt: float) -> void:
	var now := _presented_at
	var opening := {}
	_visible_flight = false
	for key in shots.keys():
		var shot: Dictionary = shots[key]
		if not shot.released:
			continue
		if shot.get("intercepted", false):
			_forget(key, shot)
			continue
		if shot.get("lost", false):
			if shot.has("flight"):
				shot.flight.invalidate()
			continue
		var goal := _goal(shot, game.sim, now)
		var path := Rect2(shot.origin, Vector2.ZERO).expand(goal)
		if not _area.intersects(path.grow(1.5)):
			# Keep ownership of the actual transferred larva, but suspend the
			# trajectory and particles until the path enters the camera again.
			if shot.has("flight"):
				shot.flight.hide()
			continue
		if not shot.has("flight"):
			# The camera arrived after release. Do not spend another reserve.
			_start_flight(-1, shot, game.sim, now, _diameter(game.sim))
		var flight: Throw = shot.flight
		flight.show()
		_visible_flight = true
		var age := now - float(shot.release_time)
		# The shared overhead viewport separates ground and air by 100 pixels.
		flight.position.y = -FLOOR_Y / _field.scale.y * (1.0 - clampf(age / flight.duration, 0.0, 1.0))
		flight.sample(age, _cells(goal), shot.hit)
		if shot.has("child_id"):
			if not shot.get("transferred", false):
				opening[shot.child_id] = shot
		elif flight.landed:
			# A hit at the summon cap only leaves an impact burst.
			flight.larva.hide()
	_update_deaths(opening, game)
	var retained := {}
	var rate := float(game.sim.rules.tick_rate)
	var step_end := float(game.sim.tick) / rate
	for unit in Candidates.units(game):
		if unit.kind != "broodling" or not game._unit_visible(unit):
			continue
		var pos: Vector2 = unit.prev.lerp(unit.pos, alpha)
		if not _area.has_point(pos) or retained.size() >= MAX_GROUND:
			continue
		var id: int = unit.id
		retained[id] = true
		if not ground.has(id):
			ground[id] = {"pos":pos, "team":unit.team, "distance":0.0, "heading":_initial_heading(id, unit), "bite":-INF, "hurt":-INF}
		var entry: Dictionary = ground[id]
		entry.last_pos = unit.pos
		if not entry.has("larva"):
			if opening.has(id):
				var shot: Dictionary = opening[id]
				var flight: Throw = shot.flight
				if flight.landed and not pos.is_equal_approx(shot.hit_pos):
					entry.heading = pos.angle_to_point(shot.hit_pos)
				if not flight.opened:
					flight.open_at(_cells(pos), now - float(shot.impact_time))
					continue
				shot.transferred = true
				entry.larva = flight.larva
				entry.larva.reparent(_field, false)
			else:
				entry.larva = Insect.new()
				_field.add_child(entry.larva)
				entry.larva.setup()
		var motion: Vector2 = pos - entry.pos
		entry.distance += motion.length()
		entry.pos = pos
		var aim := motion.angle() if motion.length_squared() > 0.000001 else _aim(unit, game, pos, alpha)
		if is_finite(aim):
			entry.heading = rotate_toward(entry.heading, aim, 18.0 * dt)
		var remaining := float(unit.get("expires_tick", INF)) / rate - now
		var bite_age: float = now - entry.bite
		if unit.get("attack_phase") == "firing" and unit.get("attack_rate", 1.0) > 0:
			# Open in anticipation, close on the real contact event.
			bite_age = now - step_end - float(unit.attack_phase_left) / float(unit.get("attack_rate", 1.0))
		entry.larva.ground_pose(_cells(pos), entry.heading, entry.distance, bite_age, now - entry.hurt, remaining)
	for id in ground.keys():
		if not retained.has(id):
			if ground[id].has("larva"):
				ground[id].larva.hide()
				ground[id].larva.queue_free()
			ground.erase(id)
	for id in opening:
		if not retained.has(id) and opening[id].flight.landed:
			opening[id].flight.larva.hide()
