extends RefCounted
## Swarm rigs share a cell-space stage. Visual contacts follow native events,
## including the ones delivered between two rendered frames.
const Zergling = preload("res://scripts/visuals/zergling_actor.gd")
const Baneling = preload("res://scripts/visuals/baneling_actor.gd")
const Mutalisk = preload("res://scripts/visuals/mutalisk_actor.gd")
const Roach = preload("res://scripts/visuals/roach_actor.gd")
const Hydralisk = preload("res://scripts/visuals/hydralisk_actor.gd")
const SpineShot = preload("res://scripts/visuals/spine_shot.gd")
const Soil = preload("res://scripts/visuals/roach_soil.gd")
const FX = preload("res://scripts/visuals/swarm_effect.gd")
const Flight = preload("res://scripts/skills/services/projectile_service.gd")
const KINDS := ["zergling", "baneling", "mutalisk", "roach", "hydralisk"]
const ACTORS := {"zergling": Zergling, "baneling": Baneling, "mutalisk": Mutalisk,
		"roach": Roach, "hydralisk": Hydralisk}
const SHOT_MODES := {"mutalisk": "glaive_wurm", "roach": "acid_spit", "hydralisk": "needle_spines"}
# Kinds without a cap keep their 3D rig while visible, including burrow transitions.
const MAX_LIVE := {"zergling": 48, "baneling": 24, "mutalisk": 24, "hydralisk": 32}
const BURROW_SECONDS := Roach.BURROW_TIME
const MAX_DYING := 24
const MAX_SHOTS := 48
const MAX_BURSTS := 32
# The outer cell of the camera buffer can prepare uncapped rigs. This budget
# applies only to speculative builds. A visible Roach always gets a rig.
const PREPARE_PER_FRAME := 2
const FLOOR_Y := -100.0

var scene: Node3D
var entries := {}
var shots := {}
var bursts := []
var _claimed := {}
var _field: Node3D
var _time := -INF
var _live := {}
var _dying := []
var _culled_headings := {}
var _heading_tick := -1
var _rendering := false

func reset() -> void:
	_retire(_field)
	_field = null
	entries.clear()
	shots.clear()
	bursts.clear()
	_claimed.clear()
	_live.clear()
	_dying.clear()
	_culled_headings.clear()
	_heading_tick = -1
	_rendering = false
	_time = -INF

static func _retire(node: Node3D) -> void:
	if is_instance_valid(node):
		node.hide()
		node.queue_free()

func active() -> bool:
	return _rendering

func has_model(id: int) -> bool:
	return entries.has(id) and entries[id].death_time == INF and entries[id].actor.visible

func owns_projectile(projectile: Dictionary) -> bool:
	return projectile.kind in SHOT_MODES and shots.has(projectile.id) and shots[projectile.id].kind == projectile.kind

func owns_effect(event: Dictionary) -> bool:
	return event.get("kind") in KINDS and _claimed.has(event)

func _stage() -> Node3D:
	if not _field:
		_field = Node3D.new()
		scene.add_child(_field)
	return _field

static func _cells(p: Vector2, height: float = 0.0) -> Vector3:
	return Vector3(p.x, height, p.y)

func _ensure(unit: Dictionary, pos: Vector2) -> Dictionary:
	var id: int = unit.id
	if entries.has(id):
		return entries[id]
	var kind: String = unit.kind
	var count := int(_live.get(kind, 0))
	if MAX_LIVE.has(kind) and count >= MAX_LIVE[kind]:
		return {}
	var actor = ACTORS[kind].new()
	_stage().add_child(actor)
	actor.setup(id)
	var motion: Vector2 = unit.pos - unit.get("prev", unit.pos)
	var heading := 0.0 if unit.team == 0 else PI
	if motion.length_squared() > 0.000001:
		heading = motion.angle()
	elif kind == "roach" and _underground(unit):
		heading = _culled_headings.get(id, heading)
	entries[id] = {"actor":actor, "kind":kind, "team":unit.team, "pos":pos, "heading":heading,
			"moving":0.0, "distance":0.0, "turn":0.0, "side":0, "attack_time":-INF,
			"attack_goal":pos, "death_time":INF, "burn":false}
	if kind == "roach" or kind == "hydralisk":
		entries[id].burrow = 1.0 if kind == "roach" and unit.get("burrowed", false) else 0.0
		entries[id].soil = null
		entries[id].elevation = 0.0
	_live[kind] = count + 1
	return entries[id]

