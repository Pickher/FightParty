extends RefCounted
## A projection belongs to its caster. Its position is published by Psionic Transfer.
const Candidates = preload("res://scripts/visuals/view_candidates.gd")
const Actor = preload("res://scripts/visuals/adept_actor.gd")
const Sprites = preload("res://scripts/visuals/adept_tempest_sprites.gd")
const FX = preload("res://scripts/visuals/adept_tempest_effects.gd")
const MAX_MODELS := 8
var entries: Dictionary = {}
var launches: Dictionary = {}
var arrivals: Dictionary = {}

func reset() -> void:
	for id in entries.keys():
		_remove(id)
	launches.clear()
	arrivals.clear()

func _remove(id: int) -> void:
	entries[id].actor.hide()
	entries[id].actor.queue_free()
	entries.erase(id)

func observe(game, before: Dictionary) -> void:
	var sim = game.sim
	var now := float(sim.tick - 1) / float(sim.rules.tick_rate)
	var teleports = sim.get("teleports")
	for unit in Candidates.units(game):
		if unit.kind != "adept" or not game._unit_visible(unit):
			continue
		var old: Dictionary = before.get(unit.id, {})
		var started: bool = unit.has("shade_position") and not old.has("shade_position")
		if started and old.is_empty():
			started = Vector2(unit.shade_previous).is_equal_approx(unit.prev)
		var arrived: bool = teleports is Dictionary and teleports.has(unit.id) and not unit.has("shade_position")
		if arrived and not old.has("shade_position"):
			# At close range a support shade can launch and arrive in the same tick.
			# An unrelated forced displacement also sets teleports, but leaves this skill alone.
			var skill: Dictionary = unit.get("skill_states", {}).get("psionic_transfer", {})
			arrived = (old.has("launch_tick") and int(old.launch_tick) <= sim.tick and not skill.has("launch_tick")) or int(skill.get("ready_tick", 0)) > int(old.get("ready_tick", 0))
			started = arrived
		if started:
			launches[unit.id] = {"time":now, "from":unit.get("shade_previous", unit.prev)}
		if arrived:
			arrivals[unit.id] = {"time":now, "tick":sim.tick, "from":old.get("pos", unit.prev), "to":unit.pos}
			# A projection already visible at the end of the last tick merges with the body.
			if entries.has(unit.id):
				_remove(unit.id)

func previous_position(unit: Dictionary, tick: int) -> Vector2:
	return unit.pos if arrivals.get(unit.id, {}).get("tick", -1) == tick else unit.prev

func _facing(unit: Dictionary) -> float:
	var travel: Vector2 = unit.shade_position - unit.shade_previous
	return travel.angle() if not travel.is_zero_approx() else (0.0 if unit.team == 0 else PI)

func sync(layer, game, view, dt: float, now: float, alpha: float) -> void:
	var sim = game.sim
	var diameter: float = layer._diameter(sim)
	var area: Rect2 = game._camera_rect().grow(diameter * 1.5)
	var keep := {}
	for unit in Candidates.units(game):
		if unit.kind != "adept" or not unit.has("shade_position") or not game._unit_visible(unit):
			continue
		var pos: Vector2 = unit.shade_previous.lerp(unit.shade_position, alpha)
		if layer.model == null or layer.scene == null or not area.has_point(pos) or keep.size() >= MAX_MODELS:
			continue
		var facing := _facing(unit)
		if not entries.has(unit.id):
			var shade := Actor.new()
			layer.scene.add_child(shade)
			if not shade.setup(layer.model, layer.bounds, facing):
				shade.queue_free()
				continue
			shade.set_shade(true)
			entries[unit.id] = {"actor":shade, "pos":pos}
		keep[unit.id] = true
		var entry: Dictionary = entries[unit.id]
		var point: Vector2 = view.point(pos)
		entry.actor.position = Vector3(point.x, -98.0, point.y)
		entry.actor.scale = Vector3.ONE * view.pixels(diameter)
		entry.actor.advance(dt, facing, pos.distance_to(entry.pos) / diameter)
		entry.pos = pos
	for id in entries.keys():
		if not keep.has(id):
			_remove(id)
	for id in launches.keys():
		if now - float(launches[id].time) >= maxf(Actor.CAST_DURATION, FX.TRANSFER_DURATION) or not sim.by_id.has(id):
			launches.erase(id)
	for id in arrivals.keys():
		if now - float(arrivals[id].time) >= FX.TRANSFER_DURATION or not sim.by_id.has(id):
			arrivals.erase(id)

func draw_shade(canvas: CanvasItem, view, unit: Dictionary, diameter: float, alpha: float, now: float) -> void:
	if entries.has(unit.id):
		return
	var point: Vector2 = unit.shade_previous.lerp(unit.shade_position, alpha)
	Sprites.draw(canvas, view.point(point), view.pixels(diameter), "adept", _facing(unit), &"shade",
		fposmod((now - float(launches.get(unit.id, {}).get("time", 0.0))) * 1.5, 1.0))

func draw_transfers(canvas: CanvasItem, view, game, now: float, diameter: float) -> void:
	var area: Rect2 = game._camera_rect().grow(diameter)
	for id in launches:
		var source: Dictionary = game.sim.by_id.get(id, {})
		if not source.is_empty() and game._unit_visible(source) and area.has_point(launches[id].from):
			FX.draw_transfer(canvas, view, launches[id].from, diameter, now - float(launches[id].time), false)
	for id in arrivals:
		var source: Dictionary = game.sim.by_id.get(id, {})
		if source.is_empty() or not game._unit_visible(source):
			continue
		var arrival: Dictionary = arrivals[id]
		var age := now - float(arrival.time)
		if area.has_point(arrival.to):
			FX.draw_transfer(canvas, view, arrival.to, diameter, age, true)
		if area.has_point(arrival.from) and not launches.has(id):
			FX.draw_transfer(canvas, view, arrival.from, diameter, age, false)
