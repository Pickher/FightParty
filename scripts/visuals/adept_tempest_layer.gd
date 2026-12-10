extends "res://scripts/visuals/tracked_projectile_layer.gd"
## The Adept's wrist and the Tempest's charging disc share the native tracked-flight clock.
const Adept = preload("res://scripts/visuals/adept_actor.gd")
const Tempest = preload("res://scripts/visuals/tempest_actor.gd")
const AdeptProjection = preload("res://scripts/visuals/adept_projection.gd")
const Sprites = preload("res://scripts/visuals/adept_tempest_sprites.gd")
const FX = preload("res://scripts/visuals/adept_tempest_effects.gd")
const RigBounds = preload("res://scripts/visuals/rig_bounds.gd")

class Glaive:
	const IMPACT_DURATION := FX.ADEPT_IMPACT_DURATION
class Storm:
	const IMPACT_DURATION := FX.TEMPEST_IMPACT_DURATION

var projection: AdeptProjection
var _sprites: Dictionary = {}
var _preparing: Dictionary = {}
var _fired: Dictionary = {}
var _deaths: Dictionary = {}
var _anonymous: Dictionary = {}
var _tick := -1
var _frame := 0
var _now := 0.0

func _init(kind: String) -> void:
	_has_sprite_fallback = true
	_turn_to_target_at_rest = true
	if kind == "adept":
		super(kind, "resonating_glaive", "ground", Adept, Glaive)
		projection = AdeptProjection.new()
	else:
		super(kind, "tectonic_disruptor", "both", Tempest, Storm)
		_weapons["kinetic_overload"] = Storm

func load_model() -> void:
	var path: String = _actor_script.RIG_PATH
	model = load(path) as PackedScene if ResourceLoader.exists(path) else null
	bounds = RigBounds.from_scene(model)
	if maxf(bounds.size.x, bounds.size.z) < 0.0001:
		model = null

func reset() -> void:
	super()
	if projection:
		projection.reset()
	_sprites.clear()
	_preparing.clear()
	_fired.clear()
	_deaths.clear()
	_anonymous.clear()
	_tick = -1
	_now = 0.0

func _previous_position(unit: Dictionary) -> Vector2:
	return projection.previous_position(unit, _tick) if projection else Vector2(unit.prev)

func display_position(unit: Dictionary, alpha: float, tick: int) -> Vector2:
	return projection.previous_position(unit, tick).lerp(unit.pos, alpha)

func observe_transfers(game, before: Dictionary) -> void:
	if game.sim.catalog.has("adept"):
		projection.observe(game, before)
		for id in projection.arrivals:
			var arrival: Dictionary = projection.arrivals[id]
			if arrival.tick == game.sim.tick:
				if has_model(id):
					entries[id].pos = arrival.to
				if _sprites.has(id):
					_sprites[id].pos = arrival.to

func sync(game, view, dt: float, clock: float, alpha: float) -> void:
	if not game.sim.catalog.has(_kind):
		return
	_tick = game.sim.tick
	_now = render_time(game.sim, alpha)
	_frame += 1
	super(game, view, dt, clock, alpha)
	_now = render_time(game.sim, alpha)
	if projection:
		projection.sync(self, game, view, dt, _now, alpha)
	for id in _sprites.keys():
		if _sprites[id].frame != _frame:
			_sprites.erase(id)
	for id in _deaths.keys():
		if _now - float(_deaths[id].time) >= _actor_script.WRECK_DURATION or game._hidden_team(_deaths[id].team):
			_deaths.erase(id)
	for id in _fired.keys():
		if _now - float(_fired[id].time) >= _shot_duration():
			_fired.erase(id)
	for id in _preparing.keys():
		if _now >= float(_preparing[id].release_time):
			_preparing.erase(id)
	for id in _anonymous.keys():
		if _now >= float(_anonymous[id]):
			_anonymous.erase(id)

func _shot_duration() -> float:
	return Adept.ATTACK_DURATION - Adept.RELEASE_TIME if projection else Tempest.RECHARGE_DURATION