func _remove(id: int) -> void:
	var entry: Dictionary = entries[id]
	if is_finite(entry.death_time):
		_dying.erase(id)
	else:
		_live[entry.kind] -= 1
	_retire(entry.get("soil"))
	_retire(entry.actor)
	entries.erase(id)

func _burst(kind: String, pos: Vector2, team: int, radius: float, at: float, seed_value: int) -> void:
	if bursts.size() >= MAX_BURSTS:
		_retire(bursts.pop_front().node)
	bursts.append({"kind":kind, "team":team, "pos":pos, "radius":radius, "start":at,
			"seed":seed_value, "node":null})

# One bite in each four-strike sequence. Stagger the slot by ID and
# sequence so a pack does not all lunge at once. This uses no game RNG.
static func _attack_variant(id: int, serial: int) -> int:
	var index := maxi(0, serial-1)
	var group := index >> 2
	var slot := index & 3
	var bite := 1 + (hash(id + group*173) & 1)
	if slot == bite:
		return 2 + ((id+group) & 1)
	return (index - group - int(slot > bite)) & 1


func _death(event: Dictionary, before: Dictionary, game, at: float, burned: bool) -> void:
	var id: int = event.id
	var old: Dictionary = before.get(id, game.sim.by_id.get(id, {}))
	if old.get("kind") not in KINDS or not game._unit_visible(old):
		return
	var entry := _ensure(old, event.pos)
	if entry.is_empty() or is_finite(entry.death_time):
		return
	entry.actor.show()
	if _dying.size() >= MAX_DYING:
		_remove(_dying.front())
	_dying.append(id)
	_live[entry.kind] -= 1
	entry.death_time = at
	entry.pos = event.pos
	match entry.kind:
		"zergling":
			entry.burn = burned
			if not burned:
				_burst(entry.kind, event.pos, entry.team, .58, at, id)
		"mutalisk":
			_burst("mutalisk_air", event.pos, entry.team, .71, at, id)
			_burst(entry.kind, event.pos, entry.team, .40, at + Mutalisk.FALL_TIME, id)
		"roach":
			_burst(entry.kind, event.pos, entry.team, .70, at, id)
		"hydralisk":
			_burst(entry.kind, event.pos, entry.team, .58, at + Hydralisk.IMPACT_TIME, id)
		"baneling":
			# The acid is a separate area_impact, delayed one tick on an external kill.
			entry.attack_time = at if game.sim.self_destruct.has(id) else -INF

