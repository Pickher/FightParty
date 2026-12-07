extends RefCounted
## One physical lance follows one transverse wave. All motion uses its native progress.

static var _quad_uv := PackedVector2Array([Vector2(0,0), Vector2(0,1), Vector2(1,1), Vector2(1,0)])
static var _beam_profile: GradientTexture2D
static var _bloom: GradientTexture2D


static func _prepare_textures() -> void:
	var band := Gradient.new()
	band.offsets = PackedFloat32Array([0.0, 0.24, 0.37, 0.45, 0.5, 0.55, 0.63, 0.76, 1.0])
	band.colors = PackedColorArray([
		Color("fb302400"), Color("ff372638"), Color("ff5122ce"), Color("ffc046"),
		Color("ffefb4"), Color("ffc046"), Color("ff5122ce"), Color("ff372638"), Color("fb302400")
	])
	_beam_profile = GradientTexture2D.new()
	_beam_profile.width = 4
	_beam_profile.height = 64
	_beam_profile.fill_from = Vector2(0.5, 0)
	_beam_profile.fill_to = Vector2(0.5, 1)
	_beam_profile.gradient = band

	var halo := Gradient.new()
	halo.offsets = PackedFloat32Array([0.0, 0.15, 0.35, 0.67, 1.0])
	halo.colors = PackedColorArray([
		Color("fff3c9"), Color("ffcd7a"), Color("ff852bd2"), Color("fb412641"), Color("e92f1a00")
	])
	_bloom = GradientTexture2D.new()
	_bloom.width = 48
	_bloom.height = 48
	_bloom.fill = GradientTexture2D.FILL_RADIAL
	_bloom.fill_from = Vector2(0.5, 0.5)
	_bloom.fill_to = Vector2(1, 0.5)
	_bloom.gradient = halo


static func _ribbon(canvas: CanvasItem, start: Vector2, end: Vector2, start_width: float,
		end_width: float, start_tint: Color, end_tint: Color) -> void:
	if start.distance_squared_to(end) < 0.16:
		return
	var normal := start.direction_to(end).orthogonal() * 0.5
	var near := normal * start_width
	var far := normal * end_width
	canvas.draw_polygon(PackedVector2Array([start-near, start+near, end+far, end-far]),
		PackedColorArray([start_tint, start_tint, end_tint, end_tint]), _quad_uv, _beam_profile)


static func _glow(canvas: CanvasItem, center: Vector2, extent: Vector2, strength: float) -> void:
	canvas.draw_texture_rect(_bloom, Rect2(center - extent, extent * 2.0), false, Color(Color.WHITE, strength))


static func _sparks(canvas: CanvasItem, contact: Vector2, sweep: Vector2, cell: float,
		progress: float, strike: int, strength: float) -> void:
	var reach := clampf(cell * 0.50, 4.5, 20.0)
	for i in 3:
		var tick := progress * (4.8 + i * 0.72) + strike * 0.39 + i * 0.31
		var age := fposmod(tick, 1.0)
		var jitter := sin((floorf(tick) + i * 2.6 + strike) * 2.73)
		var launch := -sweep * (0.45 + 0.19 * jitter) + sweep.orthogonal() * (jitter * 0.68)
		var lift := Vector2.UP * (0.50 + 0.22 * i)
		var tail := maxf(0, age - 0.13)
		var a := contact + reach * (launch * tail + lift * (tail - 0.53 * tail * tail))
		var b := contact + reach * (launch * age + lift * (age - 0.53 * age * age))
		var tint := Color("fff5bd").lerp(Color("ff872c"), age)
		tint.a = (1.0 - age) * strength
		canvas.draw_line(a, b, tint, clampf(cell * 0.037, 1.0, 1.8), true)


static func draw_beam(canvas: CanvasItem, view, muzzle_px: Vector2, contact_world: Vector2,
		sweep_direction: Vector2, progress: float, strike: int, length_cells: float = 4.5) -> void:
	if progress < 0.0 or progress > 1.0:
		return
	if _beam_profile == null:
		_prepare_textures()
	var cell: float = view.pixels(1.0)
	var contact: Vector2 = view.point(contact_world)
	var direction := sweep_direction.normalized()
	var sweep_px := contact.direction_to(view.point(contact_world + direction))
	var power := (0.67 + 0.33 * smoothstep(0.0, 0.06, progress)) * (1.0 - 0.58 * smoothstep(0.93, 1.0, progress))
	var shimmer := 0.96 + 0.04 * sin(progress * 32.0 + strike * 2.7)
	var width := clampf(cell * 0.37, 5.2, 18.0) * shimmer

	# The cooling furrow ends at the real wave front. It never extends behind
	# the start of a newly fired sweep.
	var scar_length := minf(maxf(0.0, length_cells) * progress, 1.0)
	var scar_tail: Vector2 = view.point(contact_world - direction * scar_length)
	_ribbon(canvas, scar_tail, contact, width * 0.32, width * 0.92,
		Color("af402300"), Color(0.98, 0.49, 0.20, power))
	_glow(canvas, contact, Vector2(1.28, 0.74) * width, 0.76 * power)

	_ribbon(canvas, muzzle_px, contact, width * 0.82, width * 1.12,
		Color(1.0, 0.91, 0.76, power), Color(1.0, 1.0, 1.0, power))
	if cell < 17.0:
		# At tactical scale the texture's white filament falls below one pixel.
		canvas.draw_line(muzzle_px, contact, Color(1.0, 0.86, 0.52, 0.90 * power), 1.05, true)
	_glow(canvas, muzzle_px, Vector2.ONE * width * 0.67, 0.90 * power)
	_glow(canvas, contact, Vector2.ONE * width * 0.57, power)
	if cell >= 7.0:
		_sparks(canvas, contact, sweep_px, cell, progress, strike, power)
