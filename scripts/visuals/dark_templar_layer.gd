extends "res://scripts/visuals/protoss_walker_layer.gd"
## Shadow Stride supplies two map points. A contact contains only one scythe
## swing, even though both tips move during the attack.
const Actor = preload("res://scripts/visuals/dark_templar_actor.gd")
const Atlas = preload("res://scripts/visuals/dark_templar_sprites.gd")
const FX = preload("res://scripts/visuals/dark_templar_effects.gd")

class Sweep:
	const IMPACT_DURATION := Actor.SLASH_DURATION

var _frame := 0
var _teleports: Dictionary = {}
# Cosmetic choices never draw from the battle's random stream.
var _cut_rng := RandomNumberGenerator.new()
var _next_cut: Dictionary = {}

func _init() -> void:
	super("dark_templar", Actor, Actor.MODE, Sweep)
	_blink_duration = Actor.BLINK_DURATION
	_overlay_wrecks = true

func reset() -> void:
	super()
	_teleports = {}
	_next_cut.clear()

func event(data: Dictionary, before: Dictionary, game, clock: float) -> bool:
	if data.type in ["death", "expired"]:
		var id := int(data.id)
		_next_cut.erase(id)
		var old: Dictionary = before.get(id, {})
		if old.get("kind") != _kind:
			# A vanished enemy has no public snapshot. Discard any earlier
			# animation without retaining a location or spawning new effects.
			if old.is_empty() and (_blinks.has(id) or _last_headings.has(id) or _strikes.has(id)):
				_blinks.erase(id)
				return super({"type":"expired", "id":id}, before, game, clock)
			return false
		if data.type == "expired":
			_blinks.erase(id)
		elif int(old.team) != 0:
			# A blink and death can share a tick. Check detection at the final
			# position too, as the starting point might be the only one seen.
			var at_end := old.duplicate()
			at_end.pos = data.pos
			if not game._unit_visible(at_end):
				_blinks.erase(id)
				return super({"type":"expired", "id":id}, before, game, clock)
	elif data.get("kind") != _kind:
		return false
	elif data.type == "mobility":
		# Always own the event. A generic line would disclose both endpoints.
		if not game._hidden_team(int(data.team)):
			_record_blink(data, before, game)
		return true
	elif data.type == "attack":
		# Ignore a repeated launch even after its transient shot entry expires.
		var prior: Dictionary = _next_cut.get(data.source_id, {})
		if data.get("mode") == Actor.MODE and data.has("time") and not prior.is_empty() and data.time <= prior.last_time:
			return true
		if int(data.team) != 0:
			var old: Dictionary = before.get(data.source_id, {})
			if old.is_empty() or not game._unit_visible(old):
				return true
	return super(data, before, game, clock)

# Reserve the first cut once, even if its windup is cancelled or redrawn.
func _upcoming(id: int) -> int:
	if not _next_cut.has(id):
		_next_cut[id] = {"style":_cut_rng.randi_range(0, Actor.CUT_COUNT - 1), "last_time":-INF}
	return _next_cut[id].style

func _register(key: Array, data: Dictionary, source: Dictionary, side: int, origin: Vector2, direction: Vector2, sim) -> void:
	super(key, data, source, side, origin, direction, sim)
	var id := int(key[0])
	var style := _upcoming(id)
	shots[key].style = style
	_strikes[id].back().style = style
	# A nonzero offset selects uniformly among all other cuts, without retries.
	var step := _cut_rng.randi_range(1, Actor.CUT_COUNT - 1)
	_next_cut[id] = {"style":(style + step) % Actor.CUT_COUNT, "last_time":data.time}