func observe(events: Array, before: Dictionary, game) -> void:
	_claimed.clear()
	_update_culled_headings(game)
	var sim = game.sim
	var end := float(sim.tick) / float(sim.rules.tick_rate)
	var area: Rect2 = game._camera_rect().grow(1.5)
	var native = null
	var lost := {}
	var fire_hits := {}
	var contact := {}
	var air_positions := []
	for event in events:
		match event.type:
			"attack":
				if (event.kind != "zergling" and event.kind not in SHOT_MODES) or game._hidden_team(event.team):
					continue
				var source: Dictionary = sim.by_id.get(event.source_id, before.get(event.source_id, {}))
				if source.is_empty() or not game._unit_visible(source):
					continue
				if area.has_point(event.from):
					var entry := _ensure(source, event.from)
					if not entry.is_empty():
						entry.attack_time = event.time
						entry.attack_goal = event.to
						if event.kind == "zergling":
							entry.side = _attack_variant(event.source_id, source.get("attack_serial", 1))
							_claimed[event] = true
				if event.kind in SHOT_MODES and event.mode == SHOT_MODES[event.kind] and shots.size() < MAX_SHOTS:
					if native == null:
						native = {}
						for p in sim.projectiles:
							if p.kind in SHOT_MODES:
								native[p.id] = p
					_launch(event, native.get(event.projectile_id, {}), sim, before)
					_claimed[event] = true
			"attack_hit":
				# Damage is applied together. Only a positive flame hit in
				# this same batch can char a zergling, as with broodlings.
				if event.kind in ["hellbat", "hellbat_mech"] and event.get("amount", 0.0) > 0.0:
					fire_hits[event.id] = true
				# chain_attack emits zero, one or two consecutive hops after
				# each hit. A new contact always ends the previous group.
				contact = _hit(event, sim) if event.kind in SHOT_MODES else {}
			"chain":
				if contact.get("kind") != "mutalisk" or event.kind != "mutalisk" or event.team != contact.team:
					continue
				# chain carries coordinates only, sampled BEFORE movement.
				if air_positions.is_empty():
					air_positions = [{}, {}]
					for unit in sim.by_id.values():
						if sim.catalog.get(unit.kind, {}).get("layer") == "air":
							air_positions[unit.team][unit.prev] = true
				_bounce(contact, event.to, air_positions[1-event.team].has(event.to))
				_claimed[event] = true
			"point_defense_intercept":
				if event.projectile_kind in SHOT_MODES and shots.has(event.projectile_id):
					_drop_shot(event.projectile_id)
			"area_impact":
				if event.kind == "baneling" and not game._hidden_team(event.team) and area.has_point(event.to):
					_burst(event.kind, event.to, event.team, event.radius, end, hash([event.to, sim.tick]))
					_claimed[event] = true
			"death", "expired", "structure_destroyed":
				lost[event.id] = true
				if event.type == "death" and area.has_point(event.pos):
					_death(event, before, game, end, fire_hits.has(event.id))
	for shot in shots.values():
		if not shot.hit:
			if lost.has(shot.target_id):
				shot.lost = true
			elif shot.target_id < 0 and end + .000001 >= shot.impact_time:
				# The base takes native damage without an attack_hit event.
				shot.hit = true

func _launch(event: Dictionary, native: Dictionary, sim, before: Dictionary) -> void:
	var start: float = event.time
	var pos: Vector2 = event.from
	var due := start
	if not native.is_empty():
		start = native.launch_time
		due = native.impact_time
	elif event.projectile:
		# A short flight can already have left the native list in the launch tick.
		for mode in sim.catalog[event.kind].attack_modes:
			if mode.id == event.mode:
				due += Flight.flight_seconds(mode.delivery, pos.distance_to(event.to))
				break
	var aerial: bool = event.kind == "mutalisk"
	var origin := _cells(pos, Mutalisk.AIR_HEIGHT if aerial else .27)
	var target: Dictionary = sim.by_id.get(event.target_id, before.get(event.target_id, {}))
	var stats: Dictionary = sim.catalog.get(target.get("kind"), {})
	var air: bool = stats.get("layer") == "air"
	if has_model(event.source_id):
		var entry: Dictionary = entries[event.source_id]
		# Sample the release socket at its exact clock, even if the next display
		# frame is already in recoil or if the source dies in the same step.
		var heading := pos.angle_to_point(event.to)
		if aerial:
			entry.actor.sample(start, heading, entry.distance, entry.moving, 0.0, INF, entry.turn)
		else:
			# Both ground weapons brace before firing. Clear residual banking
			# from the approach so the release and its first frame agree.
			entry.heading = heading
			entry.turn = 0.0
			entry.moving = 0.0
			entry.elevation = 1.0 if air else 0.0
			entry.actor.sample(start, heading, entry.distance, 0.0, 0.0, INF,
					0.0, entry.burrow, entry.elevation)
		origin = _cells(pos) + entry.actor.muzzle()
	shots[event.projectile_id] = {"source_id":event.source_id, "target_id":event.target_id,
			"team":event.team, "start":start, "impact_time":due, "origin":origin, "goal":event.to,
			"kind":event.kind, "from_air":aerial, "to_air":air, "node":null, "native":native,
			"radius":float(stats.get("collision_radius", 0.0)),
			"hit":false, "lost":false, "chain":[]}

