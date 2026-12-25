extends RefCounted
## 潮汐枢纽。地面结构和导航线使用世界坐标，井的状态直接读取经济组件。
const DECK = preload("res://assets/maps/tide/deck.svg")
const SEA = preload("res://assets/maps/tide/sea.svg")
const LIGHT := Color("ffca68")
const COLD := Color("8ba8ba")
const SHADOW := Color("091c28")
const STEEL := Color("385562")
const RIM := Color("6d8c99")

static func _tiled(source: Texture2D) -> CanvasTexture:
	var texture := CanvasTexture.new()
	texture.diffuse_texture = source
	texture.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	texture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return texture

static var deck := _tiled(DECK)
static var sea := _tiled(SEA)

static func _tile(canvas: CanvasItem, texture: Texture2D, rect: Rect2, cells: float) -> void:
	var density := texture.get_size() / cells
	var uv := Rect2(rect.position * density, rect.size * density)
	canvas.draw_texture_rect_region(texture, rect, uv, Color.WHITE, false, false)

static func draw(canvas, view: Rect2, world: Vector2, sim) -> void:
	var scale: float = canvas.viewport_size().x / view.size.x
	var active: Vector2 = Vector2.INF if sim.economy.stopped(sim) else sim.economy.center_pos()
	var field := Rect2(Vector2.ZERO, world)
	var work_area := field.grow(-1.15)
	canvas.draw_set_transform(-view.position * scale, 0.0, Vector2.ONE * scale)
	if not work_area.encloses(view):
		_tile(canvas, sea, view, 14.0)
	_tile(canvas, deck, work_area.intersection(view), 12.0)
	if not work_area.grow(-1.0).encloses(view):
		_draw_quay(canvas, work_area, view)
	var capture := float(sim.rules.economy.center_capture_radius)
	var sites: Array = sim.rules.economy.tide_sites
	_draw_mains(canvas, sites, view, world, capture, active)
	for team in 2:
		var tint: Color = canvas.game.MINT if team == 0 else canvas.game.CORAL
		var spawn: Vector2 = sim.layout_pos(team, "spawn")
		var base: Vector2 = sim.base_pos(team)
		var treasury: Vector2 = sim.layout_pos(team, "treasury")
		for location in sites:
			var well := Vector2(location[0], location[1])
			_draw_lane(canvas, spawn, well, capture, well.is_equal_approx(active))
		if view.grow(5.0).has_point(base):
			_draw_pad(canvas, base, tint, 3.6)
		if view.grow(4.0).has_point(treasury):
			_draw_pad(canvas, treasury, tint, 2.8)
		_draw_dock(canvas, spawn, sim.layout_pos(team,"force"), sim.rules.layout, tint, team)
	var middle := world * 0.5
	canvas.draw_dashed_line(Vector2(middle.x,1.5),Vector2(middle.x,world.y-1.5),Color(RIM,0.5),0.09,0.7)
	var beacon: Color = LIGHT if sim.economy.center_owner < 0 else (canvas.game.MINT if sim.economy.center_owner == 0 else canvas.game.CORAL)
	for location in sites:
		var site := Vector2(location[0], location[1])
		if view.grow(capture+1.0).has_point(site):
			_draw_pump(canvas, site, capture, beacon, site.is_equal_approx(active))
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if canvas.game.placing_tower:
		_draw_grid(canvas, view, field.intersection(view), scale)
	elif sim.wave == 0:
		var gate: Vector2 = sim.layout_pos(0,"force")
		var force: Dictionary = sim.force_info[sim.forces[0]]
		for squad in force.squads:
			for offset in squad.offsets:
				var marker: Vector2 = canvas.point(gate+Vector2(offset[0],offset[1]))
				canvas.draw_circle(marker,maxf(1.8,0.36*scale),Color(force.color),true,-1,true)
		var label_pos: Vector2 = canvas.point(gate + Vector2.DOWN * 3.3) + Vector2.DOWN * 15.0
		if Rect2(Vector2.ZERO,canvas.viewport_size()).grow(-15.0).has_point(label_pos):
			canvas._draw_site_label(label_pos,force.name + "援军",canvas.game.MINT)
	for location in sites:
		var site := Vector2(location[0], location[1])
		if not view.has_point(site): continue
		var north := site.y < middle.y
		var selected := site.is_equal_approx(active)
		var caption := "北潮井" if north else "南潮井"
		if selected:
			if not sim.economy.center_active(sim.wave):
				caption += " · 首波开启"
			else:
				caption += " · " + ["争夺中","我方占领","敌方占领"][int(sim.economy.center_owner)+1]
		else:
			var period := int(sim.rules.economy.tide_period)
			var next: int = floori(float(maxi(sim.wave-1,0))/period)*period + period + 1
			caption += " · 第%d波启用" % next if next < int(sim.rules.wave_limit) else " · 休眠"
		var offset := Vector2.DOWN * (-1.0 if north else 1.0) * (scale * (capture+0.7) + 15.0)
		var anchor: Vector2 = canvas.point(site) + offset
		# 双井标签朝场地外侧摆放，在近景下限制到画面内。
		anchor = anchor.clamp(Vector2(106,18),canvas.viewport_size()-Vector2(106,18))
		canvas._draw_site_label(anchor, caption, beacon if selected else COLD)

