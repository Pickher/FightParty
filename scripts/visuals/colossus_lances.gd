extends RefCounted
## Both physical lances sweep the opening native wave's span on the same clock.
const Beam = preload("res://scripts/visuals/colossus_thermal_lance.gd")
const FIRST_FLASH := 0.12
const CLIP := &"Attack"

var shots: Dictionary = {}
var _cycles: Dictionary = {}
var _preparing: Dictionary = {}
var _previous: Dictionary = {}
var _time := -INF

func reset() -> void:
	shots.clear()
	_cycles.clear()
	_preparing.clear()
	_previous.clear()
	_time = -INF

# Only the approaching first strike can preheat the two lenses.
func _read_sequences(sim) -> void:
	_preparing.clear()
	var sequences = sim.get("attack_sequences")
	if sequences == null:
		return
	var tick_end := float(sim.tick) / float(sim.rules.tick_rate)
	for sequence in sequences:
		if sequence.kind != "colossus" or sequence.weapon.id != "thermal_lances" or int(sequence.next_strike) != 0:
			continue
		var source = sim.by_id.get(sequence.source_id)
		if source == null or float(source.get("hp", 1.0)) <= 0:
			continue
		var rate := float(source.get("attack_rate", 1.0))
		if rate <= 0:
			continue
		var weapon: Dictionary = sequence.weapon
		var offsets: Array = weapon.get("strike_offsets", [])
		var offset := float(offsets[0]) if not offsets.is_empty() else float(weapon.attack_duration) / float(sequence.count)
		var remaining := maxf(0.0, float(weapon.windup) + offset - float(sequence.elapsed)) / rate
		_preparing[sequence.source_id] = {"at":tick_end + remaining, "goal":sequence.goal, "target_id":sequence.target_id}

func _register(sim, wave: Dictionary, key: Vector3i) -> bool:
	var source: Dictionary = sim.by_id.get(key.x, {})
	var serial := int(source.get("attack_serial", -1))
	if key.z != 0:
		# A later damage wave is already represented by its round's paired sweep.
		# If the first strike never emitted, leave the ordinary native segment visible.
		return _cycles.has(key.x) and int(_cycles[key.x].serial) == serial
	var start := (float(wave.born) - 1.0) / float(sim.rules.tick_rate) + float(wave.get("launch_offset", 0.0))
	var duration := float(wave.length) / float(wave.speed)
	shots[key] = {"wave":wave, "start":start, "duration":duration}
	_cycles[key.x] = {"serial":serial, "start":start, "end":start + duration,
		"goal":wave.origin + wave.direction * float(wave.length) * 0.5}
	return true

func observe(sim, events: Array) -> Dictionary:
	var native = sim.get("attack_waves")
	if native == null:
		return {}
	_read_sequences(sim)
	for id in _cycles.keys():
		if not sim.by_id.has(id):
			_cycles.erase(id)
	var previous := _previous
	_previous = {}
	var by_tip := {}
	for wave in native:
		if wave.kind != "colossus" or wave.effect != "beam":
			continue
		var key := Vector3i(wave.source_id, wave.born, wave.strike)
		var owned: bool = previous[key].owned if previous.has(key) else _register(sim, wave, key)
		previous.erase(key)
		var record := {"wave":wave, "owned":owned}
		_previous[key] = record
		_index_segment(by_tip, record)
	# Removed native waves still emit one last segment at their updated end position.
	for record in previous.values():
		_index_segment(by_tip, record)
	var owners := {}
	for i in events.size():
		var event: Dictionary = events[i]
		if event.type != "line_attack" or event.get("kind") != "colossus" or event.get("effect") != "beam":
			continue
		var candidates: Array = by_tip.get(event.to, [])
		var segment: Vector2 = event.to - event.from
		for j in candidates.size():
			var record: Dictionary = candidates[j]
			var wave: Dictionary = record.wave
			if wave.team == event.team and wave.source == event.source and (segment.is_zero_approx() or segment.dot(wave.direction) > 0.0):
				if record.owned:
					owners[i] = int(wave.source_id)
				candidates.remove_at(j)
				break
	return owners

static func _index_segment(by_tip: Dictionary, record: Dictionary) -> void:
	var wave: Dictionary = record.wave
	var tip: Vector2 = wave.origin + wave.direction * float(wave.distance)
	if not by_tip.has(tip):
		by_tip[tip] = []
	by_tip[tip].append(record)

func advance(sim, alpha: float, dt: float) -> void:
	if shots.is_empty() and _cycles.is_empty() and _preparing.is_empty():
		return
	var now := (float(sim.tick) - 1.0 + alpha) / float(sim.rules.tick_rate)
	if sim.get("finished") == true:
		now = maxf(now, _time + dt)
	_time = maxf(now, _time)
	for key in shots.keys():
		var shot: Dictionary = shots[key]
		if _time >= float(shot.start) + float(shot.duration):
			shots.erase(key)

func aim(id: int, pos: Vector2, game) -> Vector2:
	var pending: Dictionary = _preparing.get(id, {})
	if not pending.is_empty():
		if pending.target_id > 0:
			var target: Dictionary = game.sim.by_id.get(pending.target_id, {})
			if target.is_empty() or not game._unit_visible(target):
				return Vector2.ZERO
		return pos.direction_to(pending.goal)
	var cycle: Dictionary = _cycles.get(id, {})
	if cycle.is_empty() or _time > float(cycle.end):
		return Vector2.ZERO
	return pos.direction_to(cycle.goal)

func pose(entry: Dictionary, id: int) -> void:
	var player: AnimationPlayer = entry.player
	var cycle: Dictionary = _cycles.get(id, {})
	var phase := _time - float(cycle.get("start", INF)) + FIRST_FLASH
	var pending: Dictionary = _preparing.get(id, {})
	if not pending.is_empty() and _time >= float(pending.at) - FIRST_FLASH:
		phase = minf(_time - float(pending.at) + FIRST_FLASH, FIRST_FLASH - 0.025)
	if phase < 0.0 or phase >= player.get_animation(CLIP).length:
		if player.is_playing():
			player.seek(0.0, true)
			player.stop(true)
		return
	if not player.is_playing():
		player.play(CLIP)
	player.seek(phase, true)

func sample(key: Vector3i, entries: Dictionary, side: int = 0) -> Dictionary:
	var shot: Dictionary = shots.get(key, {})
	var entry: Dictionary = entries.get(key.x, {})
	if shot.is_empty() or not entry.has("muzzles"):
		return {}
	var age := _time - float(shot.start)
	if age < 0.0 or age >= float(shot.duration):
		return {}
	var wave: Dictionary = shot.wave
	var reach := float(wave.length)
	var travel := minf(age * float(wave.speed), float(wave.distance))
	var direction: Vector2 = wave.direction
	var origin: Vector2 = wave.origin
	if side == 1:
		origin += direction * reach
		direction = -direction
	var muzzle: Node3D = entry.muzzles[side]
	var p := muzzle.global_position
	return {"muzzle_px":Vector2(p.x, p.z), "contact":origin + direction * travel,
		"direction":direction, "progress":travel / reach, "strike":side, "length":reach}

func draw(canvas: CanvasItem, view, game, entries: Dictionary) -> void:
	for key in shots:
		if game._hidden_team(int(shots[key].wave.team)):
			continue
		for side in 2:
			var ray := sample(key, entries, side)
			if not ray.is_empty():
				Beam.draw_beam(canvas, view, ray.muzzle_px, ray.contact, ray.direction, ray.progress, ray.strike, ray.length)