func _hit(event: Dictionary, sim) -> Dictionary:
	for shot in shots.values():
		if shot.hit or shot.lost or shot.kind != event.kind or event.source_id != shot.source_id or event.id != shot.target_id:
			continue
		if absf(event.time - shot.impact_time) > .00001:
			continue
		shot.hit = true
		shot.goal = shot.native.get("goal", shot.goal)
		if shot.native.is_empty() and sim.by_id.has(event.id):
			var target: Dictionary = sim.by_id[event.id]
			var alpha := clampf(event.time * sim.rules.tick_rate - sim.tick + 1, 0, 1)
			shot.goal = target.prev.lerp(target.pos, alpha)
		return shot
	return {}

static func _destination(leg: Dictionary) -> Vector3:
	if leg.kind == "mutalisk":
		return _cells(leg.goal, 1.1 if leg.to_air else .22)
	# Show the splash on the near surface, not inside the target mesh.
	# Preserve the native goal and flight clock, even at contact range.
	var origin: Vector2 = Vector2(leg.origin.x, leg.origin.z)
	var reach := minf(leg.radius * .65, origin.distance_to(leg.goal) * .4)
	var point: Vector2 = leg.goal.move_toward(origin, reach)
	return _cells(point, 1.2 if leg.to_air else .32 + .25 * leg.radius)

func _bounce(shot: Dictionary, goal: Vector2, air: bool) -> void:
	var last: Dictionary = shot if shot.chain.is_empty() else shot.chain.back()
	var duration := clampf(last.goal.distance_to(goal) / 23.0, .06, .115)
	shot.chain.append({"kind":shot.kind, "start":last.impact_time, "impact_time":last.impact_time + duration,
			"origin":_destination(last), "goal":goal, "from_air":last.to_air, "to_air":air, "node":null})

func _drop_shot(id: int) -> void:
	var shot: Dictionary = shots[id]
	_retire(shot.node)
	for hop in shot.chain:
		_retire(hop.node)
	shots.erase(id)

func _leg(leg: Dictionary, area: Rect2, id: int, hop: int, hit: bool) -> bool:
	var age: float = _time - leg.start
	if age < 0.0:
		return true
	var span := maxf(.00001, leg.impact_time - leg.start)
	var start: Vector3 = leg.origin
	var path := Rect2(Vector2(start.x, start.z), Vector2.ZERO).expand(leg.goal).grow(.4)
	if not area.intersects(path):
		_retire(leg.node)
		leg.node = null
		return age < span
	# Re-project both ends when zoom changes. The FX interpolates between
	# its own position and the target, including the viewport's air offset.
	var goal := _destination(leg)
	if leg.from_air:
		start.y -= FLOOR_Y / _field.scale.y
	if leg.to_air:
		goal.y -= FLOOR_Y / _field.scale.y
	var effect = leg.node
	if not effect:
		if leg.kind == "mutalisk":
			effect = FX.new()
			_field.add_child(effect)
			effect.setup_glaive(start, goal, span, hop, id)
		else:
			effect = SpineShot.new()
			_field.add_child(effect)
			effect.setup_shot(leg.kind, start, goal, span, id)
		leg.node = effect
	effect.position = start
	effect.sample(age, goal, hit)
	_rendering = true
	return age < effect.duration()

