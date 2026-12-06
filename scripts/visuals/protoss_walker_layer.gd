extends "res://scripts/visuals/tracked_projectile_layer.gd"
## The Zealot's two contact strikes and the Stalker's single tracked round
## follow the game's independent launch events and use the same clock when culled.
const Vanguard = preload("res://scripts/visuals/vanguard_actor.gd")
const Stalker = preload("res://scripts/visuals/stalker_actor.gd")
const Particle = preload("res://scripts/visuals/stalker_particle.gd")
const UnitArt = preload("res://scripts/unit_art.gd")
const Sprites = preload("res://scripts/visuals/protoss_walker_sprites.gd")
const RigBounds = preload("res://scripts/visuals/rig_bounds.gd")
const BLADE_BAR_SETTLE := 1.10

class Blades:
	const IMPACT_DURATION := Vanguard.SLASH_DURATION

var _melee: bool
var _strikes: Dictionary = {}
var _flat_ports: Dictionary = {}
var _blinks: Dictionary = {}
var _flat_wrecks: Dictionary = {}
var _steps: Dictionary = {}
var _tick := -1

func _init(kind: String) -> void:
	_melee = kind == "vanguard"
	super(kind, "psi_blades" if _melee else "particle_disruptor", "ground" if _melee else "both",
		Vanguard if _melee else Stalker, Blades if _melee else Particle, 2.5)
	_turn_to_target_at_rest = true

func load_model() -> void:
	_flat_ports.clear()
	var path: String = _actor_script.RIG_PATH
	if ResourceLoader.exists(path):
		model = load(path) as PackedScene
		bounds = RigBounds.from_scene(model)

func reset() -> void:
	super()
	_strikes.clear()
	_blinks.clear()
	_flat_wrecks.clear()
	_steps.clear()
	_tick = -1

# Mobility events give endpoints rather than a source ID. The movement system
# also supplies a set of the actual teleporting IDs, including same-tick deaths.
func _record_blink(data: Dictionary, before: Dictionary, game) -> bool:
	if game._hidden_team(int(data.team)):
		return false
	var teleports: Dictionary = game.sim.teleports
	var match_id := -1
	var closest := INF
	var seen := false
	for id in teleports:
		var existing: Dictionary = _blinks.get(id, {})
		if existing.get("tick", -1) == game.sim.tick:
			if is_same(existing.event, data):
				return true
			seen = seen or existing.event == data
			continue
		var source: Dictionary = before.get(id, game.sim.by_id.get(id, {}))
		if source.get("kind") != _kind or source.team != data.team:
			continue
		if source.get("cloaked", false) and not game.sim.is_visible_to(0, source):
			continue
		if not Vector2(source.pos).is_equal_approx(data.from) and not Vector2(source.get("prev", source.pos)).is_equal_approx(data.from):
			continue
		# Two units can leave the same tile in one step. Fixed collision
		# endpoints identify which one received this particular movement.
		var live: Dictionary = game.sim.by_id.get(id, {})
		var error := Vector2(live.get("pos", data.to)).distance_squared_to(data.to)
		if error < closest or (error == closest and int(id) < match_id):
			match_id = int(id)
			closest = error
	if match_id < 0:
		return seen
	var unit: Dictionary = game.sim.by_id.get(match_id, {})
	var arrival: Vector2 = unit.get("pos", data.to)
	var start := float(game.sim.tick - 1) / float(game.sim.rules.tick_rate)
	_blinks[match_id] = {"tick":game.sim.tick, "start":start, "from":data.from, "to":arrival, "team":data.team, "event":data}
	_steps.erase(match_id)
	if has_model(match_id):
		entries[match_id].pos = arrival
		entries[match_id].actor.blink()
		entries[match_id].blink_at = start
	return true

func event(data: Dictionary, before: Dictionary, game, clock: float) -> bool:
	var type: String = data.type
	if type == "mobility" and not _melee and data.get("kind") == _kind:
		return _record_blink(data, before, game)
	if type in ["death", "expired"]:
		var id := int(data.id)
		var source: Dictionary = before.get(id, {})
		var facing: float = _last_headings.get(id, 0.0 if int(data.get("team", 0)) == 0 else PI)
		var owned := super(data, before, game, clock)
		if type == "death" and source.get("kind") == _kind and not entries.has(id) and not _flat_wrecks.has(id) and not game._hidden_team(int(data.team)):
			if game._camera_rect().grow(_wreck_margin).has_point(data.pos):
				if _flat_wrecks.size() >= MAX_WRECKS:
					_flat_wrecks.erase(_flat_wrecks.keys()[0])
				_flat_wrecks[id] = {"pos":data.pos, "team":data.team, "heading":facing, "time":float(game.sim.tick - 1) / game.sim.rules.tick_rate}
		next_sides.erase(id)
		_steps.erase(id)
		_strikes.erase(id)
		return owned
	if type == "attack" and data.get("kind") == _kind and model == null and _weapons.has(data.get("mode")):
		var shooter: Dictionary = game.sim.by_id.get(data.source_id, before.get(data.source_id, {}))
		if not shooter.is_empty() and not game._hidden_team(int(data.team)) and (not shooter.get("cloaked", false) or game.sim.is_visible_to(0, shooter)):
			var sides: Dictionary = next_sides.get_or_add(data.source_id, {})
			var side := int(sides.get(data.mode, 0))
			if _note_strike(data, side):
				sides[data.mode] = 1 - side
			return _melee # Other native rounds remain visible if loading the Stalker rig failed.
	return super(data, before, game, clock)

