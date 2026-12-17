extends RefCounted
## Three rigs share a cell-space stage. Visual contacts follow native events,
## including the ones delivered between two rendered frames.
const Zergling = preload("res://scripts/visuals/zergling_actor.gd")
const Baneling = preload("res://scripts/visuals/baneling_actor.gd")
const Mutalisk = preload("res://scripts/visuals/mutalisk_actor.gd")
const FX = preload("res://scripts/visuals/swarm_effect.gd")
const Flight = preload("res://scripts/skills/services/projectile_service.gd")
const KINDS := ["zergling", "baneling", "mutalisk"]
const ACTORS := {"zergling": Zergling, "baneling": Baneling, "mutalisk": Mutalisk}
const MAX_LIVE := {"zergling": 48, "baneling": 24, "mutalisk": 24}
const MAX_DYING := 24
const MAX_SHOTS := 48
const MAX_BURSTS := 32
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

func reset() -> void:
	_retire(_field)
	_field = null
	entries.clear()
	shots.clear()
	bursts.clear()
	_claimed.clear()
	_live.clear()
	_dying.clear()
	_time = -INF

static func _retire(node: Node3D) -> void:
	if is_instance_valid(node):
		node.hide()
		node.queue_free()

func active() -> bool:
	return not entries.is_empty() or not shots.is_empty() or not bursts.is_empty()

func has_model(id: int) -> bool:
	return entries.has(id) and entries[id].death_time == INF

func owns_projectile(projectile: Dictionary) -> bool:
	return projectile.kind == "mutalisk" and shots.has(projectile.id)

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
	if count >= MAX_LIVE[kind]:
		return {}
	var actor = ACTORS[kind].new()
	_stage().add_child(actor)
	actor.setup(id)
	var motion: Vector2 = unit.pos - unit.get("prev", unit.pos)
	var heading := 0.0 if unit.team == 0 else PI
	if motion.length_squared() > 0.000001:
		heading = motion.angle()
	entries[id] = {"actor":actor, "kind":kind, "team":unit.team, "pos":pos, "heading":heading,
			"moving":0.0, "distance":0.0, "turn":0.0, "side":0, "attack_time":-INF,
			"attack_goal":pos, "death_time":INF, "burn":false}
	_live[kind] = count + 1
	return entries[id]

func _remove(id: int) -> void:
	var entry: Dictionary = entries[id]
	if is_finite(entry.death_time):
		_dying.erase(id)
	else:
		_live[entry.kind] -= 1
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
		"baneling":
			# The acid is a separate area_impact, delayed one tick on an external kill.
			entry.attack_time = at if game.sim.self_destruct.has(id) else -INF

func observe(events: Array, before: Dictionary, game) -> void:
	_claimed.clear()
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
				if event.kind not in ["zergling", "mutalisk"] or game._hidden_team(event.team):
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
				if event.kind == "mutalisk" and event.mode == "glaive_wurm" and shots.size() < MAX_SHOTS:
					if native == null:
						native = {}
						for p in sim.projectiles:
							if p.kind == "mutalisk":
								native[p.id] = p
					_launch(event, native.get(event.projectile_id, {}), sim)
					_claimed[event] = true
			"attack_hit":
				# Damage is applied together. Only a positive flame hit in
				# this same batch can char a zergling, as with broodlings.
				if event.kind in ["hellbat", "hellbat_mech"] and event.get("amount", 0.0) > 0.0:
					fire_hits[event.id] = true
				# chain_attack emits zero, one or two consecutive hops after
				# each hit. A new contact always ends the previous group.
				contact = _hit(event, sim) if event.kind == "mutalisk" else {}
			"chain":
				if contact.is_empty() or event.kind != "mutalisk" or event.team != contact.team:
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
				if event.projectile_kind == "mutalisk" and shots.has(event.projectile_id):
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

func _launch(event: Dictionary, native: Dictionary, sim) -> void:
	var start: float = event.time
	var pos: Vector2 = event.from
	var due := start
	if not native.is_empty():
		start = native.launch_time
		due = native.impact_time
	elif event.projectile:
		# A short flight can already have left the native list in the launch tick.
		for mode in sim.catalog.mutalisk.attack_modes:
			if mode.id == event.mode:
				due += Flight.flight_seconds(mode.delivery, pos.distance_to(event.to))
				break
	var origin := _cells(pos, 1.1)
	if has_model(event.source_id):
		var entry: Dictionary = entries[event.source_id]
		# Sample the release socket at its exact clock, even if the next display
		# frame is already in recoil or if this flyer dies in the same step.
		var actor: Mutalisk = entry.actor
		actor.sample(start, pos.angle_to_point(event.to), entry.distance, entry.moving, 0.0, INF, entry.turn)
		origin = _cells(pos) + actor.muzzle()
	var target: Dictionary = sim.by_id.get(event.target_id, {})
	var air: bool = sim.catalog.get(target.get("kind"), {}).get("layer") == "air"
	shots[event.projectile_id] = {"source_id":event.source_id, "target_id":event.target_id,
			"team":event.team, "start":start, "impact_time":due, "origin":origin, "goal":event.to,
			"from_air":true, "to_air":air, "node":null, "native":native,
			"hit":false, "lost":false, "chain":[]}

func _hit(event: Dictionary, sim) -> Dictionary:
	for shot in shots.values():
		if shot.hit or shot.lost or event.source_id != shot.source_id or event.id != shot.target_id:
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
	return _cells(leg.goal, 1.1 if leg.to_air else .22)

func _bounce(shot: Dictionary, goal: Vector2, air: bool) -> void:
	var last: Dictionary = shot if shot.chain.is_empty() else shot.chain.back()
	var duration := clampf(last.goal.distance_to(goal) / 23.0, .06, .115)
	shot.chain.append({"start":last.impact_time, "impact_time":last.impact_time + duration,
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
	var effect: FX = leg.node
	if not effect:
		effect = FX.new()
		_field.add_child(effect)
		effect.setup_glaive(start, goal, span, hop, id)
		leg.node = effect
	effect.position = start
	effect.sample(age, goal, hit)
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
	entry.actor.sample(_time, entry.heading, entry.distance, entry.moving, age, INF, entry.turn, entry.side)

func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	if units.is_empty() and not active():
		return
	var sim = game.sim
	var now := maxf(0.0, (float(sim.tick) - 1.0 + alpha) / float(sim.rules.tick_rate))
	if sim.get("finished") == true:
		now = maxf(now, _time + dt)
	var elapsed := maxf(0.0, now - _time) if is_finite(_time) else dt
	_time = now
	var area: Rect2 = game._camera_rect().grow(1.5)
	var origin: Vector2 = view.point(Vector2.ZERO)
	_stage().position = _cells(origin, FLOOR_Y)
	_field.scale = Vector3.ONE * view.pixels(1.0)
	var retained := {}
	for unit in units:
		var pos: Vector2 = unit.prev.lerp(unit.pos, alpha)
		if not area.has_point(pos) or not game._unit_visible(unit):
			continue
		var entry := _ensure(unit, pos)
		if entry.is_empty():
			continue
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
			else:
				entry.actor.sample(_time, entry.heading, entry.distance, entry.moving,
						_time - entry.attack_time, age, entry.turn, entry.side)
		elif not retained.has(id):
			_remove(id)
			continue
		entry.actor.position = _cells(entry.pos, -FLOOR_Y * plane / _field.scale.y)
	_flights(game, area)
	_explosions(game, area)