func _flights(game, area: Rect2) -> void:
	var sim = game.sim
	for id in shots.keys():
		var shot: Dictionary = shots[id]
		if game._hidden_team(shot.team) or (not shot.hit and _time >= shot.impact_time):
			_drop_shot(id)
			continue
		if shot.lost:
			# The service may retain its dot until delivery. Keep ownership
			# but cancel the visual immediately and never play a contact.
			_retire(shot.node)
			shot.node = null
			continue
		if not shot.hit and not shot.native.is_empty():
			shot.goal = shot.native.goal
			if sim.by_id.has(shot.target_id):
				var target: Dictionary = sim.by_id[shot.target_id]
				var alpha := clampf(_time * sim.rules.tick_rate - sim.tick + 1, 0, 1)
				shot.goal = target.prev.lerp(shot.goal, alpha)
		var visible := _leg(shot, area, id, 0, shot.hit)
		for i in shot.chain.size():
			visible = _leg(shot.chain[i], area, id, i + 1, true) or visible
		if not visible:
			_drop_shot(id)

func _explosions(game, area: Rect2) -> void:
	for i in range(bursts.size() - 1, -1, -1):
		var burst: Dictionary = bursts[i]
		var age: float = _time - burst.start
		if game._hidden_team(burst.team) or not area.has_point(burst.pos):
			_retire(burst.node)
			bursts.remove_at(i)
			continue
		if age < 0:
			continue
		if not burst.node:
			burst.node = FX.new()
			_field.add_child(burst.node)
			burst.node.setup_burst(burst.kind, _cells(burst.pos), burst.radius, burst.seed)
		if age >= burst.node.duration():
			_retire(burst.node)
			bursts.remove_at(i)
		else:
			if burst.kind == "mutalisk_air":
				burst.node.position.y = Mutalisk.AIR_HEIGHT - FLOOR_Y/_field.scale.y
			burst.node.sample(age)
			_rendering = true

static func _target(unit: Dictionary, game, firing: bool) -> Dictionary:
	var id: int = unit.get("attack_target_id", 0) if firing else 0
	if not id:
		id = unit.get("locked_target_id", 0)
	if not id:
		id = unit.get("engage_id", 0)
	if id < 0 and firing:
		var base: Vector2 = game.sim.base_pos(1 - unit.team)
		return {"pos":base, "prev":base}
	var target: Dictionary = game.sim.by_id.get(id, {})
	if target.is_empty() or target.team == unit.team or target.get("hp", 1.0) <= 0.0 or not game._unit_visible(target):
		return {}
	return target

static func _underground(unit: Dictionary) -> bool:
	return unit.get("burrowed", false) or unit.get("burrow_phase", "surface") != "surface"

# Resume the native pose even if the actor was culled or detection was lost.
func _burrow(entry: Dictionary, unit: Dictionary, tick: float, dt: float, crawling: bool) -> void:
	var phase: String = unit.get("burrow_phase", "")
	var emerging := phase == "emerging"
	match phase:
		"digging", "emerging":
			var duration := maxi(1, int(unit.burrow_duration_ticks))
			var remaining := clampf((float(unit.burrow_until_tick) - tick) / duration, 0.0, 1.0)
			entry.burrow = remaining if emerging else 1.0 - remaining
		"buried":
			entry.burrow = 1.0
		"surface":
			entry.burrow = 0.0
		_:
			# Legacy display snapshots carry only the end pose.
			emerging = not unit.get("burrowed", false)
			entry.burrow = move_toward(entry.burrow, 0.0 if emerging else 1.0, dt / BURROW_SECONDS)
	if entry.burrow <= 0.0:
		if entry.soil:
			_retire(entry.soil)
			entry.soil = null
		return
	if not entry.soil:
		entry.soil = Soil.new()
		_field.add_child(entry.soil)
		entry.soil.setup(unit.id)
	var position := _cells(entry.pos)
	if entry.soil.position != position:
		entry.soil.position = position
	entry.soil.sample(_time, entry.heading, entry.burrow, emerging, crawling, _field.scale.x)

