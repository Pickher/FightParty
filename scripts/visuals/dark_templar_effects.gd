extends RefCounted
## Screen-space particles. Both endpoints are supplied by the presentation layer after visibility checks.
const Sprites = preload("res://scripts/visuals/dark_templar_sprites.gd")
const Psionics = preload("res://scripts/visuals/adept_tempest_effects.gd")
const Actor = preload("res://scripts/visuals/dark_templar_actor.gd")
const AQUA := Color("7cffe6")
const VIOLET := Color("9a79fa")

static func draw_death(canvas: CanvasItem, view, pos: Vector2, diameter: float, heading: float, age: float, id: int) -> void:
	Psionics.draw_death(canvas, view, "dark_templar", pos, diameter, heading, age, id)

static func draw_blink(canvas: CanvasItem, view, origin: Vector2, arrival: Vector2, diameter: float, heading: float, age: float) -> void:
	var t := age / Actor.BLINK_DURATION
	if t < 0.0 or t >= 1.0:
		return
	var size := maxf(4.0, float(view.pixels(diameter)))
	var dest: Vector2 = view.point(arrival)
	var start: Vector2 = view.point(origin)
	var direction := start.direction_to(dest)
	if not direction.is_zero_approx():
		# The abandoned silhouette collapses at the departure point. No interpolated body in between.
		var tail := 1.0 - smoothstep(0.0, 0.52, t)
		if tail > 0.0:
			Sprites.draw(canvas, start + direction * size * 0.17 * (1.0 - tail), size, tail * 0.62, heading, &"idle", 0.0)
			_rift(canvas, start, direction, size, t / 0.52, true)
	else:
		direction = Vector2.from_angle(heading)
	if t > 0.075:
		_rift(canvas, dest, direction, size, (t - 0.075) / 0.925, false)

static func _rift(canvas: CanvasItem, center: Vector2, axis: Vector2, size: float, phase: float, departing: bool) -> void:
	var fade := (1.0 - smoothstep(0.22, 1.0, phase)) * smoothstep(0.0, 0.11, phase)
	var reach := 1.0 - phase if departing else 1.0 - (1.0 - phase) * (1.0 - phase)
	var tint := VIOLET if departing else AQUA
	var across := axis.orthogonal()
	Psionics._glow(canvas, center, size * (0.29 + reach * 0.53), Color(tint, 0.56 * fade))
	# Thin almond-shaped tears. The two bright lips open in opposite directions.
	for side: float in [-1.0, 1.0]:
		var points := PackedVector2Array()
		for j in 13:
			var u := float(j) / 6.0 - 1.0
			var sliver := (1.0 - u * u) * (0.08 + 0.22 * reach) * side + 0.16 * u
			points.append(center + (axis * sliver + across * (u * 0.70)) * size * (0.36 + reach))
		canvas.draw_polyline(points, Color(tint, fade * 0.68), maxf(1.0, size * 0.043), true)
		canvas.draw_polyline(points, Color("edffff", fade), maxf(0.8, size * 0.012), true)
	for i in 15:
		var theta := TAU * i / 15.0
		var angle := axis.rotated(theta + 0.37 * reach)
		var span := (0.41 + 0.33 * absf(cos(i * 4.27))) * size
		var tip := center + angle * span * (0.22 + reach)
		canvas.draw_line(tip, tip - angle * span * (0.05 + 0.24 * fade), Color(tint, fade),
			maxf(0.8, size * 0.015 * fade), true)
