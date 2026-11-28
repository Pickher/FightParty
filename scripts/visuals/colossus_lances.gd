extends RefCounted
## Read native transverse waves. Each strike drives one physical lance along its fixed sweep.
const Beam = preload("res://scripts/visuals/colossus_thermal_lance.gd")
const FIRST_FLASH := 0.12
const SECOND_FLASH := 0.32
const CLIP := &"Attack"

var shots: Dictionary = {}
var _cycles: Dictionary = {}
var _preparing: Dictionary = {}
var _previous: Array = []
var _time := -INF

func reset() -> void:
	shots.clear()
	_cycles.clear()
	_preparing.clear()
	_previous.clear()
	_time = -INF

# Sequence progress is in weapon time, while wave speeds are in map time.
# Only preview the next scheduled strike. Its absence or cancellation can never create a beam.
func _read_sequences(sim) -> void:
	_preparing.clear()
	var sequences = sim.get("attack_sequences")
	if sequences == null:
		return
	var tick_end := float(sim.tick) / float(sim.rules.tick_rate)
	for sequence in sequences:
		if sequence.kind != "colossus" or sequence.weapon.id != "thermal_lances":
			continue
		var source = sim.by_id.get(sequence.source_id)
		if source == null or float(source.get("hp", 1.0)) <= 0:
			continue
		var rate := float(source.get("attack_rate", 1.0))
		var strike := int(sequence.next_strike)
		if rate <= 0 or strike not in [0, 1]:
			continue
		var weapon: Dictionary = sequence.weapon
		var offsets: Array = weapon.get("strike_offsets", [])
		var offset := float(offsets[strike]) if strike < offsets.size() else float(weapon.attack_duration) * (strike + 1) / float(sequence.count)
		var remaining := maxf(0.0, float(weapon.windup) + offset - float(sequence.elapsed)) / rate
		_preparing[sequence.source_id] = {"strike":strike, "at":tick_end + remaining, "goal":sequence.goal}

func observe(sim, events: Array) -> Dictionary:
	var native = sim.get("attack_waves")
	if native == null:
		return {}
	_read_sequences(sim)
	var active: Array = []
	for wave in native:
		if wave.kind == "colossus" and wave.effect == "beam":
			active.append(wave)
	var by_tip := {}
	var seen := {}
	# The previous references include a wave removed after its final advance.
	for wave in _previous + active:
		var key := Vector3i(wave.source_id, wave.born, wave.strike)
		if seen.has(key):
			continue
		seen[key] = true
		if not shots.has(key):
			var start := (float(wave.born) - 1.0) / float(sim.rules.tick_rate) + float(wave.get("launch_offset", 0.0))
			var duration := float(wave.length) / float(wave.speed)
			shots[key] = {"wave":wave, "start":start, "duration":duration}
			var previous: Dictionary = _cycles.get(key.x, {})
			if key.z == 0 or previous.is_empty() or is_finite(float(previous.second)):
				previous = {"first":INF, "second":INF}
				_cycles[key.x] = previous
			if key.z == 0:
				previous.first = start
			else:
				previous.second = start
			previous.goal = wave.origin + wave.direction * float(wave.length) * 0.5
			previous.aim_until = start + duration
		var tip: Vector2 = wave.origin + wave.direction * float(wave.distance)
		if not by_tip.has(tip):
			by_tip[tip] = []
		by_tip[tip].append(wave)
	_previous = active
	var owners := {}
	for i in events.size():
		var event: Dictionary = events[i]
		if event.type != "line_attack" or event.get("kind") != "colossus" or event.get("effect") != "beam":
			continue
		var candidates: Array = by_tip.get(event.to, [])
		for j in candidates.size():
			var wave: Dictionary = candidates[j]
			if wave.team == event.team and wave.source == event.source and (Vector2(event.to)-Vector2(event.from)).dot(wave.direction) > 0.0:
				owners[i] = int(wave.source_id)
				candidates.remove_at(j)
				break
	return owners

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
	for id in _cycles.keys():
		if not sim.by_id.has(id) or _time >= float(_cycles[id].aim_until) + 1.0:
			_cycles.erase(id)