func _move(entry: Dictionary, unit: Dictionary, pos: Vector2, game, dt: float, alpha: float) -> void:
	var motion: Vector2 = unit.pos - unit.prev
	var walking := motion.length_squared() > .000001
	var travel := pos.distance_to(entry.pos)
	entry.pos = pos
	if unit.kind == "baneling":
		var curl := move_toward(entry.moving, 1.0 if walking else 0.0, dt/.24)
		entry.distance = Baneling.advance(entry.distance, travel, entry.moving, curl)
		entry.moving = curl
	else:
		entry.distance += travel
		entry.moving = move_toward(entry.moving, 1.0 if walking else 0.0, dt * 12.0)
	# Only travel can steer a buried Roach. Keep the last heading through
	# emergence and its first surface pose before resuming target tracking.
	if unit.kind == "roach" and (entry.burrow > 0.0 or _underground(unit)):
		var crawling: bool = walking and unit.get("burrowed", false)
		if crawling:
			entry.heading = rotate_toward(entry.heading, motion.angle(), dt * 16.0)
		entry.turn = 0.0
		_burrow(entry, unit, float(game.sim.tick) - 1.0 + alpha, dt, crawling)
		entry.actor.sample(_time, entry.heading, entry.distance, entry.moving, INF, INF, 0.0, entry.burrow)
		return
	var facing: float = motion.angle() if walking else entry.heading
	var firing: bool = unit.get("attack_phase") == "firing" and unit.get("attack_rate", 1.0) > 0
	var age: float = _time - entry.attack_time
	var target := _target(unit, game, firing)
	var aim: Vector2 = pos if target.is_empty() else target.prev.lerp(target.pos, alpha)
	if unit.kind == "baneling":
		# Zero-offset contact: inflate while closing the last fraction of a
		# cell. Pressure alone can never trigger a burst or fracture the hull.
		if not target.is_empty():
			var catalog: Dictionary = game.sim.catalog
			var reach: float = catalog.baneling.collision_radius + catalog.get(target.get("kind"), {}).get("collision_radius", 0.0)
			age = -maxf(.001, (pos.distance_to(aim) - reach) / float(catalog.baneling.speed))
	elif firing:
		var step_end := float(game.sim.tick) / float(game.sim.rules.tick_rate)
		age = _time - step_end - float(unit.attack_phase_left) / float(unit.get("attack_rate", 1.0))
		if unit.kind == "zergling":
			entry.side = _attack_variant(unit.id, unit.get("attack_serial", 1))
	elif age < .10:
		aim = entry.attack_goal
	var attacking := firing or (age > -.20 and age < .10)
	if (attacking or not walking) and pos.distance_squared_to(aim) > .000001:
		facing = pos.angle_to_point(aim)
	var difference := angle_difference(entry.heading, facing)
	entry.turn = move_toward(entry.turn, clampf(difference * 1.25, -1, 1), dt * 8.0)
	var rate := 9.0 if unit.kind == "mutalisk" else 16.0
	entry.heading = rotate_toward(entry.heading, facing, dt * (24.0 if attacking else rate))
	if unit.kind in ["roach", "hydralisk"]:
		if unit.kind == "hydralisk" and (firing or age > .22):
			var air: bool = game.sim.catalog.get(target.get("kind"), {}).get("layer") == "air"
			entry.elevation = move_toward(entry.elevation, 1.0 if air else 0.0, dt * 10.0)
		entry.actor.sample(_time, entry.heading, entry.distance, entry.moving, age, INF,
				entry.turn, entry.burrow, entry.elevation)
	else:
		entry.actor.sample(_time, entry.heading, entry.distance, entry.moving, age, INF, entry.turn, entry.side)

func _remember_heading(game, id: int, heading: float) -> void:
	var unit: Dictionary = game.sim.by_id.get(id, {})
	if unit.get("kind") != "roach" or unit.get("hp", 1.0) <= 0.0 or not _underground(unit) or not game._unit_visible(unit):
		_culled_headings.erase(id)
		return
	var motion: Vector2 = unit.pos - unit.prev
	_culled_headings[id] = motion.angle() if unit.get("burrowed", false) and motion.length_squared() > .000001 else heading

