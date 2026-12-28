extends RefCounted
## 舰体使用 GLB 俯视图集。炮口坐标由独立炮位计算，画面不另做命中判定。
const KIND := "expedition_star"
const ATLAS := preload("res://assets/units/expedition_star/battle_atlas.webp")
const COLUMNS := 8
const FRAMES := 32
const TILE := 224
const SPAN := 1.2

static func draw_ship(canvas, unit: Dictionary, alpha: float, now: float) -> void:
	var center: Vector2 = canvas.point(unit.prev.lerp(unit.pos,alpha))
	var length_px: float = canvas.pixels(canvas.game.sim.catalog[KIND].size[0])
	var bearing := posmod(roundi(float(unit.battery_heading) * FRAMES / TAU), FRAMES)
	var axis := Vector2.from_angle(float(bearing) * TAU / FRAMES)
	var tile := Vector2i(bearing % COLUMNS, floori(float(bearing) / COLUMNS)) * TILE
	var extent := Vector2.ONE * length_px * SPAN
	var dest := Rect2(center - extent * 0.5, extent)
	var source := Rect2(tile, Vector2i.ONE * TILE)
	var opacity := 0.55 if canvas.game.sim.is_cloaked(unit) else 1.0
	canvas.draw_texture_rect_region(ATLAS, Rect2(dest.position + Vector2.DOWN * length_px * 0.09, extent),
		source, Color(0.02,0.04,0.08,0.42 * opacity))
	var cruise := 0.085 if unit.pos.distance_squared_to(unit.prev) > 0.00001 else 0.025
	for side in [-1,1]:
		var offset: Vector2 = -axis * 0.49 + Vector2(-axis.y,axis.x) * (0.17 * side)
		offset.y *= cos(deg_to_rad(12.0))
		var engine := center + offset * length_px
		var exhaust := axis * length_px * (cruise + 0.012 * sin(now * 21 + unit.id + side))
		canvas.draw_line(engine,engine - exhaust,Color(0.13,0.73,1.0,0.42 * opacity),maxf(2,length_px * 0.053),true)
		canvas.draw_line(engine,engine - exhaust * 0.72,Color(0.72,0.99,1.0,opacity),maxf(1,length_px * 0.02),true)
	canvas.draw_texture_rect_region(ATLAS,dest,source,Color(Color.WHITE,opacity))

static func draw_shells(canvas, shots: Array, now: float) -> void:
	var radius := maxf(1.15,canvas.pixels(0.055))
	for shot in shots:
		var age := now - float(shot.launch_time)
		if age < 0.0 or now >= float(shot.impact_time):continue
		var progress := age / maxf(0.000001,float(shot.impact_time) - float(shot.launch_time))
		var tip: Vector2 = canvas.point(shot.origin.lerp(shot.goal,progress))
		var tint: Color = canvas.game.MINT if shot.team == 0 else canvas.game.CORAL
		if age < 0.075:
			var flash := 1.0 - age / 0.075
			canvas.draw_circle(canvas.point(shot.origin),radius * (1.5 + flash),Color(1,0.77,0.38,flash * 0.8))
		canvas.draw_circle(tip,radius * 1.8,Color(tint,0.6))
		canvas.draw_circle(tip,radius,Color("fff1c7"))
