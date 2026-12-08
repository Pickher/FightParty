extends RefCounted
## C-10 flash, instantaneous precision strike and travelling electromagnetic pulse.
## Positions are in battlefield units. The caller supplies the native shot or impact age.

const SHOT_DURATION := 0.16
const EMP_IMPACT_DURATION := 0.24
const ION := Color("#8e80ff")
const PLASMA := Color("#57daff")
const WHITE_HOT := Color("#ecfdff")
static var _halo: GradientTexture2D


static func _glow(canvas: CanvasItem, center: Vector2, radius: float, tint: Color) -> void:
	if _halo == null:
		var ramp := Gradient.new()
		ramp.offsets = PackedFloat32Array([0.0, 0.25, 0.62, 1.0])
		ramp.colors = PackedColorArray([Color.WHITE, Color(1,1,1,.86), Color(1,1,1,.23), Color.TRANSPARENT])
		_halo = GradientTexture2D.new()
		_halo.gradient = ramp
		_halo.fill = GradientTexture2D.FILL_RADIAL
		_halo.fill_from = Vector2(.5,.5)
		_halo.fill_to = Vector2(1,.5)
	var size := Vector2.ONE * radius
	canvas.draw_texture_rect(_halo, Rect2(center - size, size * 2), false, tint)


static func draw_shot(canvas: CanvasItem, view, mode: String, muzzle_world: Vector2, goal_world: Vector2, age: float) -> void:
	if age < 0.0 or age >= SHOT_DURATION:
		return
	var muzzle: Vector2 = view.point(muzzle_world)
	var contact: Vector2 = view.point(goal_world)
	var axis := muzzle.direction_to(contact)
	if axis.is_zero_approx():
		axis = Vector2.RIGHT
	var size := clampf(float(view.pixels(.24)), 3.0, 13.0)
	var fade := 1.0 - age / SHOT_DURATION
	var flash := 1.0 - smoothstep(.025, .096, age)
	var side := axis.orthogonal()
	var plume := axis * size * (1.1 + flash * .8)
	var tint := PLASMA if mode == "emp" else Color("#ffb66d")
	if flash > 0.0:
		_glow(canvas, muzzle + plume * .17, size * 1.3, Color(tint,.69 * flash))
		var shoulder := muzzle + plume * .31
		var spread := side * size * .45 * flash
		canvas.draw_colored_polygon(PackedVector2Array([muzzle, shoulder+spread, muzzle+plume, shoulder-spread]), Color(tint,.91*flash))
		canvas.draw_line(muzzle, muzzle+plume*.74, Color(WHITE_HOT,flash), maxf(1.0,size*.16), true)
	if mode != "snipe":
		return
	# The damage already landed. The full-length hairline and contact flare start together.
	var strength := 1.0 - smoothstep(.055, SHOT_DURATION, age)
	canvas.draw_line(muzzle, contact, Color(PLASMA,.56*strength), maxf(2.5,size*.48), true)
	canvas.draw_line(muzzle, contact, Color(WHITE_HOT,.98*strength), maxf(1.25,size*.19), true)
	_glow(canvas, contact, size * (1.1 + .75 * (1.0-fade)), Color(PLASMA,.77*fade))
	for i in 3:
		var spoke := axis.rotated(-.94 + float(i)*.88)
		var tip := contact + spoke * size * (.38 + 1.34 * (1.0-fade))
		canvas.draw_line(tip - spoke * size * .45*fade, tip, Color(WHITE_HOT,fade), 1.0, true)


static func draw_emp_flight(canvas: CanvasItem, view, muzzle_world: Vector2, goal_world: Vector2, progress: float) -> void:
	if progress < 0.0 or progress >= 1.0:
		return
	var muzzle: Vector2 = view.point(muzzle_world)
	var goal: Vector2 = view.point(goal_world)
	var head := muzzle.lerp(goal, progress)
	var axis := muzzle.direction_to(goal)
	var width := clampf(float(view.pixels(.135)), 1.65, 7.0)
	var tail_length := minf(muzzle.distance_to(head), width * 6.6)
	_glow(canvas, head, width * 3.1, Color(ION,.73))
	if tail_length > .3:
		var tail := head - axis * tail_length
		var shoulder := head - axis * tail_length * .27
		var fin := axis.orthogonal() * minf(width*.81, tail_length*.34)
		canvas.draw_colored_polygon(PackedVector2Array([tail,shoulder+fin,head,shoulder-fin]), Color(PLASMA,.9))
		# A short charge filament coils behind the capsule as it travels.
		var filament := PackedVector2Array()
		for i in 11:
			var t := float(i) / 10.0
			var coil := sin(t * TAU * 1.1 - progress * TAU * 1.6) * sin(PI * t)
			filament.append(tail.lerp(head,t) + fin * coil * 1.65)
		canvas.draw_polyline(filament, Color(ION,.89), maxf(1.0,width*.39), true)
	canvas.draw_circle(head, width*.68, WHITE_HOT, true, -1.0, true)


static func draw_emp_impact(canvas: CanvasItem, view, goal_world: Vector2, radius_world: float, age: float) -> void:
	if age < 0.0 or age >= EMP_IMPACT_DURATION or radius_world <= 0.0:
		return
	var center: Vector2 = view.point(goal_world)
	var reach := maxf(1.0,float(view.pixels(radius_world)))
	var phase := age / EMP_IMPACT_DURATION
	var fade := 1.0 - smoothstep(.13,1.0,phase)
	var radius := reach * lerpf(.12,1.0,1.0-pow(1.0-phase,2.2))
	_glow(canvas, center, radius, Color(ION,.54*fade))
	_glow(canvas, center, reach*(.21+.16*(1.0-phase)), Color(WHITE_HOT,.85*fade*fade))
	var line_width := clampf(reach*.081,1.0,3.4)
	canvas.draw_arc(center, radius, 0.0, TAU, 40, Color(PLASMA,.86*fade), line_width, true)
	for i in 4:
		var angle := float(i)*TAU/4.0 + phase*.58
		var length := .51 + .4*(1.0-phase)
		canvas.draw_arc(center, radius*.77, angle, angle+length, 9, Color(ION,fade), line_width, true)
		var ray := Vector2.from_angle(angle + .22)
		var spark := PackedVector2Array([center+ray*radius*.42, center+ray*radius*.65+ray.orthogonal()*radius*.13, center+ray*radius*.62-ray.orthogonal()*radius*.045, center+ray*radius*.94])
		canvas.draw_polyline(spark, Color(WHITE_HOT, .83*fade), maxf(.9,line_width*.47), true)
