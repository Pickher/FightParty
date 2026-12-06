extends RefCounted
## The stabilized gun throws a single high-velocity penetrator along its bearing.
const SPEED := 116.0
const IMPACT_DURATION := 0.055 # Allow the muzzle to sample a close shot between rendered frames.

static func flight_position(origin: Vector2, goal: Vector2, _direction: Vector2, progress: float) -> Vector2:
	return origin.lerp(goal, clampf(progress, 0.0, 1.0))

static func draw_flight(canvas: CanvasItem, view, origin: Vector2, goal: Vector2, direction: Vector2, progress: float) -> void:
	var start: Vector2 = view.point(origin)
	var head: Vector2 = view.point(flight_position(origin, goal, direction, progress))
	var axis := start.direction_to(head)
	if axis.is_zero_approx():
		return
	var run := start.distance_to(head)
	var trail := minf(run, clampf(float(view.pixels(2.8)), 8.0, 115.0))
	var width := clampf(float(view.pixels(0.065)), 0.75, 2.9)
	var side := axis.orthogonal() * minf(width, run * 0.20)
	var shoulder := head - axis * minf(trail * 0.24, width * 3.2)
	var tail := head - axis * trail
	canvas.draw_colored_polygon(PackedVector2Array([tail, shoulder+side, head, shoulder-side]), Color("ffa33bc5"))
	canvas.draw_line(head - axis * minf(run, trail * 0.46), head, Color("fff4c7"), width, true)

static func draw_impact(_canvas: CanvasItem, _view, _position: Vector2, _age: float, _serial: int = 0) -> void:
	pass # The tracer terminates on contact.
