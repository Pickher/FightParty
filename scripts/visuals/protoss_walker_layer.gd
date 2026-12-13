extends "res://scripts/visuals/tracked_projectile_layer.gd"
## Melee preparations and ranged shots follow native launch events. All walkers
## use a shared presentation clock, including those rendered from an atlas.
const Vanguard = preload("res://scripts/visuals/vanguard_actor.gd")
const Stalker = preload("res://scripts/visuals/stalker_actor.gd")
const Particle = preload("res://scripts/visuals/stalker_particle.gd")
const UnitArt = preload("res://scripts/unit_art.gd")
const Sprites = preload("res://scripts/visuals/protoss_walker_sprites.gd")
const RigBounds = preload("res://scripts/visuals/rig_bounds.gd")
const BLADE_BAR_SETTLE := 1.10

class Blades:
	const IMPACT_DURATION := Vanguard.SLASH_DURATION

# A sequence can cross a real contact during the renderer's current tick.
# Each window covers a single arm and keeps the exact sub-tick release time.
class BladeWindow:
	var id: int
	var start: float
	var end: float
	var contact: float
	var pos: Vector2
	var travel: Vector2
	var offset: Vector2
	var relative_travel: Vector2
	var reach: float
	var closing: float
	var confirmed: bool
	var approaching: bool
	var diameter: float
	var preparation_time: float
	var pose := {"strike":0, "offset":Vector2.ZERO, "seconds":0.0}

	func sample(now: float, alpha: float, area: Rect2, result: Dictionary) -> void:
		if now < start or now >= end or not area.has_point(pos + alpha * travel):
			return
		var seconds := contact - now
		if seconds < 0 or seconds > preparation_time:
			return
		if relative_travel != Vector2.ZERO:
			var direction := offset + alpha * relative_travel
			var gap := direction.length() - reach
			if gap > 0.0001:
				if not approaching:
					return
				var approach := gap / closing
				if approach > preparation_time or (confirmed and approach > seconds + 0.0001):
					return
				seconds = maxf(seconds, approach)
			elif gap - closing * seconds > 0.0001:
				return
			pose.offset = direction / diameter
		pose.seconds = seconds
		result[id] = pose

var _melee: bool
var _preparation_time := Vanguard.PREP_DURATION
var _blink_duration := Particle.BLINK_DURATION
var _overlay_wrecks := false
var _strikes: Dictionary = {}
var _preparations: Dictionary = {}
var _blade_count := 0
var _blade_windows: Array[BladeWindow] = []
var _blade_tick := -1
var _blade_area: Rect2
var _blade_hidden := false
var _blade_sample_area: Rect2
var _blade_sampled := -INF
var _blade_alpha := -1.0
var _charge_targets: Dictionary = {}
var _charge_tick := -1
static var _flat_ports: Array = []
static var _ports_loaded := false
var _blinks: Dictionary = {}
var _flat_wrecks: Dictionary = {}
var _anonymous_bolts: Dictionary = {} # Native projectile ID to delivery time.
var _steps: Dictionary = {}
var _sync_roster: Dictionary = {}
var _tick := -1

func _init(kind: String, melee_actor: GDScript = Vanguard, melee_mode: String = "psi_blades", melee_contact: GDScript = Blades) -> void:
	_has_sprite_fallback = true
	_melee = kind != "stalker"
	if _melee:
		super(kind, melee_mode, "ground", melee_actor, melee_contact, 2.5)
		_preparation_time = melee_actor.PREP_DURATION
	else:
		super(kind, "particle_disruptor", "both", Stalker, Particle, 2.5)
	# The Stalker's guns aim independently of its planted chassis.
	_turn_to_target_at_rest = _melee

func load_model() -> void:
	var path: String = _actor_script.RIG_PATH
	if ResourceLoader.exists(path):
		model = load(path) as PackedScene
		bounds = RigBounds.from_scene(model)

func reset() -> void:
	super()
	_strikes.clear()
	_preparations.clear()
	_blade_windows.clear()
	_blade_tick = -1
	_charge_targets.clear()
	_charge_tick = -1
	_blinks.clear()
	_flat_wrecks.clear()
	_anonymous_bolts.clear()
	_steps.clear()
	_tick = -1