func aim(id: int, pos: Vector2) -> Vector2:
	var pending: Dictionary = _preparing.get(id, {})
	if not pending.is_empty():
		return pos.direction_to(pending.goal)
	var cycle: Dictionary = _cycles.get(id, {})
	if cycle.is_empty() or _time > float(cycle.aim_until):
		return Vector2.ZERO
	return pos.direction_to(cycle.goal)

# Cache the authored rotation and heat tracks once per instance. The native two waves can
# fire at a different spacing, or the second can be canceled after the first has left.
static func bind_arms(player: AnimationPlayer, muzzles: Array) -> Array:
	var clip := player.get_animation(CLIP)
	var rig_root := player.get_node(player.root_node)
	var arms := []
	for muzzle: Node3D in muzzles:
		var focus := muzzle.get_parent_node_3d()
		var heat := focus.get_node_or_null("Heat" + str(muzzle.name).right(1)) as Node3D
		if heat == null:
			return []
		var rotation := clip.find_track(rig_root.get_path_to(focus), Animation.TYPE_ROTATION_3D)
		var scale_track := clip.find_track(rig_root.get_path_to(heat), Animation.TYPE_SCALE_3D)
		if rotation < 0 or scale_track < 0:
			return []
		arms.append({"focus":focus, "heat":heat, "rotation":rotation, "scale_track":scale_track})
	return arms

func pose(entry: Dictionary, id: int) -> void:
	var player: AnimationPlayer = entry.player
	var clip := player.get_animation(CLIP)
	var cycle: Dictionary = _cycles.get(id, {})
	var pending: Dictionary = _preparing.get(id, {})
	var first := float(cycle.get("first", INF))
	var second := float(cycle.get("second", INF))
	if not pending.is_empty():
		if pending.strike == 0 and _time >= float(pending.at) - FIRST_FLASH:
			first = pending.at
			second = INF
		elif pending.strike == 1:
			second = pending.at
	# An unreleased lens may preheat, but never sample its full discharge before the wave exists.
	var t_right := _time - first + FIRST_FLASH
	var t_left := _time - second + SECOND_FLASH
	if not pending.is_empty() and pending.strike == 0 and first == float(pending.at):
		t_right = minf(t_right, FIRST_FLASH - 0.025)
	elif not pending.is_empty() and pending.strike == 1:
		t_left = minf(t_left, SECOND_FLASH - 0.025)
	var body := t_right
	var second_preheat := is_finite(second) and _time >= second - FIRST_FLASH
	if _time >= second or (second_preheat and (not is_finite(first) or t_right >= clip.length)):
		body = t_left
	if body < 0.0 or body >= clip.length:
		if player.is_playing():
			player.seek(0.0, true)
			player.stop(true)
		return
	if not player.is_playing():
		player.play(CLIP)
	player.seek(body, true)
	var arm_times := [t_right, t_left]
	for side in 2:
		var time := clampf(arm_times[side], 0.0, clip.length)
		if is_equal_approx(time, body):
			continue
		var arm: Dictionary = entry.arms[side]
		arm.focus.quaternion = clip.rotation_track_interpolate(arm.rotation, time)
		arm.heat.scale = clip.scale_track_interpolate(arm.scale_track, time)

func sample(key: Vector3i, entries: Dictionary) -> Dictionary:
	var shot: Dictionary = shots.get(key, {})
	var entry: Dictionary = entries.get(key.x, {})
	if shot.is_empty() or entry.is_empty() or not entry.has("muzzles"):
		return {}
	var age := _time - float(shot.start)
	if age < 0.0 or age >= float(shot.duration):
		return {}
	var wave: Dictionary = shot.wave
	var travel := minf(age * float(wave.speed), float(wave.distance))
	var muzzle: Node3D = entry.muzzles[posmod(key.z, 2)]
	var p := muzzle.global_position
	return {"muzzle_px":Vector2(p.x, p.z), "contact":wave.origin+wave.direction*travel,
		"direction":wave.direction, "progress":travel/float(wave.length), "strike":key.z, "length":wave.length}

func draw(canvas: CanvasItem, view, game, entries: Dictionary) -> void:
	for key in shots:
		if game._hidden_team(int(shots[key].wave.team)):
			continue
		var ray := sample(key, entries)
		if not ray.is_empty():
			Beam.draw_beam(canvas, view, ray.muzzle_px, ray.contact, ray.direction, ray.progress, ray.strike, ray.length)