func _preparation(unit: Dictionary, sim, now: float) -> float:
	var shot: Dictionary = _preparing.get(unit.id, {})
	if not shot.is_empty() and now >= float(shot.launch_time):
		return clampf(1.0 - (float(shot.release_time) - now) / Adept.RELEASE_TIME, 0.0, 1.0)
	if _fired.has(unit.id) or not unit.has("cooldown"):
		return 0.0
	var target_id := int(unit.get("locked_target_id", 0))
	if target_id == 0:
		target_id = int(unit.get("engage_id", 0))
	var goal: Vector2
	if target_id < 0:
		goal = sim.base_pos(1 - int(unit.team))
	else:
		var target: Dictionary = sim.by_id.get(target_id, {})
		if target.is_empty() or not sim.is_visible_to(unit.team, target) or sim.catalog[target.kind].get("layer", "ground") != "ground":
			return 0.0
		goal = target.pos
	var weapon: Dictionary = sim.catalog.adept.attack_modes[0]
	if goal.distance_to(unit.pos) > float(weapon.range):
		return 0.0
	var until_ready := float(unit.cooldown) + float(sim.tick) / float(sim.rules.tick_rate) - now
	return clampf(1.0 - until_ready / Adept.RELEASE_TIME, 0.0, 1.0)

func _sample_form(entry: Dictionary, unit: Dictionary, sim, now: float) -> void:
	if not projection:
		entry.height = 0.0
		return
	var cast: Dictionary = projection.launches.get(unit.id, {})
	if not cast.is_empty() and entry.get("cast_at", -INF) != cast.time and now >= float(cast.time):
		entry.cast_at = cast.time
		entry.actor.cast_shade(now - float(cast.time))
	entry.prep = _preparation(unit, sim, now)
	entry.actor.set_attack_preparation(entry.prep)

func _create(id: int, unit: Dictionary, pos: Vector2) -> bool:
	if not super(id, unit, pos):
		return false
	var actor = entries[id].actor
	if _sprites.has(id):
		var p: Dictionary = _sprites[id]
		if projection:
			actor.set_sprite_pose(p.heading, &"move" if p.moving else &"idle", p.phase)
		else:
			actor.set_sprite_pose(p.heading, p.phase, p.moving, INF, -1.0, p.bank)
		entries[id].heading = p.heading
		_sprites.erase(id)
	var shot: Dictionary = _fired.get(id, {})
	if not shot.is_empty():
		var age := _now - float(shot.time)
		if age >= 0.0 and age < _shot_duration():
			_fire_actor(actor, shot.mode, shot.offset, age, 0)
			if not projection and _preparing.has(id):
				actor.prepare_followup(maxf(0.0, float(_preparing[id].release_time) - _now))
	return true

func _update_sprite(unit: Dictionary, game, pos: Vector2, diameter: float, dt: float, alpha: float) -> void:
	var id := int(unit.id)
	var initial := _initial_heading(id, unit)
	if not _sprites.has(id):
		var prev: Vector2 = pos
		var phase := 0.0
		if has_model(id):
			initial = entries[id].actor.heading
			phase = entries[id].actor.travel_phase()
			prev = entries[id].pos
		_sprites[id] = {"pos":prev, "heading":initial, "phase":phase, "bank":0.0}
	var pose: Dictionary = _sprites[id]
	var aim := _aim(unit, game, pos, alpha)
	var moving: bool = unit.pos != _previous_position(unit)
	var heading := rotate_toward(pose.heading, aim if is_finite(aim) and not moving else initial, dt * (7.8 if projection else Tempest.TURN_RATE))
	var yaw := angle_difference(pose.heading, heading)
	var old_pos: Vector2 = pose.pos
	if projection:
		pose.phase = fposmod(pose.phase + minf((old_pos.distance_to(pos) / diameter + absf(yaw) * 0.22) / Adept.STRIDE, dt * Adept.WALK_RATE), 1.0)
		pose.prep = _preparation(unit, game.sim, _now)
	else:
		pose.phase = fposmod(pose.phase + dt * (Tempest.FLIGHT_HZ if moving else Tempest.HOVER_HZ), 1.0)
		var bank_target := clampf(yaw / maxf(dt, 0.0001) * 0.18, -Tempest.MAX_BANK, Tempest.MAX_BANK)
		pose.bank = lerpf(pose.bank, bank_target, 1.0 - exp(-dt * 4.0))
	pose.merge({"frame":_frame, "pos":pos, "heading":heading, "moving":moving}, true)