# Mobility events give endpoints rather than a source ID. The movement system
# also supplies a set of the actual teleporting IDs, including same-tick deaths.
func _record_blink(data: Dictionary, before: Dictionary, game) -> bool:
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
		# Once the mover is gone or unobserved a generic line would disclose both endpoints.
		return seen or int(data.team) != 0
	var previous: Dictionary = before.get(match_id, {})
	var unit: Dictionary = game.sim.by_id.get(match_id, {})
	var arrival: Vector2 = unit.get("pos", data.to)
	if unit.is_empty():
		unit = previous.duplicate()
		unit.pos = arrival
	if not game._unit_visible(unit, false):
		return true
	var saw_departure: bool = not previous.is_empty() and game._unit_visible(previous, false)
	if game._hidden_team(int(data.team)):
		return not saw_departure # Only the anonymous effect is allowed for a visible, unknown side.
	var start := float(game.sim.tick - 1) / float(game.sim.rules.tick_rate)
	var facing: float = entries[match_id].actor.heading if has_model(match_id) else _last_headings.get(match_id, 0.0 if unit.team == 0 else PI)
	_blinks[match_id] = {"tick":game.sim.tick, "start":start, "from":data.from if saw_departure else arrival, "to":arrival, "team":data.team, "event":data, "heading":facing}
	_steps.erase(match_id)
	if has_model(match_id):
		entries[match_id].pos = arrival
		entries[match_id].actor.blink()
		entries[match_id].blink_at = start
	return true

func event(data: Dictionary, before: Dictionary, game, clock: float) -> bool:
	var type: String = data.type
	if _melee:
		# A batch can reveal, move or remove either the attacker or its target.
		# Build once after the batch, even if the render tick did not change.
		_blade_tick = -1
		_charge_tick = -1
	if type == "point_defense_intercept" and data.get("projectile_kind") == _kind:
		_anonymous_bolts.erase(data.projectile_id)
		return super(data, before, game, clock) # Preserve the drone's own intercept flash.
	if type == "mobility" and not _melee and data.get("kind") == _kind:
		return _record_blink(data, before, game)
	if type in ["death", "expired"]:
		var id := int(data.id)
		var source: Dictionary = before.get(id, {})
		var facing: float = _last_headings.get(id, 0.0 if int(data.get("team", 0)) == 0 else PI)
		var owned := super(data, before, game, clock)
		if type == "death" and source.get("kind") == _kind and (_overlay_wrecks or not entries.has(id)) and not _flat_wrecks.has(id) and game._unit_visible(source):
			if game._camera_rect().grow(_wreck_margin).has_point(data.pos):
				if _flat_wrecks.size() >= MAX_WRECKS:
					_flat_wrecks.erase(_flat_wrecks.keys()[0])
				_flat_wrecks[id] = {"pos":data.pos, "team":data.team, "heading":facing, "time":float(game.sim.tick - 1) / game.sim.rules.tick_rate}
		next_sides.erase(id)
		_steps.erase(id)
		_strikes.erase(id)
		_preparations.erase(id)
		return owned
	if type == "attack" and data.get("kind") == _kind and _weapons.has(data.get("mode")) and data.has("time"):
		var id := int(data.source_id)
		var source: Dictionary = _launch_source(id, data, before, game)
		if source.is_empty() or not game._unit_visible(source, false):
			return true # Suppress launch effects from an undetected walker.
		if game._hidden_team(int(data.team)) and not _melee:
			var key := [id, int(data.get("strike", 0)), float(data.time)]
			var native := _native_projectile(key, game.sim)
			if not native.is_empty():
				_anonymous_bolts[native.id] = native.impact_time
	return super(data, before, game, clock)

func show_native_projectile(projectile: Dictionary, _game) -> bool:
	return _anonymous_bolts.has(projectile.get("id", -1))

func _note_strike(data: Dictionary, side: int, source: Dictionary) -> bool:
	var events: Array = _strikes.get_or_add(int(data.source_id), [])
	for shot: Dictionary in events:
		if shot.time == data.time and shot.strike == data.strike:
			return false
	if events.size() >= 2:
		events.pop_front()
	events.append({"time":float(data.time), "strike":int(data.strike), "side":side,
		"target_id":int(data.get("target_id", source.get("attack_target_id", 0))), "serial":int(source.get("attack_serial", -1)), "heading":Vector2(data.from).direction_to(data.to).angle()})
	return true

