extends RefCounted
## World-space effects drawn above the model layer. Lifetimes are presentation seconds.

const ADEPT_IMPACT_DURATION := 0.17
const TEMPEST_IMPACT_DURATION := 0.26
const ADEPT_DEATH_DURATION := 0.95
const TEMPEST_DEATH_DURATION := 1.18
const TRANSFER_DURATION := 0.32

const GLAIVE := Color("#76ede8")
const GOLD := Color("#ffcb74")
const PLASMA := Color("#547aff")
const ICE := Color("#83ddff")
const CORE := Color("#edfdff")
const TEMPEST_ORB_RADIUS := 0.325 # The 1264-triangle bow sphere spans 26% of a 2.5-cell hull.
const ORB_SKIN := preload("res://assets/units/tempest/energy_orb.png")
const ORB_UV := [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
static var _halo: GradientTexture2D


static func _glow(canvas: CanvasItem, pos: Vector2, radius: float, color: Color) -> void:
	if _halo == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.27, 0.62, 1.0])
		gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.74), Color(1, 1, 1, 0.21), Color(1, 1, 1, 0)])
		_halo = GradientTexture2D.new()
		_halo.gradient = gradient
		_halo.fill = GradientTexture2D.FILL_RADIAL
		_halo.fill_from = Vector2(0.5, 0.5)
		_halo.fill_to = Vector2(1.0, 0.5)
	var extent := Vector2.ONE * radius
	canvas.draw_texture_rect(_halo, Rect2(pos - extent, extent * 2.0), false, color)


static func flight_position(origin: Vector2, goal: Vector2, heading: Vector2, progress: float) -> Vector2:
	var t := clampf(progress, 0.0, 1.0)
	var distance := origin.distance_to(goal)
	if distance < 0.0001 or heading.is_zero_approx():
		return origin.lerp(goal, t)
	# Leave on the weapon axis, then join the line to the tracked target.
	# For a shot already aligned with its target the original flight is exactly linear.
	var traveled := t * distance
	var join := 1.0 - smoothstep(0.0, minf(0.70, distance), traveled)
	return origin.lerp(goal, t) + (heading.normalized() - origin.direction_to(goal)) * traveled * join


static func draw_flight(canvas: CanvasItem, view, kind: String, origin: Vector2, goal: Vector2,
		heading: Vector2, progress: float) -> void:
	if progress < 0.0 or progress >= 1.0:
		return
	var head: Vector2 = view.point(flight_position(origin, goal, heading, progress))
	var before: Vector2 = view.point(flight_position(origin, goal, heading, progress - 0.005))
	var after: Vector2 = view.point(flight_position(origin, goal, heading, progress + 0.005))
	var axis := before.direction_to(after)
	if axis.is_zero_approx():
		axis = Vector2.RIGHT
	var traveled := head.distance_to(view.point(origin))
	if kind == "tempest":
		_storm_ball(canvas, head, axis, maxf(1.25, float(view.pixels(TEMPEST_ORB_RADIUS))), traveled, progress)
	else:
		_glaive(canvas, head, axis, clampf(float(view.pixels(0.13)), 1.7, 16.0), traveled, progress)


static func _glaive(canvas: CanvasItem, head: Vector2, axis: Vector2, size: float, traveled: float, progress: float) -> void:
	var side := axis.orthogonal()
	var tail := minf(traveled, size * 4.3)
	_glow(canvas, head, size * 2.9, Color(GLAIVE, 0.72))
	if tail > 0.5:
		var shoulder := head - axis * tail * 0.33
		var spread := side * minf(size * 0.79, tail * 0.36)
		canvas.draw_colored_polygon(PackedVector2Array([head - axis * tail, shoulder + spread, head, shoulder - spread]), Color(GLAIVE, 0.88))
		canvas.draw_line(head - axis * tail * 0.71, head, CORE, maxf(1.0, size * 0.4), true)
	# The resonating glaive keeps a bright blade edge as it spins through the air.
	var angle := axis.angle() + progress * TAU * 1.8
	canvas.draw_arc(head, size * 0.84, angle - 1.1, angle + 1.6, 9, GOLD, maxf(1.0, size * 0.33), true)
	canvas.draw_circle(head, size * 0.53, CORE, true, -1.0, true)