func _note_strike(data: Dictionary, side: int) -> bool:
	var events: Array = _strikes.get_or_add(int(data.source_id), [])
	for shot: Dictionary in events:
		if shot.time == data.time and shot.strike == data.strike:
			return false
	if events.size() >= 2:
		events.pop_front()
	events.append({"time":float(data.time), "strike":int(data.strike), "side":side, "heading":Vector2(data.from).direction_to(data.to).angle()})
	return true

# Keep the bars clear of a raised blade through consecutive cuts. The same
# contact clock drives the 3D actor, the atlas and this offset while paused.
func blade_bar_clearance(id: int, now: float) -> float:
	var lift := 0.0
	for strike: Dictionary in _strikes.get(id, []):
		var age := now - float(strike.time)
		if age < 0.0:
			continue
		# The first native contact has zero windup. The blade is already
		# shoulder-high on that frame, then sweeps up through its arc.
		var raised := lerpf(0.65, 1.0, smoothstep(0.0, 0.08, age))
		var lowered := smoothstep(0.92, BLADE_BAR_SETTLE, age)
		lift = maxf(lift, raised * (1.0 - lowered))
	return lerpf(0.90, 1.35, lift)

# Sample each of the eight baked attack headings once, in the same camera as
# the walkers. The projectile starts on the firing port even beyond the 3D cap.
func _flat_socket(direction: int, side: int) -> Transform2D:
	if not _flat_ports.has(direction):
		var heading := TAU * direction / Sprites.DIRECTIONS
		var probe := Stalker.new()
		probe.hide()
		scene.add_child(probe)
		var sockets: Array[Transform2D] = []
		if probe.setup(model, bounds, heading):
			for slot in 2:
				probe.fire_at(Stalker.MODE, Vector2.from_angle(heading) * 2.5, 0.0, slot)
				sockets.append(_socket(probe, Stalker.MODE, slot))
		probe.free()
		_flat_ports[direction] = sockets
	var ports: Array = _flat_ports[direction]
	return ports[side] if ports.size() == 2 else Transform2D(TAU * direction / Sprites.DIRECTIONS, Vector2.ZERO)

func _register(key: Array, data: Dictionary, source: Dictionary, side: int, origin: Vector2, direction: Vector2, sim) -> void:
	super(key, data, source, int(data.strike) if _melee else side, origin, direction, sim)
	_note_strike(data, side)
	if not _melee and not has_model(int(key[0])):
		var bin := posmod(roundi(direction.angle() * Sprites.DIRECTIONS / TAU), Sprites.DIRECTIONS)
		var socket := _flat_socket(bin, side)
		shots[key].origin = origin + socket.origin * _diameter(sim)
		shots[key].direction = socket.x
		shots[key].socket_bound = true

func _create(id: int, source: Dictionary, pos: Vector2) -> bool:
	var created := super(id, source, pos)
	if created and _melee:
		# A contact has no flying projectile. Let the new actor sample each
		# recorded swing at its original release time on the next render pass.
		# The shared clock drops expired contacts before applying their poses.
		for strike: Dictionary in _strikes.get(id, []):
			var key := [id, strike.strike, strike.time]
			if shots.has(key):
				shots[key].released = false
	return created

func _sample_form(entry: Dictionary, unit: Dictionary, sim, now: float) -> void:
	if _melee:
		entry.actor.set_charging(float(unit.get("charge_until_tick", 0)) > now * float(sim.rules.tick_rate))
	elif _blinks.has(unit.id):
		var start: float = _blinks[unit.id].start
		var age := now - start
		if age >= 0 and age < Particle.BLINK_DURATION and entry.get("blink_at", -1.0) != start:
			entry.actor.blink(age)
			entry.blink_at = start

func _fire_actor(actor: Node3D, mode: String, offset: Vector2, age: float, side: int) -> void:
	if _melee:
		actor.fire_at(side, offset, age)
	else:
		super(actor, mode, offset, age, side)

func _bind_sockets(shot: Dictionary, actor: Node3D, pos: Vector2, diameter: float) -> void:
	if _melee:
		return
	# A blink can share a tick with a launch. Leave the released particle on
	# the original side of the jump when the model is sampled again.
	if shot.get("socket_bound", false) and pos.distance_to(shot.origin) > diameter * 2.0:
		return
	super(shot, actor, pos, diameter)
	shot.socket_bound = true

func display_position(unit: Dictionary, alpha: float, tick: int) -> Vector2:
	if _blinks.has(unit.id) and _blinks[unit.id].tick == tick:
		return unit.pos
	return Vector2(unit.prev).lerp(unit.pos, alpha)