# The first blade has zero native windup. A real pursuit or expiring cooldown
# can raise the guard. Only the contact event below may release a blade.
func _sample_preparations(game, now: float, alpha: float) -> void:
	var sim = game.sim
	if sim.get("finished") == true or not sim.catalog.has(_kind):
		_preparations.clear()
		_blade_tick = -1
		return
	var diameter := _diameter(sim)
	var area: Rect2 = game._camera_rect().grow(diameter * 2.0)
	var hidden: bool = game._hidden_team(1)
	if _blade_tick != int(sim.tick) or hidden != _blade_hidden or not _blade_area.encloses(area):
		_blade_tick = sim.tick
		_blade_hidden = hidden
		_blade_area = area.grow(diameter * 2.0)
		_blade_sampled = -INF
		_index_preparations(game, diameter)
	if now == _blade_sampled and alpha == _blade_alpha and area == _blade_sample_area:
		return
	_blade_sampled = now
	_blade_alpha = alpha
	_blade_sample_area = area
	_preparations.clear()
	for window in _blade_windows:
		window.sample(now, alpha, area, _preparations)

func _index_preparations(game, diameter: float) -> void:
	_blade_count = 0
	var targets: Array[Dictionary] = [{}, {}]
	var sim = game.sim
	var mode: Dictionary = sim.catalog[_kind].attack_modes[0]
	var rate := float(sim.rules.tick_rate)
	var tick_end := float(sim.tick) / rate
	var tick_start := float(sim.tick - 1) / rate
	var reach := float(mode.range) + float(sim.catalog[_kind].collision_radius)
	var sequences := {}
	var active_sequences = sim.get("attack_sequences")
	for seq: Dictionary in active_sequences if active_sequences != null else []:
		if seq.next_strike == 1 and seq.count > 1 and seq.weapon.get("id") == mode.id:
			sequences[seq.source_id] = seq
	for unit: Dictionary in sim.units:
		if unit.kind != _kind or unit.hp <= 0 or not game._unit_visible(unit):
			continue
		if not _blade_area.has_point(unit.prev) and not _blade_area.has_point(unit.pos) and not _blade_area.intersects(Rect2(unit.prev, Vector2.ZERO).expand(unit.pos), true):
			continue
		var speed := float(unit.get("attack_rate", 1.0))
		if speed <= 0:
			continue
		var start := tick_start
		var first_serial := -1
		for strike: Dictionary in _strikes.get(unit.id, []):
			if strike.time > start:
				_add_blade_window(game, unit, strike.target_id, strike.strike, start, strike.time,
					strike.time, true, true, reach, rate, diameter, targets[unit.team])
				start = strike.time
			if strike.strike == 0:
				first_serial = strike.serial
		var seq: Dictionary = sequences.get(unit.id, {})
		if not seq.is_empty() and first_serial == int(seq.serial) and first_serial == int(unit.get("attack_serial", -1)) and first_serial > int(unit.get("attack_cancelled_through", -1)):
			var due := tick_end + (float(seq.weapon.strike_offsets[1]) + float(seq.weapon.windup) - float(seq.elapsed)) / speed
			if due - tick_end <= _preparation_time and due >= start:
				_add_blade_window(game, unit, seq.target_id, 1, start, INF, due, true, true, reach, rate, diameter, targets[unit.team])
			continue
		var cooldown := float(unit.get("cooldown", 0.0))
		if unit.get("attack_phase", "idle") in ["firing", "backswing"]:
			cooldown = float(unit.get("attack_phase_left", 0.0)) + float(unit.get("attack_interval", mode.interval))
		if cooldown / speed > _preparation_time:
			continue
		var target_id := int(unit.get("locked_target_id", 0))
		if target_id == 0:
			target_id = int(unit.get("engage_id", 0))
		if target_id == 0:
			target_id = mini(0, int(unit.get("attack_target_id", 0)))
		if target_id == 0 and int(unit.get("charge_until_tick", 0)) >= int(sim.tick) and int(unit.get("charge_until_tick", 0)) > 0:
			target_id = _charge_target_id(game, unit, mode)
		if target_id != 0:
			_add_blade_window(game, unit, target_id, 0, start, INF, tick_end + cooldown / speed,
				false, cooldown > 0.0, reach, rate, diameter, targets[unit.team])
	_blade_windows.resize(_blade_count)