static func _storm_ball(canvas: CanvasItem, head: Vector2, axis: Vector2, radius: float,
		traveled: float, progress: float) -> void:
	var tail := minf(traveled, radius * 4.8)
	_glow(canvas, head, radius * 2.35, Color(PLASMA, 0.83))
	if tail > 0.5:
		# The cool afterimage tapers behind the complete sphere that left the dish.
		var side := axis.orthogonal()
		for strand: float in [-1.0, 1.0]:
			var points := PackedVector2Array()
			for i in 8:
				var u := float(i) / 7.0
				var curl := sin(u * TAU * 0.9 - progress * TAU * 1.9) * u * strand
				points.append(head - axis * tail * (1.0 - u) + side * radius * curl * 0.63)
			canvas.draw_polyline(points, Color(ICE if strand > 0 else PLASMA, 0.73), maxf(1.0, radius * 0.19), true)
	# The same painted sphere is visible both in the dish and in flight.
	# The baked image includes 2.5% padding on each side.
	var spin := axis.angle() + progress * 0.81
	var along := Vector2.from_angle(spin) * radius * 1.05
	var across := along.rotated(PI * 0.5)
	var corners := PackedVector2Array([head - along - across, head + along - across, head + along + across, head - along + across])
	canvas.draw_polygon(corners, PackedColorArray([Color.WHITE]), PackedVector2Array(ORB_UV), ORB_SKIN)


static func draw_impact(canvas: CanvasItem, view, kind: String, point: Vector2, age: float) -> void:
	var tempest := kind == "tempest"
	var phase := age / (TEMPEST_IMPACT_DURATION if tempest else ADEPT_IMPACT_DURATION)
	if phase < 0.0 or phase >= 1.0:
		return
	var center: Vector2 = view.point(point)
	var tint := ICE if tempest else GLAIVE
	var radius := clampf(float(view.pixels(0.68 if tempest else 0.32)), 3.6, 77.0)
	var fade := 1.0 - smoothstep(0.08, 1.0, phase)
	var peak := 1.0 - smoothstep(0.0, 0.49, phase)
	_glow(canvas, center, radius * (0.8 + 0.45 * phase), Color(PLASMA if tempest else tint, fade))
	_glow(canvas, center, radius * (0.42 + peak * 0.31), Color(CORE, fade))
	var count := 7 if tempest else 4
	var turn := fposmod(point.x * 0.83 + point.y * 1.47, TAU)
	for i in count:
		var direction := Vector2.from_angle(turn + i * TAU / count)
		var reach := radius * (0.16 + 0.88 * sqrt(phase)) * (0.64 + 0.36 * absf(sin(i * 3.71 + 1.3)))
		var tip := center + direction * reach
		var tail := tip - direction * reach * (0.18 + 0.62 * fade)
		canvas.draw_line(tail, tip, Color(tint, fade), maxf(1.0, radius * 0.060), true)
		if tempest:
			canvas.draw_line(tip, tip + direction.rotated(0.69) * reach * 0.17, Color(CORE, fade), 1.0, true)


static func draw_death(canvas: CanvasItem, view, kind: String, point: Vector2, diameter_world: float,
		heading_rad: float, age: float, seed_id: int) -> void:
	var center: Vector2 = view.point(point)
	var size := maxf(3.0, float(view.pixels(diameter_world)))
	var seed_phase := fposmod(float(seed_id % 9973) * 2.39996, TAU)
	if kind == "tempest":
		if age < 0.0 or age >= TEMPEST_DEATH_DURATION:
			return
		var forward := center.direction_to(view.point(point + Vector2.from_angle(heading_rad)))
		if forward.is_zero_approx():
			forward = Vector2.RIGHT
		_hull_burst(canvas, center, size, forward, age, seed_phase)
	elif age >= 0.0 and age < ADEPT_DEATH_DURATION:
		_blue_ash(canvas, center, size, age, seed_phase)


static func _blue_ash(canvas: CanvasItem, center: Vector2, size: float, age: float, seed_phase: float) -> void:
	# Motes peel off in bands from boot to crest, following the actor's blue dissolve edge.
	for i in 26:
		var height := float(i) / 25.0
		var birth := 0.20 + 0.47 * height
		var t := (age - birth) / (ADEPT_DEATH_DURATION - birth)
		if t <= 0.0 or t >= 1.0:
			continue
		var angle := i * 2.39996 + seed_phase
		var width := lerpf(0.16, 0.32, sin(PI * height))
		var start := Vector2(sin(angle * 2.13) * width, 0.14 - 0.53 * height)
		var drift := Vector2(cos(angle) * (0.22 + 0.24 * height), -0.35 - 0.28 * absf(sin(angle)))
		var pos := center + size * (start + drift * t + Vector2(0.09 * sin(2.8 * t + angle) * t, 0.0))
		var fade := smoothstep(0.0, 0.09, t) * (1.0 - smoothstep(0.43, 1.0, t))
		var tint := ICE.lerp(Color("#588bba"), smoothstep(0.06, 0.74, t))
		var extent := maxf(0.64, size * (0.018 + 0.016 * absf(cos(angle))) * (1.0 - 0.5 * t))
		canvas.draw_line(pos, pos + drift.normalized() * extent * 1.9, Color(tint, fade), extent, true)