func _previous_position(unit: Dictionary) -> Vector2:
	return display_position(unit, 0.0, _tick)

func sync(game, view, dt: float, clock: float, alpha: float) -> void:
	_tick = game.sim.tick
	super(game, view, dt, clock, alpha)
	var now := render_time(game.sim, alpha)
	if model == null:
		if game.sim.get("finished") == true:
			now = maxf(now, _presented_at + dt)
		_presented_at = now
	for id in _blinks.keys():
		if now - float(_blinks[id].start) >= Particle.BLINK_DURATION or game._hidden_team(int(_blinks[id].team)):
			_blinks.erase(id)
	for id in _flat_wrecks.keys():
		if now - float(_flat_wrecks[id].time) >= float(_actor_script.WRECK_DURATION) or game._hidden_team(int(_flat_wrecks[id].team)):
			_flat_wrecks.erase(id)
	var remember_strikes := BLADE_BAR_SETTLE if _melee else 0.6
	for id in _strikes.keys():
		if now - float(_strikes[id].back().time) > remember_strikes:
			_strikes.erase(id)

func draw_effects(canvas: CanvasItem, view, game, now: float) -> void:
	if not _melee:
		draw_ordnance(canvas, view, game, now)
		var bounds_2d: Rect2 = game._camera_rect().grow(1.0)
		for blink: Dictionary in _blinks.values():
			if not game._hidden_team(int(blink.team)) and (bounds_2d.has_point(blink.from) or bounds_2d.has_point(blink.to)):
				Particle.draw_blink(canvas, view, blink.from, blink.to, now - float(blink.start))
	for wreck: Dictionary in _flat_wrecks.values():
		if not game._camera_rect().grow(_wreck_margin).has_point(wreck.pos) or game._hidden_team(int(wreck.team)):
			continue
		var phase := clampf((now - float(wreck.time)) / float(_actor_script.WRECK_DURATION), 0.0, 1.0)
		UnitArt.draw_protoss_walker(canvas, view.point(wreck.pos), view.pixels(_diameter(game.sim)) / 3.0, 1.0, _kind, wreck.heading, &"death", phase)

func draw_fallback(canvas: CanvasItem, center: Vector2, radius: float, opacity: float, unit: Dictionary, game, alpha: float) -> void:
	var now := render_time(game.sim, alpha)
	var pos := display_position(unit, alpha, game.sim.tick)
	var motion: Vector2 = unit.pos - display_position(unit, 0.0, game.sim.tick)
	var initial: float = _last_headings.get(unit.id, motion.angle() if not motion.is_zero_approx() else (0.0 if unit.team == 0 else PI))
	var step: Dictionary = _steps.get_or_add(unit.id, {"pos":pos, "phase":0.0, "heading":initial, "sample":now})
	var dt := clampf(now - float(step.sample), 0.0, 0.1)
	var aim := _aim(unit, game, pos, alpha) if motion.is_zero_approx() else motion.angle()
	var heading: float = step.heading
	if is_finite(aim):
		heading = rotate_toward(heading, aim, 4.0 * dt)
	var turn := absf(angle_difference(step.heading, heading))
	var action: StringName = &"idle"
	var phase := 0.0
	var has_blink := not _melee and _blinks.has(unit.id)
	if has_blink:
		action = &"skill"
		phase = clampf((now - float(_blinks[unit.id].start)) / Particle.BLINK_DURATION, 0.0, 1.0)
	elif not motion.is_zero_approx() or turn > 0.001:
		var charging := _melee and float(unit.get("charge_until_tick", 0)) > now * float(game.sim.rules.tick_rate)
		action = &"skill" if charging else &"move"
		var stride: float = Vanguard.CHARGE_STRIDE if charging else (Vanguard.STRIDE if _melee else Stalker.STRIDE)
		var traveled := pos.distance_to(step.pos) / _diameter(game.sim) if now - float(step.sample) <= 0.15 else 0.0
		step.phase = fposmod(float(step.phase) + (traveled + 0.26 * turn) / stride, 1.0)
		phase = step.phase
	step.pos = pos
	step.heading = heading
	step.sample = now
	var strikes: Array = _strikes.get(unit.id, [])
	for i in range(strikes.size() - 1, -1, -1):
		var shot: Dictionary = strikes[i]
		var age := now - float(shot.time)
		var duration: float = Vanguard.SLASH_DURATION if _melee else Stalker.SHOT_DURATION
		if age < 0 or age >= duration or has_blink:
			continue
		action = &"attack_alt" if not _melee and shot.side == 1 else &"attack"
		phase = age / duration
		if _melee:
			if shot.strike == 0:
				var offsets: Array = game.sim.catalog.vanguard.attack_modes[0].strike_offsets
				phase = minf(0.4999, 0.5 * age / float(offsets[1]))
			else:
				phase = 0.5 + 0.5 * phase
		heading = shot.heading
		break
	UnitArt.draw_protoss_walker(canvas, center, radius, opacity, _kind, heading, action, phase)
