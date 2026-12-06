extends RefCounted
## Fast single-target pod shot: a small hot nose and a short casing.
const IMPACT_DURATION := 0.12
const Contact = preload("res://scripts/visuals/viking_assault_layer.gd")

static func flight_position(origin: Vector2, goal: Vector2, direction: Vector2, progress: float) -> Vector2:
	var span := origin.distance_to(goal)
	var bore := direction.normalized() if not direction.is_zero_approx() else origin.direction_to(goal)
	var neck := origin + bore * minf(0.46, span * 0.22)
	var approach := goal - neck.direction_to(goal) * minf(span * 0.34, 1.8)
	return origin.bezier_interpolate(neck, approach, goal, clampf(progress, 0.0, 1.0))

static func draw_flight(canvas: CanvasItem, view, origin: Vector2, goal: Vector2, direction: Vector2, progress: float) -> void:
	var start: Vector2 = view.point(origin)
	var tip: Vector2 = view.point(flight_position(origin, goal, direction, progress))
	var length := minf(start.distance_to(tip), clampf(view.pixels(0.18), 2.0, 7.0))
	if length < 0.4:
		return
	var behind: Vector2 = view.point(flight_position(origin, goal, direction, progress - 0.005))
	var ahead: Vector2 = view.point(flight_position(origin, goal, direction, progress + 0.005))
	var axis := behind.direction_to(ahead)
	if axis.is_zero_approx():
		return
	var width := clampf(float(view.pixels(0.037)), 1.0, 2.0)
	canvas.draw_line(tip - axis * length, tip, Color("de974b"), width, true)
	canvas.draw_line(tip - axis * length * 0.38, tip, Color("fff1b9"), width, true)

static func draw_impact(canvas: CanvasItem, view, pos: Vector2, age: float, side: int) -> void:
	Contact.draw_contact(canvas, view, pos, age, side)