func _add_blade_window(game, unit: Dictionary, target_id: int, side: int, start: float, end: float,
		contact: float, confirmed: bool, may_hold: bool, blade_reach: float, rate: float, diameter: float,
		targets: Dictionary) -> void:
	if not targets.has(target_id):
		targets[target_id] = _preparation_target(game, unit, target_id)
	var target: Dictionary = targets[target_id]
	if target.is_empty():
		return
	var offset: Vector2 = target.prev - unit.prev
	var final_offset: Vector2 = target.pos - unit.pos
	var reach := blade_reach + float(target.radius)
	var closing := (offset.length() - final_offset.length()) * rate
	# An idle, stationary pair with no pending hit or cooldown never raises
	# a blade. Cull it once instead of testing both units every display frame.
	if (not may_hold and closing <= 0.001) or (offset == final_offset and offset.length() - reach > 0.0001):
		return
	if _blade_count == _blade_windows.size():
		_blade_windows.append(BladeWindow.new())
	var window := _blade_windows[_blade_count]
	_blade_count += 1
	window.id = unit.id
	window.start = start
	window.end = end
	window.contact = contact
	window.pos = unit.prev
	window.travel = Vector2(unit.pos) - window.pos
	window.offset = offset
	window.relative_travel = final_offset - offset
	window.reach = reach
	window.closing = closing
	window.approaching = closing > 0.001 and not game.sim.teleports.has(unit.id) and not game.sim.teleports.has(target_id)
	window.confirmed = confirmed
	window.diameter = diameter
	window.preparation_time = _preparation_time
	window.pose.strike = side
	window.pose.offset = offset / diameter

# A charge started immediately after deployment may have no engagement ID
# yet. The native charge moves straight toward its target. Only a unique,
# visible opponent on that line can supply a guard pose.
func _charge_target_id(game, unit: Dictionary, mode: Dictionary) -> int:
	var sim = game.sim
	var motion: Vector2 = unit.pos - unit.prev
	if motion.is_zero_approx() or sim.teleports.has(unit.id) or not sim is Object or not sim.has_method("visible_enemies_near"):
		return 0
	if _charge_tick != int(sim.tick):
		_charge_targets.clear()
		_charge_tick = int(sim.tick)
	if _charge_targets.has(unit.id):
		return int(_charge_targets[unit.id])
	var reach := float(mode.range) + float(sim.catalog[_kind].collision_radius)
	var stride := motion.length() * float(sim.rules.tick_rate) * _preparation_time
	var candidates: Array = sim.visible_enemies_near(unit.pos, reach + float(sim.max_body_radius) + stride, int(unit.team))
	var found := 0
	for candidate: Dictionary in candidates:
		var direction: Vector2 = candidate.prev - unit.prev
		if motion.normalized().dot(direction.normalized()) < 0.995:
			continue
		var target := _preparation_target(game, unit, int(candidate.id))
		if target.is_empty() or Vector2(unit.pos).distance_to(target.pos) > reach + float(target.radius) + stride:
			continue
		if found != 0:
			found = 0
			break
		found = int(candidate.id)
	_charge_targets[unit.id] = found
	return found

func _concealed(unit: Dictionary, game, observer: int) -> bool:
	var cloaked: bool = unit.get("cloaked", false) or int(unit.get("cloak_field_until_tick", 0)) > int(game.sim.tick)
	return cloaked and not game.sim.is_visible_to(observer, unit)

func _preparation_target(game, unit: Dictionary, id: int) -> Dictionary:
	if id == 0 or game._hidden_team(1 - int(unit.team)):
		return {}
	if id < 0:
		var base: Vector2 = game.sim.base_pos(1 - int(unit.team))
		return {"pos":base, "prev":base, "radius":float(game.sim.rules.layout.base_radius)}
	var target: Dictionary = game.sim.by_id.get(id, {})
	if target.is_empty() or target.team == unit.team or target.hp <= 0:
		return {}
	var stats: Dictionary = game.sim.catalog[target.kind]
	if not stats.get("targetable_layers", [stats.get("layer", "ground")]).has("ground"):
		return {}
	if not game._unit_visible(target) or (int(unit.team) != 0 and _concealed(target, game, int(unit.team))):
		return {}
	return {"pos":target.pos, "prev":target.prev, "radius":float(stats.collision_radius)}