# A Templar has a single delayed contact. While it is pending, follow its
# native time instead of raising the blade at the end of the prior cooldown.
func _index_preparations(game, diameter: float) -> void:
	_blade_count = 0
	var sim = game.sim
	var rate := float(sim.rules.tick_rate)
	var start := float(sim.tick - 1) / rate
	var end := float(sim.tick) / rate
	var pending := {}
	var sequences = sim.get("attack_sequences")
	for seq: Dictionary in sequences if sequences != null else []:
		if seq.weapon.get("id") != Actor.MODE or seq.next_strike != 0:
			continue
		var unit: Dictionary = sim.by_id.get(seq.source_id, {})
		var speed := float(unit.get("attack_rate", 1.0))
		if speed <= 0.0 or unit.is_empty() or seq.serial <= int(unit.get("attack_cancelled_through", -1)):
			continue
		var offsets: Array = seq.weapon.get("strike_offsets", [])
		var offset := float(offsets[0]) if not offsets.is_empty() else float(seq.weapon.attack_duration) / float(seq.count)
		var due := end + (float(seq.weapon.windup) + offset - float(seq.elapsed)) / speed
		if due - end <= Actor.PREP_DURATION:
			pending[seq.source_id] = {"time":due, "target_id":seq.target_id}
	# An event can already be queued while interpolation still shows its windup.
	for id in _strikes:
		var last: Dictionary = _strikes[id].back()
		if last.time > start:
			pending[id] = last
	var targets: Array[Dictionary] = [{}, {}]
	var stats: Dictionary = sim.catalog[_kind]
	var reach := float(stats.attack_modes[0].range) + float(stats.collision_radius)
	for id in pending:
		var unit: Dictionary = sim.by_id.get(id, {})
		if unit.get("kind") != _kind or unit.hp <= 0 or not game._unit_visible(unit):
			continue
		var cut: Dictionary = pending[id]
		var index := _blade_count
		_add_blade_window(game, unit, cut.target_id, 0, start, cut.time, cut.time, true, true,
			reach, rate, diameter, targets[unit.team])
		if _blade_count > index:
			# Queued contacts already own their cut. Only a visible new windup
			# needs to reserve one.
			_blade_windows[index].pose.style = cut.style if cut.has("style") else _upcoming(id)
	_blade_windows.resize(_blade_count)

func _prepare_actor(actor: Node3D, pose: Dictionary) -> void:
	actor.set_attack_preparation(pose.strike, pose.offset, pose.seconds, pose.style)

func _release_shot(id: int, shot: Dictionary, sim, now: float, diameter: float) -> void:
	if has_model(id):
		var entry: Dictionary = entries[id]
		var offset := (_goal(shot, sim, now) - Vector2(entry.pos)) / diameter
		entry.actor.fire_at(shot.side, offset, now - float(shot.release_time), shot.style)

func _blade_frame(id: int, now: float) -> Dictionary:
	var strikes: Array = _strikes.get(id, [])
	for i in range(strikes.size() - 1, -1, -1):
		var strike: Dictionary = strikes[i]
		var age := now - float(strike.time)
		if age >= 0.0 and age < Actor.SLASH_DURATION:
			return {"action":&"attack", "heading":strike.heading, "phase":age / Actor.SLASH_DURATION, "style":strike.style}
	var pose: Dictionary = _preparations.get(id, {})
	if pose.is_empty():
		return {}
	return {"action":&"prepare", "heading":Vector2(pose.offset).angle(),
		"phase":1.0 - float(pose.seconds) / Actor.PREP_DURATION, "style":pose.style}

func display_position(unit: Dictionary, alpha: float, tick: int) -> Vector2:
	# A previously hidden arrival may have no visual event or recorded origin.
	if _tick == tick and _teleports.has(unit.id):
		return unit.pos
	return super(unit, alpha, tick)

func _initial_heading(id: int, source: Dictionary) -> float:
	if _blinks.has(id) and _blinks[id].tick == _tick:
		return _blinks[id].heading
	if _teleports.has(id):
		return _last_headings.get(id, 0.0 if source.team == 0 else PI)
	return super(id, source)

func _sample_form(entry: Dictionary, unit: Dictionary, sim, now: float) -> void:
	entry.actor.set_cloaked(sim.is_cloaked(unit) and sim.tick >= int(unit.get("revealed_until_tick", 0)))
	super(entry, unit, sim, now)

func _create(id: int, source: Dictionary, pos: Vector2) -> bool:
	if not super(id, source, pos):
		return false
	if _steps.has(id):
		var step: Dictionary = _steps[id]
		entries[id].actor.set_sprite_pose(step.heading, &"move" if step.moving else &"idle", step.phase)
		entries[id].heading = step.heading
		_steps.erase(id)
	return true

