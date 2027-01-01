extends RefCounted
## 出膛时固定方向和目标点。舰体被击毁、干扰或转向均不会改变在途冲击波。
const Line = preload("res://scripts/skills/services/line_service.gd")
const Weapon = preload("res://scripts/units/weapon_definition.gd")

static func launch(sim, ship: Dictionary, config: Dictionary, target_id: int, goal: Vector2, layer: String) -> void:
	var heading: Vector2 = Vector2.from_angle(ship.battery_heading) if ship.has("battery_heading") else ship.pos.direction_to(goal)
	var origin: Vector2 = ship.pos + heading * float(config.muzzle_offset)
	var direction := origin.direction_to(goal)
	if direction.is_zero_approx():direction = heading
	sim.gamma_waves.append({
		"source_id":ship.id, "team":ship.team, "kind":ship.kind, "cloaked":sim.is_cloaked(ship),
		"target_id":target_id, "layer":layer, "origin":origin, "prev":origin, "pos":origin, "goal":goal,
		"direction":direction, "distance":origin.distance_to(goal), "travelled":0.0,
		"radius":config.air_half_width, "extension":false, "intensity":1.0, "hit_ids":{},
		"config":config
	})

static func advance(sim, frame: Dictionary) -> void:
	if sim.gamma_waves.is_empty() and sim.gamma_blasts.is_empty():return
	var tick_start := float(sim.tick - 1) * float(frame.dt)
	while not sim.gamma_blasts.is_empty():
		var blast: Dictionary = sim.gamma_blasts.front()
		if tick_start < float(blast.born) + float(blast.duration):break
		sim.gamma_blasts.pop_front()
	if sim.gamma_waves.is_empty():return
	var active: Array[Dictionary] = []
	for wave in sim.gamma_waves:
		var step := float(wave.config.speed) * float(frame.dt)
		var distance := float(wave.distance)
		var start := float(wave.travelled)
		var finish := start + step
		if wave.layer == "ground":
			if finish >= distance:
				var fraction := (distance - start) / step
				_explode(sim, frame, wave, fraction, tick_start + fraction * float(frame.dt))
				continue
		else:
			# 一步可能跨过瞄准点。首段命中主目标才终止，否则用剩余步长推进衰减段。
			if not wave.extension:
				_sweep(sim, frame, wave, start, minf(finish,distance), step)
				if wave.hit_ids.has(wave.target_id):continue
			if finish >= distance:
				wave.extension = true
				if finish > distance:
					_sweep(sim, frame, wave, maxf(start,distance), minf(finish,2.0*distance), step)
				if finish >= 2.0 * distance:continue
				wave.intensity = 2.0 - finish / distance
		wave.prev = wave.pos
		wave.pos = wave.origin + wave.direction * finish
		wave.travelled = finish
		active.append(wave)
	sim.gamma_waves = active

## 以瞄准点为局部零点，使静止主目标恰好落在首段末端，避免浮点误差将其算入衰减段。
static func _sweep(sim, frame: Dictionary, wave: Dictionary, start: float, finish: float, step: float) -> void:
	var front := {"origin":wave.goal, "direction":wave.direction, "distance":start - wave.distance, "half_width":wave.radius}
	var middle: Vector2 = wave.origin + wave.direction * ((start + finish) * 0.5)
	var reach := Vector2((finish - start) * 0.5, wave.radius).length() + float(frame.motion_margin)
	var t0 := (start - float(wave.travelled)) / step
	var t1 := (finish - float(wave.travelled)) / step
	for enemy in sim.nearby_team(middle, reach, 1 - int(wave.team)):
		if wave.hit_ids.has(enemy.id) or sim.catalog[enemy.kind].layer != "air":continue
		var end: Vector2 = frame.moves.get(enemy.id,enemy.pos)
		var a: Vector2 = end if sim.teleports.has(enemy.id) else enemy.pos.lerp(end,t0)
		var b: Vector2 = end if sim.teleports.has(enemy.id) else enemy.pos.lerp(end,t1)
		var fraction := Line.crossing_fraction(front, a, b, finish - float(wave.distance))
		if fraction < 0.0:continue
		wave.hit_ids[enemy.id] = true
		var damage := float(wave.config.air_path_damage)
		if wave.extension:damage = wave.config.air_fade_damage
		elif enemy.id == wave.target_id:damage = wave.config.damage
		_hit(sim, frame.hits, wave, enemy, damage, a.lerp(b,fraction))

## 落点固定，所有地面目标（包括原目标）在实际抵达时按距爆心的距离分档。
static func _explode(sim, frame: Dictionary, wave: Dictionary, fraction: float, time: float) -> void:
	var radius := float(wave.config.splash_rings.back().radius)
	for enemy in sim.nearby_team(wave.goal, radius + float(frame.motion_margin), 1 - int(wave.team)):
		if sim.catalog[enemy.kind].layer != "ground":continue
		var pos: Vector2 = frame.moves.get(enemy.id,enemy.pos)
		if not sim.teleports.has(enemy.id):pos = enemy.pos.lerp(pos,fraction)
		var scale := Weapon.splash_damage_multiplier(wave.config, pos.distance_to(wave.goal))
		if scale > 0.0:_hit(sim, frame.hits, wave, enemy, float(wave.config.damage) * scale, pos)
	sim.melt_sludge(wave.goal, int(wave.config.melt_size))
	sim.gamma_blasts.append({"pos":wave.goal, "team":wave.team, "born":time, "duration":0.45, "radius":radius})

static func _hit(sim, hits: Dictionary, wave: Dictionary, enemy: Dictionary, damage: float, impact: Vector2) -> void:
	# 技能按固定数值穿甲，仍经过护盾、屏障与统一的本步伤害结算。
	var direct_id := int(wave.source_id) if enemy.id == wave.target_id else 0
	damage *= sim.queue_hit(hits, enemy, damage, false, true, 0.0, 1.0, direct_id, wave, null, wave.origin, impact)
	sim.damage_done[wave.team] += damage
	sim.events.append({"type":"attack_hit", "id":enemy.id, "kind":wave.kind, "team":wave.team,
		"source_id":wave.source_id, "strike":0, "mode":"gamma_wave", "amount":damage})