# Keep the bars clear of a raised blade through consecutive cuts. The same
# contact clock drives the 3D actor, the atlas and this offset while paused.
func blade_bar_clearance(id: int, now: float) -> float:
	var pose: Dictionary = _preparations.get(id, {})
	var lift := 0.0 if pose.is_empty() else 0.65 * smoothstep(0.0, 1.0, 1.0 - float(pose.seconds) / _preparation_time)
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

# These sockets are sampled alongside the layered sprite, including the live
# muzzle position after recoil. Both indices follow the atlas's world headings.
func _flat_socket(step: Dictionary, aim_heading: float, side: int) -> Transform2D:
	var body_heading: float = step.heading
	if not _ports_loaded:
		_ports_loaded = true
		if FileAccess.file_exists(Sprites.STALKER_PORTS):
			var ports = JSON.parse_string(FileAccess.get_file_as_string(Sprites.STALKER_PORTS))
			if ports is Array and ports.size() == Sprites.DIRECTIONS:
				_flat_ports = ports
	if _flat_ports.is_empty():
		return Transform2D(aim_heading, Vector2.ZERO)
	var body_bin := posmod(roundi(body_heading * Sprites.DIRECTIONS / TAU), Sprites.DIRECTIONS)
	var aim_bin := posmod(roundi(aim_heading * Sprites.DIRECTIONS / TAU), Sprites.DIRECTIONS)
	var port: Array = _flat_ports[body_bin][aim_bin][side]
	var mount := Sprites.stalker_mount(body_heading, step.action, step.phase, step.settle_age)
	return mount * Transform2D(atan2(port[3], port[2]), Vector2(port[0], port[1]))

func _initial_heading(id: int, source: Dictionary) -> float:
	var step: Dictionary = _steps.get(id, {})
	if not _melee and not step.is_empty() and _presented_at - float(step.sample) <= 0.15:
		return step.heading
	return super(id, source)

func _remove(id: int) -> void:
	if not _melee and _sync_roster.has(id) and has_model(id):
		var entry: Dictionary = entries[id]
		# The sprite inherits the actual stance at the 3D limit, even if
		# the chassis was only halfway through a turn when it was culled.
		var settled: float = entry.actor.stride_stop_age
		_steps[id] = {"pos":entry.pos, "heading":entry.actor.heading, "travel_heading":entry.heading,
			"phase":entry.actor.walk_phase, "aim":entry.actor.gun_heading, "sample":_presented_at,
			"action":&"idle", "settle_age":0.0}
		if is_finite(settled):
			_steps[id].action = &"move" if is_zero_approx(settled) else &"settle"
			_steps[id].settle_age = settled
			_steps[id].last_step = _presented_at - settled
	super(id)

func _register(key: Array, data: Dictionary, source: Dictionary, side: int, origin: Vector2, direction: Vector2, sim) -> void:
	super(key, data, source, int(data.strike) if _melee else side, origin, direction, sim)
	_note_strike(data, side, source)
	if not _melee:
		shots[key].aim_offset = (Vector2(data.to) - origin) / _diameter(sim)
	if not _melee and not has_model(int(key[0])):
		var step: Dictionary = _steps.get(key[0], {}).duplicate()
		var diameter := _diameter(sim)
		var motion := Vector2(source.pos) - display_position(source, 0.0, sim.tick)
		_sample_stalker_gait(step, source, origin, motion, float(data.time), diameter)
		var socket := _flat_socket(step, direction.angle(), side)
		shots[key].origin = origin + socket.origin * diameter
		shots[key].direction = socket.x.normalized()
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
	elif created and _steps.has(id):
		var step: Dictionary = _steps[id]
		if step.has("action") and _presented_at - float(step.sample) <= 0.15:
			var actor = entries[id].actor
			entries[id].pos = step.pos
			actor.restore_sprite_pose(step.action, step.phase, step.settle_age, step.get("aim", step.heading))
			# Restore recoil only. A released bolt keeps the trajectory it
			# started from the sprite muzzle, even after promotion.
			for strike: Dictionary in _strikes.get(id, []):
				var age := _presented_at - float(strike.time)
				var shot: Dictionary = shots.get([id, strike.strike, strike.time], {})
				if age >= 0.0 and age < Stalker.SHOT_DURATION and shot.get("released", false):
					actor.fire_at(Stalker.MODE, shot.aim_offset, age, int(strike.side))
	return created