func sync(game, view, dt: float, clock: float, alpha: float) -> void:
	if not game.sim.catalog.has(_kind):
		return
	_frame += 1
	var teleports = game.sim.get("teleports")
	_teleports = teleports if teleports is Dictionary else {}
	super(game, view, dt, clock, alpha)
	for id in _steps.keys():
		if _steps[id].frame != _frame:
			_steps.erase(id)

func _update_sprite(unit: Dictionary, game, pos: Vector2, diameter: float, dt: float, alpha: float) -> void:
	var id := int(unit.id)
	var initial := _initial_heading(id, unit)
	if not _steps.has(id):
		var step := {"pos":pos, "heading":initial, "phase":0.0}
		if has_model(id):
			var entry: Dictionary = entries[id]
			step.pos = entry.pos
			step.heading = entry.actor.heading
			step.phase = entry.actor.travel_phase()
		_steps[id] = step
	var pose: Dictionary = _steps[id]
	var moving: bool = unit.pos != _previous_position(unit)
	var aim := _aim(unit, game, pos, alpha)
	var heading := rotate_toward(pose.heading, aim if is_finite(aim) and not moving else initial, dt * Actor.TURN_RATE)
	var turn := absf(angle_difference(pose.heading, heading))
	var travel: float = pos.distance_to(pose.pos) / diameter
	pose.phase = fposmod(pose.phase + minf((travel + 0.22 * turn) / Actor.STRIDE, dt * Actor.WALK_RATE), 1.0)
	pose.merge({"pos":pos, "heading":heading, "moving":moving or turn > 0.001, "frame":_frame}, true)

func blade_bar_clearance(id: int, now: float) -> float:
	var blade := _blade_frame(id, now)
	if blade.is_empty():
		return 0.95
	var raised := smoothstep(0.0, 1.0, blade.phase) if blade.action == &"prepare" else 1.0 - smoothstep(0.42, 1.0, blade.phase)
	return lerpf(0.95, 1.45, raised)

func draw_fallback(canvas: CanvasItem, center: Vector2, diameter: float, opacity: float, unit: Dictionary, game, alpha: float) -> void:
	if not game._unit_visible(unit):
		return
	var now := render_time(game.sim, alpha)
	var pose: Dictionary = _steps.get(unit.id, {})
	var heading: float = pose.get("heading", _initial_heading(unit.id, unit))
	var action := &"move" if pose.get("moving", false) else &"idle"
	var phase := float(pose.phase) if action == &"move" else fposmod(now * Actor.BREATH_RATE / TAU, 1.0)
	var blade := _blade_frame(unit.id, now)
	if not blade.is_empty():
		heading = blade.heading
		action = blade.action
		phase = blade.phase
	elif _blinks.has(unit.id):
		action = &"blink"
		phase = clampf((now - float(_blinks[unit.id].start)) / Actor.BLINK_DURATION, 0.0, 1.0)
	Atlas.draw(canvas, center, diameter, opacity, heading, action, phase, blade.get("style", Actor.Cut.SWEEP))

func draw_effects(canvas: CanvasItem, view, game, now: float) -> void:
	if _blinks.is_empty() and _flat_wrecks.is_empty():
		return
	var diameter := _diameter(game.sim)
	var area: Rect2 = game._camera_rect().grow(_wreck_margin * diameter)
	for blink: Dictionary in _blinks.values():
		if not game._hidden_team(blink.team) and (area.has_point(blink.from) or area.has_point(blink.to)):
			FX.draw_blink(canvas, view, blink.from, blink.to, diameter, blink.heading, now - float(blink.start))
	for id in _flat_wrecks:
		var death: Dictionary = _flat_wrecks[id]
		if game._hidden_team(death.team) or not area.has_point(death.pos):
			continue
		var age := now - float(death.time)
		if age < 0.0 or age >= Actor.WRECK_DURATION:
			continue
		if not entries.has(id):
			Atlas.draw(canvas, view.point(death.pos), view.pixels(diameter), 1.0, death.heading, &"death", age / Actor.WRECK_DURATION)
		FX.draw_death(canvas, view, death.pos, diameter, death.heading, age, id)
