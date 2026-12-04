extends RefCounted
## Defender cannon: a bright heavy dart and a brief ground-level impact.
const IMPACT_DURATION := 0.28

static func flight_position(origin: Vector2, goal: Vector2, direction: Vector2, progress: float) -> Vector2:
	var lead := origin + direction * minf(origin.distance_to(goal) * 0.18, 0.95)
	return origin.bezier_interpolate(lead, lead.lerp(goal, 0.69), goal, clampf(progress, 0.0, 1.0))

static func draw_flight(canvas: CanvasItem, view, origin: Vector2, goal: Vector2, direction: Vector2, progress: float) -> void:
	var head: Vector2 = view.point(flight_position(origin, goal, direction, progress))
	var prev: Vector2 = view.point(flight_position(origin, goal, direction, progress - 0.012))
	var axis := prev.direction_to(head)
	if axis.is_zero_approx():
		return
	var traveled := head.distance_to(view.point(origin))
	var length := minf(traveled, clampf(float(view.pixels(0.61)), 5.5, 25.0))
	var width := clampf(float(view.pixels(0.074)), 0.9, 3.4)
	var side := axis.orthogonal() * minf(width, length * 0.45)
	var shoulder := head - axis * length * 0.23
	var tail := head - axis * length
	canvas.draw_colored_polygon(PackedVector2Array([head, shoulder + side, tail, shoulder - side]), Color("ffb554"))
	canvas.draw_line(head, head.lerp(tail, 0.65), Color("fff4ca"), maxf(1.0, width * 0.7), true)

static func draw_impact(canvas: CanvasItem, view, position: Vector2, age: float, serial: int = 0) -> void:
	var t := age / IMPACT_DURATION
	if t < 0.0 or t >= 1.0:
		return
	var center: Vector2 = view.point(position)
	var radius := clampf(float(view.pixels(0.64)), 5.0, 30.0)
	var fade := 1.0 - t
	var ring := radius * (0.16 + 0.84 * sqrt(t))
	canvas.draw_arc(center, ring, 0, TAU, 24, Color(0.77, 0.63, 0.50, fade * 0.54), maxf(1.0, radius * 0.10 * fade), true)
	var spin := fposmod(position.x * 2.8 + position.y * 1.6 + serial, TAU)
	for i in 6:
		var axis := Vector2.from_angle(spin + i * 2.40)
		var end := center + axis * ring * (0.76 + 0.25 * sin(3.7 * i))
		canvas.draw_line(end - axis * radius * fade * 0.24, end, Color(1.0, 0.74, 0.32, fade), maxf(1.0, radius * 0.064), true)
	if t < 0.52:
		canvas.draw_circle(center, maxf(0.7, radius * 0.37 * (1.0 - t / 0.52)), Color("fff0be"), true, -1, true)