func _register(key: Array, data: Dictionary, source: Dictionary, side: int, origin: Vector2, direction: Vector2, sim) -> void:
	super(key, data, source, side, origin, direction, sim)
	var shot: Dictionary = shots[key]
	var id := int(key[0])
	if not has_model(id):
		var facing: float = _sprites.get(id, {}).get("heading", direction.angle())
		var socket := Sprites.socket(_kind, direction.angle() if projection else facing)
		shot.origin = origin + socket.origin * _diameter(sim)
		shot.direction = socket.x
	if projection:
		# First contact may have no game windup. Keep the real impact time even at point blank range.
		var prep: float = entries.get(id, {}).get("prep", _sprites.get(id, {}).get("prep", 0.0))
		var lift := minf(Adept.RELEASE_TIME * (1.0 - prep), maxf(0.0, float(shot.impact_time) - float(data.time)) * 0.30)
		shot.release_time += lift
	else:
		_prepare_followup(id, shot.release_time, _now)
	_preparing[id] = shot

# A confirmed air follow-up can occur well before a normal recharge finishes.
func _charge_age(id: int, now: float) -> float:
	var last: Dictionary = _fired.get(id, {})
	if last.is_empty():
		return INF
	return maxf(0.0, now - float(last.time)) + maxf(0.0, now - float(last.get("accelerate_at", INF))) * (float(last.get("rate", 1.0)) - 1.0)

func _prepare_followup(id: int, release: float, now: float) -> void:
	if not _fired.has(id) or release <= now:
		return
	var last: Dictionary = _fired[id]
	var charge := _charge_age(id, now)
	if charge < Tempest.RECHARGE_DURATION and not last.has("accelerate_at"):
		last.accelerate_at = now
		last.rate = Tempest.followup_recharge_rate(charge, release - now)
		if has_model(id):
			entries[id].actor.prepare_followup(release - now)

func _fire_actor(actor: Node3D, mode: String, offset: Vector2, age: float, side: int) -> void:
	actor.fire_at(mode, offset, age + (Adept.RELEASE_TIME if projection else 0.0), side)

func _release_shot(id: int, shot: Dictionary, sim, now: float, diameter: float) -> void:
	super(id, shot, sim, now, diameter)
	var source: Dictionary = sim.by_id.get(id, {})
	if source.is_empty() or not sim.is_visible_to(0, source):
		return
	var pos: Vector2 = entries[id].pos if has_model(id) else _sprites.get(id, {}).get("pos", source.pos)
	var offset := (_goal(shot, sim, now) - pos) / diameter
	var heading := offset.angle() if projection else float(_sprites.get(id, {}).get("heading", _last_headings.get(id, offset.angle())))
	if not has_model(id):
		var socket := Sprites.socket(_kind, heading)
		shot.origin = pos + socket.origin * diameter
		shot.direction = socket.x
	_fired[id] = {"mode":shot.mode, "heading":heading, "offset":offset, "time":shot.release_time}
	if not projection and _preparing.has(id):
		_prepare_followup(id, _preparing[id].release_time, now)

func event(data: Dictionary, before: Dictionary, game, clock: float) -> bool:
	if data.type in ["death", "expired"]:
		var id := int(data.id)
		var source: Dictionary = before.get(id, {})
		if source.get("kind") != _kind:
			_last_headings.erase(id)
			next_sides.erase(id)
			return false
		var facing: float = entries[id].actor.heading if has_model(id) else _sprites.get(id, {}).get("heading", _initial_heading(id, source))
		if data.type == "death" and not _deaths.has(id) and game._unit_visible(source) and game._camera_rect().grow(_diameter(game.sim) * _wreck_margin).has_point(data.pos):
			if _deaths.size() >= MAX_WRECKS:
				_deaths.erase(_deaths.keys()[0])
			var death_time := float(game.sim.tick - 1) / float(game.sim.rules.tick_rate)
			var charge := 1.0
			if not projection:
				var charge_age := _charge_age(id, death_time)
				var last_launch: Dictionary = _preparing.get(id, {})
				if not last_launch.is_empty() and not last_launch.released:
					# The last round may already have been fired by a ship killed in this same tick.
					# Sample the empty disc before detaching the wreck; the launched round keeps its own clock.
					charge_age = maxf(0.0, float(game.sim.tick) / float(game.sim.rules.tick_rate) - float(last_launch.release_time))
					if _ensure_visible(id, source, data.pos, game, _wreck_margin):
						var actor = entries[id].actor
						var offset := (Vector2(last_launch.goal) - Vector2(source.pos)) / _diameter(game.sim)
						_fire_actor(actor, last_launch.mode, offset, charge_age, 0)
						_bind_sockets(last_launch, actor, source.pos, _diameter(game.sim))
				charge = clampf(inverse_lerp(Tempest.RECHARGE_START, Tempest.RECHARGE_DURATION, charge_age), 0.0, 1.0)
			_deaths[id] = {"team":source.team, "pos":data.pos, "heading":facing, "time":death_time, "charge":charge}
		return super(data, before, game, clock)
	if data.type == "point_defense_intercept":
		if data.get("projectile_kind") == _kind:
			_anonymous.erase(data.projectile_id)
		return super(data, before, game, clock)
	if data.type == "attack" and data.get("kind") == _kind and _weapons.has(data.get("mode")):
		var id := int(data.source_id)
		var source: Dictionary = game.sim.by_id.get(id, before.get(id, {}))
		if source.is_empty() or not game._unit_visible(source, false):
			return true
		if game._hidden_team(data.team):
			var native := _native_projectile([id, int(data.get("strike", 0)), float(data.time)], game.sim)
			if not native.is_empty():
				_anonymous[native.id] = native.impact_time
			return false
	return super(data, before, game, clock)