func _sample_form(entry: Dictionary, unit: Dictionary, sim, now: float) -> void:
	if _melee:
		if _kind == "vanguard":
			entry.actor.set_charging(float(unit.get("charge_until_tick", 0)) > now * float(sim.rules.tick_rate))
		var pose: Dictionary = _preparations.get(unit.id, {})
		if pose.is_empty():
			entry.actor.set_attack_preparation(-1, Vector2.ZERO, 0.0)
		else:
			_prepare_actor(entry.actor, pose)
	if _blinks.has(unit.id):
		var start: float = _blinks[unit.id].start
		var age := now - start
		if age >= 0 and age < _blink_duration and entry.get("blink_at", -1.0) != start:
			entry.actor.blink(age)
			entry.blink_at = start

func _prepare_actor(actor: Node3D, pose: Dictionary) -> void:
	actor.set_attack_preparation(pose.strike, pose.offset, pose.seconds)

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
	if _melee:
		_sample_preparations(game, render_time(game.sim, alpha), alpha)
	else:
		_sync_roster = game.sim.by_id
	super(game, view, dt, clock, alpha)
	if not _melee:
		_sync_roster = {}
	var now := render_time(game.sim, alpha)
	for id in _anonymous_bolts.keys():
		if now >= float(_anonymous_bolts[id]):
			_anonymous_bolts.erase(id)
	for id in _blinks.keys():
		var live: Dictionary = game.sim.by_id.get(id, {})
		if now - float(_blinks[id].start) >= _blink_duration or game._hidden_team(int(_blinks[id].team)) or (not live.is_empty() and not game._unit_visible(live)):
			_blinks.erase(id)
	for id in _flat_wrecks.keys():
		if now - float(_flat_wrecks[id].time) >= float(_actor_script.WRECK_DURATION) or game._hidden_team(int(_flat_wrecks[id].team)):
			_flat_wrecks.erase(id)
	var remember_strikes := BLADE_BAR_SETTLE if _melee else 0.6
	for id in _strikes.keys():
		var last: Dictionary = _strikes[id].back()
		if now - float(last.time) <= remember_strikes:
			continue
		if _melee and last.strike == 0:
			var source: Dictionary = game.sim.by_id.get(id, {})
			if source.get("attack_phase") == "firing" and source.get("attack_serial") == last.serial and last.serial > int(source.get("attack_cancelled_through", -1)):
				continue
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
	if not game._unit_visible(unit):
		return
	var now := render_time(game.sim, alpha)
	var pos := display_position(unit, alpha, game.sim.tick)
	var motion: Vector2 = unit.pos - display_position(unit, 0.0, game.sim.tick)
	if not _melee:
		_draw_stalker_fallback(canvas, center, radius, opacity, unit, game, alpha, now, pos, motion)
		return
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
	if not motion.is_zero_approx() or turn > 0.001:
		var charging := float(unit.get("charge_until_tick", 0)) > now * float(game.sim.rules.tick_rate)
		action = &"skill" if charging else &"move"
		var stride: float = Vanguard.CHARGE_STRIDE if charging else Vanguard.STRIDE
		var traveled := pos.distance_to(step.pos) / _diameter(game.sim) if now - float(step.sample) <= 0.15 else 0.0
		step.phase = fposmod(float(step.phase) + (traveled + 0.26 * turn) / stride, 1.0)
		phase = step.phase
	step.pos = pos
	step.heading = heading
	step.sample = now
	var blade := _blade_frame(unit.id, now)
	if not blade.is_empty():
		action = blade.action
		phase = blade.phase
		heading = blade.heading
	UnitArt.draw_protoss_walker(canvas, center, radius, opacity, _kind, heading, action, phase)