static func _hull_burst(canvas: CanvasItem, center: Vector2, size: float, forward: Vector2,
		age: float, seed_phase: float) -> void:
	var phase := age / TEMPEST_DEATH_DURATION
	var flash := 1.0 - smoothstep(0.045, 0.31, age)
	var plasma := 1.0 - smoothstep(0.11, 0.57, age)
	var breach := center - forward * size * 0.09
	if plasma > 0.0:
		_glow(canvas, breach, size * (0.24 + 0.45 * smoothstep(0.0, 0.22, age)), Color(PLASMA, plasma * 0.91))
		_glow(canvas, breach, size * (0.1 + 0.24 * flash), Color(CORE, flash))
	# Secondary breaches burn briefly through the flanks before the armour drifts clear.
	for i in 4:
		var side := 1.0 if i % 2 == 0 else -1.0
		var birth := 0.055 + float(i) * 0.033
		var t := (age - birth) / 0.33
		if t <= 0.0 or t >= 1.0:
			continue
		var axis := forward.rotated(side * (1.05 + float(i) * 0.48))
		var cell := breach + axis * size * (0.08 + 0.23 * sqrt(t))
		var radius := size * (0.055 + 0.13 * sin(t * PI))
		var fade := sin(PI * t) * (1.0 - smoothstep(0.61, 1.0, t))
		_glow(canvas, cell, radius, Color(GOLD if i % 3 == 0 else ICE, 0.87 * fade))
	# The directional luminance spreads along ruptured plates; the dish charge dies in place on the actor.
	for i in 9:
		var angle := seed_phase + i * 2.39996
		var spoke := forward.rotated(angle)
		var energy := 0.56 + 0.42 * absf(cos(angle * 1.91))
		var birth := 0.03 + 0.095 * absf(sin(angle * 3.1))
		var t := (age - birth) / (0.42 + 0.16 * energy)
		if t <= 0.0 or t >= 1.0:
			continue
		var reach := size * energy * (0.10 + 0.66 * (1.0 - (1.0 - t) * (1.0 - t)))
		var tip := breach + spoke * reach
		var fade := 1.0 - smoothstep(0.23, 1.0, t)
		var hot := GOLD if i % 3 == 0 else ICE
		canvas.draw_line(tip - spoke * size * 0.16 * fade, tip, Color(hot, fade), maxf(1.0, size * 0.021 * fade), true)
	# Small ionized embers persist after the central flash and fade beside the tumbling hull pieces.
	for i in 13:
		var angle := seed_phase * 0.73 + i * 2.39996
		var t := (phase - 0.08 - 0.09 * absf(sin(angle))) / 0.77
		if t <= 0.0 or t >= 1.0:
			continue
		var axis := forward.rotated(angle)
		var reach := size * (0.33 + 0.46 * absf(cos(angle * 2.19))) * (0.21 + 0.79 * t)
		var ember := breach + axis * reach + Vector2.DOWN * size * 0.12 * t * t
		var fade := (1.0 - smoothstep(0.25, 1.0, t)) * smoothstep(0.0, 0.19, t)
		canvas.draw_circle(ember, maxf(0.74, size * 0.017 * (1.0 - 0.48 * t)), Color(GOLD if i % 3 == 0 else ICE, fade), true, -1.0, true)


static func draw_transfer(canvas: CanvasItem, view, point: Vector2, diameter_world: float, age: float, arriving: bool) -> void:
	var t := age / TRANSFER_DURATION
	if t < 0.0 or t >= 1.0:
		return
	var center: Vector2 = view.point(point)
	var size := maxf(3.0, float(view.pixels(diameter_world)))
	var fade := 1.0 - smoothstep(0.22, 1.0, t)
	var arc_radius := size * (lerpf(0.54, 0.10, t) if arriving else lerpf(0.16, 0.53, sqrt(t)))
	_glow(canvas, center - Vector2.DOWN * size * 0.09, size * (0.21 + 0.14 * fade), Color(GLAIVE, fade * 0.7))
	# Two open ellipses bracket the materialising silhouette, leaving its pose readable.
	for i in 2:
		var arc := PackedVector2Array()
		for j in 12:
			var a := i * PI + t * 1.05 + j * 0.19
			arc.append(center + Vector2(cos(a), 0.50 * sin(a)) * arc_radius)
		canvas.draw_polyline(arc, Color(ICE, fade * 0.85), maxf(1.0, size * 0.031), true)