func show_native_projectile(projectile: Dictionary) -> bool:
	return _anonymous.has(projectile.get("id", -1))

func _draw_contact(canvas: CanvasItem, view, pos: Vector2, age: float, _side: int, _weapon: GDScript) -> void:
	FX.draw_impact(canvas, view, _kind, pos, age)

func _draw_in_flight(canvas: CanvasItem, view, area: Rect2, shot: Dictionary, goal: Vector2, progress: float) -> void:
	if area.has_point(FX.flight_position(shot.origin, goal, shot.direction, progress)):
		FX.draw_flight(canvas, view, _kind, shot.origin, goal, shot.direction, progress)

func draw_effects(canvas: CanvasItem, view, game, alpha: float) -> void:
	if not game.sim.catalog.has(_kind):
		return
	var diameter := _diameter(game.sim)
	var now := render_time(game.sim, alpha)
	draw_ordnance(canvas, view, game, now)
	for id in _deaths:
		var death: Dictionary = _deaths[id]
		if game._hidden_team(death.team) or not game._camera_rect().grow(diameter * _wreck_margin).has_point(death.pos):
			continue
		var age := now - float(death.time)
		if age < 0.0 or age >= _actor_script.WRECK_DURATION:
			continue
		if not entries.has(id):
			Sprites.draw(canvas, view.point(death.pos), view.pixels(diameter), _kind, death.heading,
				&"death", age / _actor_script.WRECK_DURATION, 1.0, death.charge)
		FX.draw_death(canvas, view, _kind, death.pos, diameter, death.heading, age, id)
	if projection:
		projection.draw_transfers(canvas, view, game, now, diameter)

func draw_fallback(canvas: CanvasItem, center: Vector2, diameter: float, unit: Dictionary, game, alpha: float) -> void:
	var pose: Dictionary = _sprites.get(unit.id, {})
	var now := render_time(game.sim, alpha)
	var heading: float = pose.get("heading", _initial_heading(unit.id, unit))
	var moving: bool = pose.get("moving", unit.pos != _previous_position(unit))
	var action := &"move" if moving else &"idle"
	var phase: float = pose.get("phase", 0.0)
	var fire: Dictionary = _fired.get(unit.id, {})
	var age := now - float(fire.get("time", -INF))
	if age >= 0.0 and age < _shot_duration():
		action = &"attack"
		phase = (age + Adept.RELEASE_TIME) / Adept.ATTACK_DURATION if projection else _charge_age(unit.id, now) / Tempest.RECHARGE_DURATION
		if projection:
			heading = fire.heading
	elif projection and projection.launches.has(unit.id) and now - float(projection.launches[unit.id].time) < Adept.CAST_DURATION:
		action = &"cast"
		phase = (now - float(projection.launches[unit.id].time)) / Adept.CAST_DURATION
	elif projection and pose.get("prep", 0.0) > 0.0:
		action = &"prepare"
		phase = pose.prep
	elif not projection and absf(float(pose.get("bank", 0.0))) > 0.045:
		action = &"turn_left" if pose.bank < 0.0 else &"turn_right"
		phase = absf(pose.bank) / Tempest.MAX_BANK
	Sprites.draw(canvas, center, diameter, _kind, heading, action, phase)
