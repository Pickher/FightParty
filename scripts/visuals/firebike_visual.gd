extends RefCounted

## 从纵火狂徒原稿渲染的 32 个车身方向。投弹手可以独立瞄准，不改变车头朝向。
const KIND := "expedition_firebike"
const ATLAS := "res://assets/units/expedition_firebike/battle_atlas.webp"
const COLUMNS := 8
const FRAMES := 32
const TILE := 112
const SPAN := 2.87 / 1.895 # 正交相机视宽与原车长度之比
static var _sheet: Texture2D

static func draw_unit(canvas: CanvasItem, unit: Dictionary, center: Vector2, length_px: float, opacity: float, draw_shadow := true) -> void:
	if _sheet == null:
		_sheet = load(ATLAS)
	var heading: Vector2 = unit.get("bike_heading", Vector2.RIGHT if unit.team == 0 else Vector2.LEFT)
	var bearing := posmod(roundi(heading.angle() * FRAMES / TAU), FRAMES)
	var tile := Vector2i(bearing % COLUMNS, floori(float(bearing) / COLUMNS)) * TILE
	var size := Vector2.ONE * length_px * SPAN
	if draw_shadow:canvas.draw_circle(center + Vector2.DOWN * length_px * 0.1, length_px * 0.4, Color(0.02,0.03,0.05,0.45 * opacity))
	canvas.draw_texture_rect_region(_sheet, Rect2(center - size * 0.5, size),
		Rect2(tile, Vector2i.ONE * TILE), Color(Color.WHITE, opacity))

## 模拟中的瓶子和火区共用同一计时，暂停时不再推进。火区在地表绘制，飞行中的瓶子覆盖单位。
static func draw_incendiaries(viewport, view: Rect2, alpha: float, airborne: bool) -> void:
	var game = viewport.game
	var sim = game.sim
	var offset := (1.0 - alpha) / float(sim.rules.tick_rate)
	for bottle in sim.incendiaries:
		if game._hidden_team(int(bottle.team)):
			continue
		var age := maxf(0.0, float(bottle.age) - offset)
		var flight := float(bottle.flight)
		if (age < flight) != airborne:
			continue
		var target: Vector2 = bottle.center
		if airborne:
			var source: Vector2 = bottle.source
			if not view.grow(source.distance_to(target) + 1.5).has_point(target):
				continue
			_draw_bottle(viewport, viewport.point(source), viewport.point(target), age / flight, viewport.pixels(1.0))
		elif view.grow(float(bottle.radius)).has_point(target):
			var tint: Color = game.MINT if bottle.team == 0 else game.CORAL
			_draw_fire(viewport, viewport.point(target), viewport.pixels(bottle.radius), age - flight, bottle.duration, tint)

static func _draw_bottle(canvas: CanvasItem, start: Vector2, end: Vector2, t: float, scale: float) -> void:
	var shadow := start.lerp(end, t)
	var center := shadow + Vector2.UP * scale * (1.0 - t) * (0.36 + 4.0 * t)
	var width := maxf(1.25, scale * 0.057)
	var axis := Vector2.from_angle(TAU * t - 1.1) * width
	canvas.draw_circle(shadow, width * 1.3, Color(0,0,0,0.33))
	canvas.draw_line(center - axis, center + axis, Color("311910"), width * 2.4, true)
	canvas.draw_line(center - axis, center + axis, Color("ffb546"), width * 1.5, true)
	var wick := center + axis * 1.65
	canvas.draw_circle(wick, width * 2.25, Color(1,0.36,0.04,0.45))
	canvas.draw_circle(wick, width, Color("fff3b8"))

static func _draw_fire(canvas: CanvasItem, center: Vector2, radius: float, age: float, duration: float, tint: Color) -> void:
	var strength := clampf((duration - age) / 0.25, 0.0, 1.0)
	canvas.draw_circle(center, radius, Color(Color("de4b13"), 0.33 * strength))
	canvas.draw_arc(center, radius, 0, TAU, 36, Color(tint, 0.73 * strength), 1.3, true)
	if radius < 9.0:
		return
	var count := 13 if radius > 26.0 else 6
	for i in range(count):
		var angle := i * 2.4
		var phase := age * 10.0 + angle
		var root := center + Vector2.from_angle(angle) * (sqrt(float(i) / count) * radius * 0.77)
		var spread := radius * (0.09 + 0.02 * cos(phase))
		var tip := root + Vector2(0.06 * sin(phase), -0.24 - 0.09 * cos(phase)) * radius
		canvas.draw_circle(root, spread * 1.9, Color(1,0.32,0.04,0.25 * strength))
		canvas.draw_colored_polygon(PackedVector2Array([root + Vector2.LEFT * spread, tip,
			root + Vector2.RIGHT * spread, root + Vector2.DOWN * spread * 0.5]), Color(1,0.46,0.07,0.85 * strength))
		canvas.draw_circle(root.lerp(tip, 0.2), spread * 0.51, Color(1,0.87,0.4,strength))