static func _draw_quay(canvas: CanvasItem, deck_rect: Rect2, view: Rect2) -> void:
	# 海浪与防撞护舷从活动甲板边缘向外排布。四周相同的亮线标出可用边界。
	canvas.draw_rect(deck_rect.grow(0.38), Color("40859b",0.35), false, 0.5)
	canvas.draw_rect(deck_rect, SHADOW, false, 0.8)
	canvas.draw_rect(deck_rect, RIM, false, 0.12)
	canvas.draw_rect(deck_rect.grow(-0.55), Color(STEEL,0.94), false, 0.24)
	canvas.draw_rect(deck_rect.grow(1.15), Color("8cbec7",0.65), false, 0.09)
	for y in [deck_rect.position.y, deck_rect.end.y]:
		if y < view.position.y-1.0 or y > view.end.y+1.0: continue
		for x in range(5, int(deck_rect.end.x), 8):
			if x < view.position.x-3.0 or x > view.end.x+3.0: continue
			var p := Vector2(x, y)
			canvas.draw_rect(Rect2(p-Vector2(2,0.43),Vector2(4,0.86)), SHADOW)
			canvas.draw_line(p-Vector2(1.8,0),p+Vector2(1.8,0),STEEL,0.44)
			for i in 5:
				var a := p + Vector2(-1.3+i*0.58,0.2)
				canvas.draw_line(a,a+Vector2(0.24,-0.4),Color("d6a653"),0.24)
	for x in [deck_rect.position.x, deck_rect.end.x]:
		if x < view.position.x-1.0 or x > view.end.x+1.0: continue
		for y in range(5, int(deck_rect.end.y), 6):
			var p := Vector2(x,y)
			canvas.draw_rect(Rect2(p-Vector2(0.52,1.9),Vector2(1.04,3.8)),SHADOW)
			canvas.draw_rect(Rect2(p-Vector2(0.27,1.65),Vector2(0.54,3.3)),STEEL)
			canvas.draw_line(p-Vector2(0,0.9),p+Vector2(0,0.9),Color("65c1c5"),0.14)

## 通往两个泵站的输水渠。用灯带提示当前占领点，避免近景只看到平铺地砖。
static func _draw_mains(canvas: CanvasItem, sites: Array, view: Rect2, world: Vector2, radius: float, active: Vector2) -> void:
	for location in sites:
		var site := Vector2(location[0], location[1])
		if absf(view.get_center().x-site.x) > view.size.x*0.5 + 5.0: continue
		var direction := Vector2.UP if site.y < world.y*0.5 else Vector2.DOWN
		var reach := minf(site.y, world.y-site.y) - 1.5
		var glow := Color(LIGHT,0.52) if site.is_equal_approx(active) else Color(COLD,0.28)
		for side in [-1,1]:
			var axis := site + Vector2.RIGHT * 3.2 * float(side)
			var a := axis + direction * (radius - 1.0)
			var b := axis + direction * reach
			canvas.draw_line(a,b,SHADOW,1.5)
			canvas.draw_line(a,b,STEEL,1.18)
			canvas.draw_line(a,b,SHADOW,0.66)
			canvas.draw_dashed_line(a,b,glow,0.23,0.65)
			for i in range(ceili(radius+2),int(reach),4):
				var p := axis + direction * i
				canvas.draw_rect(Rect2(p-Vector2(1,0.32),Vector2(2,0.64)),SHADOW)
				canvas.draw_rect(Rect2(p-Vector2(0.87,0.18),Vector2(1.74,0.36)),RIM)

static func _draw_lane(canvas: CanvasItem, spawn: Vector2, site: Vector2, radius: float, active: bool) -> void:
	var forward := spawn.direction_to(site)
	var edge := forward.orthogonal()
	var start := spawn + forward * 5.7
	var end := site - forward * (radius + 0.44)
	var stripe := Color(LIGHT,0.32) if active else Color(COLD,0.15)
	canvas.draw_line(start,end,Color(SHADOW,0.34),2.5)
	for side in [-1,1]:
		var offset := edge * 1.15 * float(side)
		canvas.draw_line(start+offset,end+offset,stripe,0.08)
	for i in range(4,int(start.distance_to(end)),6):
		var p := start + forward * i
		canvas.draw_polyline(PackedVector2Array([p-edge*0.55,p+forward*0.42,p+edge*0.55]),stripe,0.18)

