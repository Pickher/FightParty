extends RefCounted
## 战场只把快照映射到现有六段动作。命中、范围和腐蚀酸均由战斗层结算。
const KIND := "assimilator_infector"
const RIG := "res://scripts/visuals/infector.gd"
const MODEL := "res://assets/models/assimilator_infector/assimilator_infector.glb"
const Liquid = preload("res://scripts/visuals/infector_liquid.gd")
var entries := {}
var _fallen := {}

func _remove(id: int) -> void:
	var actor = entries[id].actor
	actor.hide()
	actor.queue_free()
	entries.erase(id)

func reset() -> void:
	for id in entries.keys():_remove(id)
	_fallen.clear()

func observe(events: Array, before: Dictionary, game) -> void:
	for event in events:
		if event.type != "death":continue
		var old: Dictionary = before.get(event.id, {})
		if old.get("kind") != KIND or game._hidden_team(old.team):continue
		_fallen[event.id] = {"pos":event.pos, "team":old.team, "tick":game.sim.tick,
				"clip":"burn" if event.get("death_style") == "burn" else "death"}

func _entry(scene: Node3D, id: int, pos: Vector2, team: int, stats: Dictionary) -> Dictionary:
	if not entries.has(id):
		var actor = load(RIG).new()
		scene.add_child(actor)
		actor.setup()
		var scale: float = float(stats.size[0]) / actor.mesh_node.mesh.get_aabb().size.z
		# 预览的液滴剔除框只覆盖固定靶。战场还要覆盖射程末端。
		actor.liquid.drops.multimesh.custom_aabb = AABB(Vector3(-2.,-.5,-2.), Vector3(4.,3.5,4.+float(stats.attack_modes[0].range)/scale))
		entries[id] = {"actor":actor, "pos":pos, "heading":0. if team == 0 else PI, "scale":scale, "distance":0.}
	return entries[id]

func _place(entry: Dictionary, view) -> void:
	var actor = entry.actor
	actor.body.position.z = 0.
	actor.shadow.position.z = 0.
	var screen: Vector2 = view.point(entry.pos)
	var basis := Basis(Vector3.UP, PI*.5-float(entry.heading))
	actor.transform = Transform3D(basis.scaled(Vector3.ONE * view.pixels(entry.scale)), Vector3(screen.x,0.,screen.y))

## 把第一段液流落点对齐首个伤害周期。后续只循环持续出液段，直至战斗快照撤掉光束。
func _spray(entry: Dictionary, offset: Vector2, elapsed: float, period: float) -> void:
	var actor = entry.actor
	entry.heading = offset.angle()
	actor.liquid.aim_point = Vector3(0.,0.,offset.length() / float(entry.scale))
	var impact := Liquid.RELEASE + Liquid.TRAVEL
	var phase := lerpf(.49, impact, clampf(elapsed / period, 0., 1.))
	var hold := maxf(0., elapsed - period)
	if hold > 0.:
		phase = impact + (hold if hold < .84 else .24 + fposmod(hold - .24, .60))
	actor.sample("spit",phase)

func sync(scene: Node3D, units: Array, game, view, alpha: float) -> void:
	if units.is_empty() and entries.is_empty() and _fallen.is_empty():return
	if not ResourceLoader.exists(MODEL):return
	var sim = game.sim
	var rate := float(sim.rules.tick_rate)
	var frame := float(sim.tick) - 1. + alpha
	var stats: Dictionary = sim.catalog[KIND]
	var period := float(stats.attack_modes[0].delivery.tick_interval)
	var bounds: Rect2 = game._camera_rect().grow(2.5)
	var endpoints := {}
	for beam in sim.active_beams:
		if beam.mode != "acid_spray":continue
		if beam.target_id < 0:
			endpoints[beam.source_id] = beam.to
		else:
			var target: Dictionary = sim.by_id.get(beam.target_id, {})
			if not target.is_empty() and game._unit_visible(target, false):
				endpoints[beam.source_id] = target.prev.lerp(target.pos, alpha)
	var retained := {}
	for unit in units:
		var pos: Vector2 = unit.prev.lerp(unit.pos, alpha)
		if not bounds.has_point(pos) or not game._unit_visible(unit):continue
		retained[unit.id] = true
		var entry := _entry(scene, unit.id, pos, unit.team, stats)
		entry.distance += pos.distance_to(entry.pos) / float(entry.scale)
		entry.pos = pos
		var actor = entry.actor
		var motion: Vector2 = unit.pos - unit.prev
		var hit_age := (frame - float(unit.last_hit_tick)) / rate
		if endpoints.has(unit.id) and unit.has("spray_start_tick"):
			var elapsed := (frame - float(unit.spray_start_tick) + 1.) / rate
			_spray(entry, endpoints[unit.id] - pos, elapsed, period / maxf(.001, unit.attack_rate))
		elif not motion.is_zero_approx():
			entry.heading = motion.angle()
			actor.sample("move", float(entry.distance) * actor.PERIOD / actor.STEP)
		elif hit_age >= 0. and hit_age < .8:
			actor.sample("hit", hit_age)
		else:
			actor.sample("idle", frame / rate + float(unit.id)*.37)
		_place(entry, view)
	for id in _fallen.keys():
		var body: Dictionary = _fallen[id]
		var age := maxf(0., (frame - float(body.tick)) / rate)
		# 无延迟区域在下一个固定步结算。火焰仅切换尸体动作，范围命中圈仍由事件显示。
		var phase := age if body.clip == "burn" else maxf(0., Liquid.BURST + age - 1./rate)
		if phase >= (4.2 if body.clip == "burn" else 2.8):
			_fallen.erase(id)
			continue
		if not bounds.has_point(body.pos) or game._hidden_team(body.team):continue
		retained[id] = true
		var entry := _entry(scene, id, body.pos, body.team, stats)
		entry.pos = body.pos
		entry.actor.sample(body.clip, phase)
		_place(entry, view)
	for id in entries.keys():
		if not retained.has(id):_remove(id)
