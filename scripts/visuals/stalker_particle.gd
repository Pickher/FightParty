extends RefCounted
## A single particle bolt follows its tracked target. Distances are in map cells.
const IMPACT_DURATION := 0.20
const BLINK_DURATION := 0.30
static var _halo: GradientTexture2D

static func _glow(canvas: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	if _halo == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.18, 0.56, 1.0])
		gradient.colors = PackedColorArray([Color.WHITE, Color(1,1,1,0.89), Color(1,1,1,0.28), Color(1,1,1,0)])
		_halo = GradientTexture2D.new()
		_halo.gradient = gradient
		_halo.fill = GradientTexture2D.FILL_RADIAL
		_halo.fill_from = Vector2(0.5, 0.5)
		_halo.fill_to = Vector2(1.0, 0.5)
	var span := Vector2.ONE * radius
	canvas.draw_texture_rect(_halo, Rect2(center - span, span * 2.0), false, color)

static func flight_position(origin: Vector2, goal: Vector2, heading: Vector2, progress: float) -> Vector2:
	var distance := origin.distance_to(goal)
	var exit := origin + heading * minf(distance * 0.33, 0.55)
	return origin.bezier_interpolate(exit, origin.lerp(goal, 0.64), goal, clampf(progress, 0, 1))

static func draw_flight(canvas: CanvasItem, view, origin: Vector2, goal: Vector2, heading: Vector2, progress: float) -> void:
	if progress <= 0.0 or progress >= 1.0:
		return
	var head: Vector2 = view.point(flight_position(origin, goal, heading, progress))
	var width := clampf(float(view.pixels(0.079)), 1.2, 4.0)
	var previous: Vector2 = view.point(flight_position(origin, goal, heading, maxf(0.0,progress-.02)))
	var axis := previous.direction_to(head)
	if axis.is_zero_approx():
		return
	var run := head.distance_to(view.point(origin))
	var tail := head - axis * minf(run, float(view.pixels(.55)))
	var shoulder := head - axis * minf(run * .62, width * 1.8)
	var side := axis.orthogonal() * minf(width, run * .35)
	canvas.draw_colored_polygon(PackedVector2Array([tail, shoulder+side, head, shoulder-side]), Color("8865f1dd"))
	_glow(canvas, shoulder, width * 2.9, Color("8f7df6a6"))
	canvas.draw_line(shoulder.lerp(tail, .42), head, Color("c1f9ff"), maxf(1.0,width*.6), true)

static func draw_impact(canvas: CanvasItem, view, point: Vector2, age: float, side: int = 0) -> void:
	var t := age / IMPACT_DURATION
	if t < 0.0 or t >= 1.0:
		return
	var center: Vector2 = view.point(point)
	var radius := clampf(float(view.pixels(.41)), 4, 26)
	var reach := radius * (0.13 + 0.82 * sqrt(t))
	var fade := 1.0 - t
	_glow(canvas, center, radius * (.48+.42*t), Color(.58,.68,1,fade))
	for i in 6:
		var axis := Vector2.from_angle(i * TAU/6 + .44 + side * .60)
		var tip := center + axis * reach * (1.0 if i % 2 == 0 else .72)
		canvas.draw_line(tip - axis * minf(reach, radius * .33 * fade), tip, Color(.81,.83,1,fade), maxf(1, radius*.065), true)

static func draw_blink(canvas: CanvasItem, view, origin: Vector2, destination: Vector2, age: float) -> void:
	var t := age / BLINK_DURATION
	if t < 0.0 or t >= 1.0:
		return
	var outpoint: Vector2 = view.point(origin)
	var inpoint: Vector2 = view.point(destination)
	var direction := outpoint.direction_to(inpoint)
	var radius := clampf(float(view.pixels(0.55)), 4.3, 55.0)
	for at_destination in [false, true]:
		var center := inpoint if at_destination else outpoint
		var phase := clampf((t - 0.075) / 0.925, 0, 1) if at_destination else t
		var reach := radius * (0.33 + 0.76 * sqrt(phase)) if at_destination else radius * (0.96 - phase * 0.77)
		var fade := 1.0 - smoothstep(0.13, 1.0, phase)
		var tint := Color(0.63,0.83,1,fade) if at_destination else Color(0.57,0.43,1,fade)
		_glow(canvas, center, radius * (0.84 if at_destination else .69), Color(tint,fade*.58))
		# The broken, foreshortened aperture expands at arrival and collapses at departure.
		for i in 3:
			var arc := PackedVector2Array()
			for j in 11:
				var angle := i * TAU/3 + j * .158 + phase * .60
				arc.append(center + Vector2(cos(angle), sin(angle)*.58) * reach)
			canvas.draw_polyline(arc, tint, clampf(radius * .065, 1.0, 3.1), true)
		for i in 5:
			var axis := Vector2.from_angle(i*2.40+.6)
			var spark := center + axis * reach * (0.72 + .43 * sin(i*3.8)) - direction * radius * phase * .30
			canvas.draw_line(spark, spark + direction * reach*.24, Color(.84,.87,1,fade), maxf(1,radius*.048), true)