static func _draw_pad(canvas: CanvasItem, pos: Vector2, tint: Color, radius: float) -> void:
	canvas.draw_circle(pos,radius,SHADOW)
	canvas.draw_circle(pos,radius-0.15,STEEL)
	canvas.draw_circle(pos,radius-0.4,Color("112d3b"))
	canvas.draw_arc(pos,radius-0.55,0,TAU,48,Color(tint,0.5),0.08)
	for i in 8:
		var a := i * TAU / 8.0
		canvas.draw_arc(pos,radius-0.22,a-0.23,a+0.23,8,Color(tint,0.55),0.17)

static func _draw_dock(canvas: CanvasItem, pos: Vector2, gate: Vector2, layout: Dictionary, tint: Color, team: int) -> void:
	var half := Vector2(layout.spawn_width, layout.spawn_height) * 0.5
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	for sign_y in [-1,1]:
		var side := Vector2(0,sign_y)
		var back := pos - forward * (half.x - 1.0) + side * half.y
		var front := pos + forward * half.x + side * half.y
		var corners := PackedVector2Array([back+forward*1.7, front-forward*1.1, front-side*1.1, front-side*3.5])
		canvas.draw_polyline(corners,SHADOW,0.58)
		canvas.draw_polyline(corners,Color(tint,0.6),0.12)
		canvas.draw_dashed_line(back-side*1.0,back-side*6.7,Color(tint,0.5),0.2,0.9)
	# 侧门是势力增援的独立入口，留出空间显示行进路线。
	canvas.draw_line(gate+Vector2.UP*3.0,gate+Vector2.DOWN*3.0,SHADOW,1.12)
	canvas.draw_dashed_line(gate+Vector2.UP*2.9,gate+Vector2.DOWN*2.9,Color(tint,0.46),0.16,0.4)
	for side in [Vector2.UP,Vector2.DOWN]:
		var p: Vector2 = gate + side * 3.0
		canvas.draw_line(p-forward*0.56,p+forward*0.56,tint,0.14)

static func _draw_pump(canvas: CanvasItem, pos: Vector2, r: float, beacon: Color, active: bool) -> void:
	var ink := beacon if active else COLD
	_draw_pad(canvas,pos,ink,r+0.6)
	canvas.draw_circle(pos,r-0.12,Color(ink,0.085 if active else 0.025))
	canvas.draw_arc(pos,r,0,TAU,80,Color(ink,0.92 if active else 0.32),0.16)
	for i in 12:
		var a := i*TAU/12
		var dir := Vector2.from_angle(a)
		canvas.draw_line(pos+dir*(r-0.57),pos+dir*(r-0.18),Color(ink,0.6),0.14)
	canvas.draw_circle(pos,1.8,SHADOW)
	canvas.draw_arc(pos,1.57,0,TAU,40,Color(ink,0.75),0.14)
	if active:
		# 三道水纹表示本轮开启的资源井。
		for i in range(-1,2):
			var p := pos + Vector2.DOWN * i * 0.5
			canvas.draw_polyline(PackedVector2Array([p+Vector2(-0.85,0), p+Vector2(-0.42,-0.15), p+Vector2(0.42,0.15), p+Vector2(0.85,0)]),ink,0.16)
	else:
		for x in [-0.3,0.3]:
			canvas.draw_line(pos+Vector2(x,-0.55),pos+Vector2(x,0.55),ink,0.22)

static func _draw_grid(canvas: CanvasItem, view: Rect2, visible: Rect2, scale: float) -> void:
	var spacing := 1 if scale >= 12.0 else 5
	var tint := Color("c0e5e7",0.26)
	for axis in 2:
		var a := (visible.position - view.position) * scale
		var b := (visible.end - view.position) * scale
		for i in range(ceili(visible.position[axis] / spacing)*spacing, floori(visible.end[axis])+1, spacing):
			a[axis] = (float(i) - view.position[axis]) * scale
			b[axis] = a[axis]
			canvas.draw_line(a,b,tint)

static func draw_minimap(canvas: CanvasItem, field: Rect2, sim) -> void:
	canvas.draw_rect(field,Color("102a37"))
	var density := field.size / Vector2(sim.rules.world_width,sim.rules.world_height)
	var active: Vector2 = Vector2.INF if sim.economy.stopped(sim) else sim.economy.center_pos()
	for location in sim.rules.economy.get("tide_sites", []):
		var site := Vector2(location[0],location[1])
		var end := field.position + site * density
		var tint := LIGHT if site.is_equal_approx(active) else COLD
		for team in 2:
			var start: Vector2 = field.position + sim.layout_pos(team,"spawn") * density
			canvas.draw_line(start,end,Color(tint,0.36),1.5,true)
		canvas.draw_arc(end,density.x*float(sim.rules.economy.center_capture_radius),0,TAU,20,Color(tint,0.75),1.2,true)