# A display frame may consume several simulation steps. Preserve a buried
# turn even when the next step has already stopped moving before the draw.
func _update_culled_headings(game) -> void:
	# Camera candidates omit distant Roaches. Track only remembered headings
	# once per simulation step, without retaining a body or sampling a pose.
	if _heading_tick != game.sim.tick:
		_heading_tick = game.sim.tick
		for id in _culled_headings.keys():
			_remember_heading(game, id, _culled_headings[id])

func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	_rendering = false
	_update_culled_headings(game)
	if units.is_empty() and entries.is_empty() and shots.is_empty() and bursts.is_empty():
		return
	var sim = game.sim
	var now := maxf(0.0, (float(sim.tick) - 1.0 + alpha) / float(sim.rules.tick_rate))
	if sim.get("finished") == true:
		now = maxf(now, _time + dt)
	var elapsed := maxf(0.0, now - _time) if is_finite(_time) else dt
	_time = now
	var area: Rect2 = game._camera_rect().grow(1.5)
	var buffer := area.grow(1.0)
	var budget := PREPARE_PER_FRAME
	var origin: Vector2 = view.point(Vector2.ZERO)
	_stage().position = _cells(origin, FLOOR_Y)
	_field.scale = Vector3.ONE * view.pixels(1.0)
	var retained := {}
	for unit in units:
		var pos: Vector2 = unit.prev.lerp(unit.pos, alpha)
		if not area.has_point(pos):
			if unit.kind != "roach" or not buffer.has_point(pos) or not game._unit_visible(unit):
				continue
			if not entries.has(unit.id):
				if budget <= 0:
					continue
				budget -= 1
			var warm := _ensure(unit, pos)
			if warm.is_empty():
				continue
			if warm.actor.visible:
				warm.actor.hide()
				if warm.soil:
					warm.soil.hide()
			warm.pos = pos
			var motion: Vector2 = unit.pos - unit.prev
			if motion.length_squared() > .000001 and (unit.get("burrowed", false) or not _underground(unit)):
				warm.heading = motion.angle()
			retained[unit.id] = true
			_culled_headings.erase(unit.id)
			continue
		if not game._unit_visible(unit):
			continue
		var entry := _ensure(unit, pos)
		if entry.is_empty():
			continue
		if unit.kind == "roach":
			_culled_headings.erase(unit.id)
			if not entry.actor.visible:
				entry.actor.show()
		retained[unit.id] = true
		_move(entry, unit, pos, game, elapsed, alpha)
	for id in entries.keys():
		var entry: Dictionary = entries[id]
		var plane := 1.0 if entry.kind == "mutalisk" else 0.0
		if is_finite(entry.death_time):
			var age := maxf(0.0, _time - entry.death_time)
			var duration: float = Zergling.BURN_TIME if entry.burn else ACTORS[entry.kind].DEATH_TIME
			if age >= duration or game._hidden_team(entry.team) or not area.has_point(entry.pos):
				_remove(id)
				continue
			plane *= 1.0 - pow(clampf(age / Mutalisk.FALL_TIME, 0.0, 1.0), 2.0)
			if entry.kind == "zergling":
				entry.actor.sample(_time, entry.heading, entry.distance, entry.moving,
						INF, age, entry.turn, entry.side, entry.burn)
			elif entry.kind in ["roach", "hydralisk"]:
				entry.actor.sample(_time, entry.heading, entry.distance, entry.moving,
						_time - entry.attack_time, age, entry.turn, entry.burrow, entry.elevation)
			else:
				entry.actor.sample(_time, entry.heading, entry.distance, entry.moving,
						_time - entry.attack_time, age, entry.turn, entry.side)
		elif not retained.has(id):
			if entry.kind == "roach":
				_remember_heading(game, id, entry.heading)
			_remove(id)
			continue
		elif not entry.actor.visible:
			continue
		_rendering = true
		entry.actor.position = _cells(entry.pos, -FLOOR_Y * plane / _field.scale.y)
	_flights(game, area)
	_explosions(game, area)
