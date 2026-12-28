extends RefCounted
## 舰体使用 GLB 俯视图集。炮口坐标由独立炮位计算，画面不另做命中判定。
const KIND := "expedition_star"
const ATLAS := preload("res://assets/units/expedition_star/battle_atlas.webp")
const COLUMNS := 8
const FRAMES := 32
const TILE := 224
const SPAN := 1.2
const PLASMA := Color("83eaff")
const HALO := Color("7d69ff")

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
	var charge := float(unit.get("gamma_charge",0.0))
	if charge > 0.0:
		var offset: float = canvas.pixels(canvas.game.sim.catalog[KIND].skills.gamma_wave.muzzle_offset)
		var muzzle := center + Vector2.from_angle(unit.battery_heading) * offset
		_draw_charge(canvas,center,muzzle,canvas.point(unit.gamma_aim),charge,opacity,now)

## 蓄力时舰体中央的能量沿炮管向前流动。方向只在炮口处给出，不画贯穿战场的锁定线。
static func _draw_charge(canvas: CanvasItem, center: Vector2, muzzle: Vector2, aim: Vector2, charge: float, opacity: float, now: float) -> void:
	var length_px := center.distance_to(muzzle)
	var radius := maxf(2.0,length_px*(0.07+0.14*charge))
	var brightness := opacity*(0.45+0.55*charge)
	var axis := muzzle.direction_to(aim)
	canvas.draw_line(center,muzzle,Color(PLASMA,0.44*brightness),maxf(1.0,length_px*0.09),true)
	if length_px > 11.0:
		for i in 3:
			var phase := fposmod(now*1.45+float(i)/3.0,1.0)
			var p := center.lerp(muzzle,phase)
			canvas.draw_circle(p,maxf(1.0,radius*0.36),Color(PLASMA,brightness*phase))
		canvas.draw_arc(muzzle,radius*2.35,-PI*0.5,-PI*0.5+TAU*charge,32,Color(PLASMA,brightness),1.35,true)
	canvas.draw_circle(muzzle,radius*(2.5+sin(now*18.0)*0.2),Color(HALO,0.32*brightness))
	canvas.draw_circle(muzzle,radius*1.45,Color(PLASMA,0.58*brightness))
	canvas.draw_circle(muzzle,radius,Color(Color.WHITE,brightness))
	canvas.draw_line(muzzle,muzzle+axis*radius*3.0,Color(PLASMA,brightness),maxf(1.0,radius*0.45),true)

static func draw_shells(canvas, shots: Array, now: float) -> void:
	if shots.is_empty():return
	var scale: float = canvas.pixels(1.0)
	# 近景下弹芯直径小于双管间距，远景下保持可见。
	var radius := maxf(0.95,scale*0.032)
	var screen_origin: Vector2 = canvas.point(Vector2.ZERO)
	for shot in shots:
		var age := now - float(shot.launch_time)
		if age < 0.0 or now >= float(shot.impact_time):continue
		var progress := age / maxf(0.000001,float(shot.impact_time) - float(shot.launch_time))
		var tip: Vector2 = screen_origin + shot.origin.lerp(shot.goal,progress) * scale
		var tint: Color = canvas.game.MINT if shot.team == 0 else canvas.game.CORAL
		var core := PLASMA if shot.weapon.target_layers.has("air") else Color("fff1c7")
		if age < 0.075:
			var flash := 1.0 - age / 0.075
			canvas.draw_circle(screen_origin + shot.origin * scale,radius * (1.5 + flash),Color(core,flash*0.8))
		canvas.draw_circle(tip,radius * 1.8,Color(tint,0.6))
		canvas.draw_circle(tip,radius,core)

## 仅从模拟给出的直线弹道插值。脱靶后的延伸段随剩余能量收细、淡出。
static func draw_gamma(canvas, view: Rect2, alpha: float, now: float) -> void:
	var game = canvas.game
	var scale: float = canvas.pixels(1.0)
	for wave in game.sim.gamma_waves:
		if game._hidden_team(int(wave.team)):continue
		var source = game.sim.by_id.get(wave.source_id)
		if source != null and not game._unit_visible(source):continue
		var pos: Vector2 = wave.prev.lerp(wave.pos,alpha)
		if not view.grow(2.0).has_point(pos):continue
		var tint: Color = game.MINT if wave.team == 0 else game.CORAL
		_draw_wave(canvas,canvas.point(pos),wave,scale,pos.distance_to(wave.origin),tint)
	for blast in game.sim.gamma_blasts:
		if game._hidden_team(int(blast.team)) or not view.grow(float(blast.radius)).has_point(blast.pos):continue
		var phase := (now-float(blast.born))/float(blast.duration)
		if phase < 0.0 or phase >= 1.0:continue
		_draw_blast(canvas,canvas.point(blast.pos),scale*float(blast.radius),phase)

static func _draw_wave(canvas: CanvasItem, tip: Vector2, wave: Dictionary, scale: float, travelled: float, tint: Color) -> void:
	var intensity := clampf(float(wave.intensity),0.0,1.0)
	var radius := maxf(2.0,scale*(float(wave.radius) if wave.layer=="air" else 0.34))
	var axis: Vector2 = wave.direction
	var tail := tip-axis*scale*minf(travelled,1.7*intensity)
	var width := maxf(1.0,radius*intensity)
	canvas.draw_line(tail,tip,Color(HALO,0.4*intensity),width*1.25,true)
	canvas.draw_line(tail.lerp(tip,0.24),tip,Color(PLASMA,0.8*intensity),width*0.68,true)
	canvas.draw_line(tail.lerp(tip,0.42),tip,Color(Color.WHITE,intensity),maxf(1.0,width*0.28),true)
	canvas.draw_circle(tip,width,Color(tint,0.38*intensity))
	canvas.draw_circle(tip,width*0.51,Color(Color.WHITE,intensity))
	if radius > 3.0:
		var angle := axis.angle()
		canvas.draw_arc(tip-axis*radius,radius,angle-1.35,angle+1.35,16,Color(PLASMA,intensity),maxf(1.0,width*0.19),true)

## 三环冲击落在实际爆心，分别止于爆炸半径的 1/3、2/3 和最外缘。
static func _draw_blast(canvas: CanvasItem, center: Vector2, radius: float, phase: float) -> void:
	var fade := 1.0-phase
	var expansion := 1.0-pow(fade,5.0)
	canvas.draw_circle(center,radius*expansion,Color(HALO,0.48*fade))
	canvas.draw_circle(center,radius*0.53*fade,Color(PLASMA,0.6*fade))
	canvas.draw_circle(center,radius*0.33*fade,Color(Color.WHITE,fade))
	for ring in range(1,4):
		var r := radius*float(ring)/3.0*expansion
		if r < 1.0:continue
		canvas.draw_arc(center,r,0.0,TAU,40,Color(PLASMA,fade),maxf(1.0,radius*0.065*fade),true)
	if radius > 12.0:
		for i in 12:
			var ray := Vector2.from_angle(float(i)*2.4)*radius*expansion
			canvas.draw_line(center+ray*(0.78-0.5*fade),center+ray,Color(Color.WHITE,fade*fade),maxf(1.0,radius*0.035),true)
