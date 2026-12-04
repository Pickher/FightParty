extends RefCounted
## A pair of rack-launched missiles curves outward and meets at one tracked contact.
const Missile = preload("res://scripts/visuals/viking_ordnance.gd")
const IMPACT_DURATION := 0.32

static func flight_position(origin: Vector2, goal: Vector2, bore: Vector2, outward: Vector2, progress: float) -> Vector2:
	var span := origin.distance_to(goal)
	var arc := outward * minf(span * 0.18, 0.77)
	var first := origin + bore * minf(span * 0.36, 1.0) + arc * 0.54
	var last := goal - origin.direction_to(goal) * span * 0.28 + arc
	return origin.bezier_interpolate(first, last, goal, clampf(progress, 0.0, 1.0))

static func draw_pair(canvas: CanvasItem, view, area: Rect2, origins: PackedVector2Array, bearings: PackedVector2Array, goal: Vector2, progress: float) -> void:
	for side in 2:
		var origin := origins[side]
		var bore := bearings[side]
		var outward := origins[1 - side].direction_to(origin)
		var head := flight_position(origin, goal, bore, outward, progress)
		if not area.has_point(head):
			continue
		var previous := flight_position(origin, goal, bore, outward, progress - 0.012)
		var old_point := head
		# Thin curved contrails keep the left/right branches legible against terrain.
		for segment in 4:
			var time := maxf(0.0, progress - (segment + 1) * 0.042)
			var next := flight_position(origin, goal, bore, outward, time)
			if next.distance_squared_to(old_point) > 0.000001:
				var opacity := (4.0 - segment) * 0.072
				canvas.draw_line(view.point(old_point), view.point(next), Color(0.79, 0.84, 0.85, opacity), clampf(float(view.pixels(0.052)), 0.9, 2.9), true)
			old_point = next
			if time <= 0.0:
				break
		Missile.draw_missile(canvas, view, origin, head, previous.direction_to(head))

static func draw_impact(canvas: CanvasItem, view, position: Vector2, age: float, serial: int = 0) -> void:
	var t := age / IMPACT_DURATION
	if t < 0.0 or t >= 1.0:
		return
	var center: Vector2 = view.point(position)
	var reach := clampf(float(view.pixels(1.27)), 6.5, 68.0)
	var travel := 1.0 - (1.0 - t) * (1.0 - t)
	var seed := fposmod(position.x * 0.87 + position.y * 1.16 + serial * 2.1, TAU)
	for i in 6:
		var outward := Vector2.from_angle(seed + float(i) * 2.40)
		var puff := center + outward * reach * (0.07 + 0.30 * travel)
		canvas.draw_circle(puff, maxf(0.75, reach * (0.047 + 0.115 * travel)), Color(0.28, 0.30, 0.32, (1.0 - t) * 0.42), true, -1, true)
	for i in 17:
		var ray := Vector2.from_angle(seed + float(i) * 2.40 + 0.09 * sin(i * 5.16))
		var length := reach * (0.57 + 0.43 * absf(sin(i * 7.67 + seed)))
		var tip := center + ray * length * (0.15 + 0.85 * travel)
		var fade := 1.0 - t
		var tail := tip - ray * minf(length * 0.18, reach * fade * 0.23)
		var tint := Color(1.0, 0.67 + 0.20 * sin(i * 2.19), 0.26, fade * 0.93)
		canvas.draw_line(tail, tip, tint, clampf(reach * 0.041 * fade, 0.85, 2.4), true)
	if t < 0.38:
		var flare := 1.0 - t / 0.38
		canvas.draw_circle(center, maxf(0.75, reach * 0.23 * flare), Color(1.0, 0.66, 0.25, flare * 0.8), true, -1, true)
		canvas.draw_circle(center, maxf(0.65, reach * 0.135 * flare), Color(1.0, 0.95, 0.71, flare), true, -1, true)