# The release uses a copy of exactly the same stride sample as the sprite.
# Sampling an in-between native launch must not advance the displayed legs.
func _sample_stalker_gait(step: Dictionary, unit: Dictionary, pos: Vector2, motion: Vector2,
		now: float, diameter: float) -> void:
	if step.is_empty():
		var heading: float = _last_headings.get(unit.id, motion.angle() if not motion.is_zero_approx() else (0.0 if unit.team == 0 else PI))
		step.merge({"heading":heading, "travel_heading":heading, "phase":0.0, "sample":now, "pos":pos})
	var elapsed: float = now - float(step.sample)
	var dt := clampf(elapsed, 0.0, 0.1)
	if not motion.is_zero_approx():
		step.travel_heading = motion.angle()
	var heading := rotate_toward(float(step.heading), float(step.travel_heading), 4.4 * dt)
	var turn := absf(angle_difference(step.heading, heading))
	if not motion.is_zero_approx() or turn > 0.001:
		var distance := pos.distance_to(step.pos) / diameter if elapsed <= 0.15 else 0.0
		step.phase = fposmod(float(step.phase) + (distance + 0.43 * turn) / Stalker.STRIDE, 1.0)
		step.last_step = now
		step.action = &"move"
	else:
		step.action = &"settle" if step.has("last_step") else &"idle"
	step.settle_age = maxf(0.0, now - float(step.get("last_step", now)))
	step.pos = pos
	step.heading = heading
	step.sample = now

func _draw_stalker_fallback(canvas: CanvasItem, center: Vector2, radius: float, opacity: float,
		unit: Dictionary, game, alpha: float, now: float, pos: Vector2, motion: Vector2) -> void:
	var step: Dictionary = _steps.get_or_add(unit.id, {})
	var dt := clampf(now - float(step.get("sample", now)), 0.0, 0.1)
	_sample_stalker_gait(step, unit, pos, motion, now, _diameter(game.sim))
	if _blinks.has(unit.id):
		var blink_phase := clampf((now - float(_blinks[unit.id].start)) / _blink_duration, 0.0, 1.0)
		UnitArt.draw_protoss_walker(canvas, center, radius, opacity, _kind, step.heading, &"skill", blink_phase)
		return
	var aim := _aim(unit, game, pos, alpha)
	var gun_heading := rotate_toward(float(step.get("aim", step.heading)), aim if is_finite(aim) else float(step.heading), 6.5 * dt)
	var side := -1
	var shot_phase := 0.0
	var strikes: Array = _strikes.get(unit.id, [])
	for i in range(strikes.size() - 1, -1, -1):
		var shot: Dictionary = strikes[i]
		var age := now - float(shot.time)
		if age >= 0.0 and age < Stalker.SHOT_DURATION:
			gun_heading = shot.heading
			shot_phase = age / Stalker.SHOT_DURATION
			side = shot.side
			break
	step.aim = gun_heading
	Sprites.draw_stalker(canvas, center, radius * 3.0, opacity, step.heading, step.action, step.phase,
		gun_heading, side, shot_phase, step.settle_age)

func _blade_frame(id: int, now: float) -> Dictionary:
	var pose: Dictionary = _preparations.get(id, {})
	var strikes: Array = _strikes.get(id, [])
	for i in range(strikes.size() - 1, -1, -1):
		var shot: Dictionary = strikes[i]
		var age := now - float(shot.time)
		if age < 0.0:
			continue
		if shot.strike == 0 and pose.get("strike", -1) == 1:
			# Compress or stretch the first half of the combination to the
			# actual time between contacts, including modified attack rates.
			var fraction := age / maxf(0.0001, age + float(pose.seconds))
			return {"action":&"attack", "phase":minf(0.4999, 0.5 * fraction), "heading":shot.heading}
		if age < _actor_script.SLASH_DURATION:
			var phase: float = age / _actor_script.SLASH_DURATION
			if shot.strike == 0:
				return {"action":&"attack_single", "phase":phase, "heading":shot.heading}
			return {"action":&"attack", "phase":0.5 + 0.5 * phase, "heading":shot.heading}
	if pose.get("strike", -1) == 0:
		return {"action":&"prepare", "phase":1.0 - float(pose.seconds) / _preparation_time, "heading":Vector2(pose.offset).angle()}
	return {}
