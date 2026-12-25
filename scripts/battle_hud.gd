## 对局界面共用主页的切角轮廓和图标配色。尺寸与输入都使用主场景的设计坐标。
extends RefCounted

const MenuButtonView = preload("res://scripts/menu_button.gd")
const Menu = preload("res://scripts/main_menu.gd")
const ICE := MenuButtonView.ICE
const CYAN := Color("55daff")
const GOLD := Color("ffc25f")
const DARK := Color("06192a")
const LINE := Color("36556b")
const GREEN := Color("75efb3")
const VIOLET := Color("ceabff")

var game
var logo := CanvasTexture.new()
var pointer := Vector2(-1,-1)

func _init(owner) -> void:
	game = owner
	logo.diffuse_texture = Menu.LOGO
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func plate(rect: Rect2, left: Color, right: Color, edge: Color, cut := 9.0) -> void:
	var shape := MenuButtonView.outline(rect, minf(cut, rect.size.y*0.35))
	game.draw_polygon(shape, PackedColorArray([left,right,right,right,left,left,left]))
	game.draw_polyline(shape,edge,1.2,true)

func brackets(rect: Rect2, color: Color, length := 14.0) -> void:
	for sx in [-1,1]:
		for sy in [-1,1]:
			var corner := rect.get_center()+rect.size*0.5*Vector2(sx,sy)
			game.draw_polyline(PackedVector2Array([corner-Vector2(sx*length,0),corner,corner-Vector2(0,sy*length)]),color,2)

func center_text(rect: Rect2, caption: String, size: int, color: Color, bold := false) -> void:
	var width := rect.size.x-8
	while size > 12 and game.FONT.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x > width:
		size -= 1
	var pos := Vector2(rect.position.x+4,roundf(rect.get_center().y+size*0.36))
	if bold:
		game.draw_string_outline(game.FONT,pos,caption,HORIZONTAL_ALIGNMENT_CENTER,width,size,1,color)
	game.draw_string(game.FONT,pos,caption,HORIZONTAL_ALIGNMENT_CENTER,width,size,color)

func button_skin(rect: Rect2, active := false, primary := false, enabled := true) -> Color:
	var hover := enabled and rect.has_point(pointer)
	var left := Color("173550") if active else Color("142b41")
	var right := Color("10344b") if active else Color("0b1c2c")
	var edge := CYAN if active else Color("39566d")
	var ink := CYAN if active else ICE
	if primary:
		left = Color("ffe194")
		right = Color("ffa632")
		edge = Color("ffe9a6")
		ink = DARK
	if hover:
		left = left.lightened(0.13)
		right = right.lightened(0.12)
		edge = ICE if primary else GOLD
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			left = left.darkened(0.2)
			right = right.darkened(0.2)
	plate(rect,left,right,edge,clampf(rect.size.x*0.08,4,10))
	if active or primary:
		game.draw_rect(Rect2(rect.position.x,rect.get_center().y-8,3,16),ink)
	return ink

## 图标居中绘制，避免依赖不同系统上的符号字体。
func _shape(origin: Vector2, points: Array, color: Color, line := 0.0) -> void:
	var path := PackedVector2Array()
	for i in range(0,points.size(),2):
		path.append(origin+Vector2(points[i],points[i+1]))
	if line>0:
		game.draw_polyline(path,color,line,true)
	else:
		game.draw_colored_polygon(path,color)

func resource_icon(center: Vector2, kind: String) -> void:
	match kind:
		"minerals":
			_shape(center,[-15,-1,-10,-7,-3,-4,-1,14,-11,10],Color("107ab6"))
			_shape(center,[-15,-1,-10,-7,-7,9],CYAN)
			_shape(center,[3,-2,14,-10,16,1,7,13,-1,14],Color("1aa8e8"))
			_shape(center,[3,-2,14,-10,10,-2,-1,14],Color("9ef4ff"))
			_shape(center,[-8,-6,0,-17,7,-9,3,7,-2,15],Color("43ccff"))
			_shape(center,[0,-17,7,-9,-2,15,1,-7],Color("1587d1"))
			_shape(center,[-8,-6,0,-17,1,-7],Color("d7fdff"))
			_shape(center,[-8,-6,1,-7,-2,15],Color("6ae6ff"))
		"gas":
			for x in [-8,8,0]:
				var p := center+Vector2(x,0 if x==0 else 4)
				var tint := GREEN if x==0 else Color("2eaf87")
				_shape(p,[-6,-8,-3,-12,3,-12,6,-8,6,8,3,12,-3,12,-6,8],Color("0a494e"))
				game.draw_rect(Rect2(p-Vector2(5,7),Vector2(10,14)),tint)
				game.draw_rect(Rect2(p-Vector2(3,6),Vector2(2,12)),Color.WHITE)
				for y in [-10,8]:
					game.draw_rect(Rect2(p+Vector2(-4,y),Vector2(8,2)),tint)
			game.draw_rect(Rect2(center-Vector2(3,15),Vector2(6,2)),Color("b1ffe1"))
		"cores":
			for i in 3:
				var a := i*TAU/3.0-PI*0.5
				game.draw_arc(center,14,a,a+1.7,12,VIOLET,2.5,true)
			_shape(center,[0,-12,5,-3,10,0,4,4,0,12,-4,4,-10,0,-5,-3],Color("9974f4"))
			_shape(center,[0,-12,0,12,-4,4,-10,0,-5,-3],VIOLET)
			_shape(center,[0,-6,4,0,0,6,-4,0],Color.WHITE)

func _icon(center: Vector2, icon: String, tint: Color) -> void:
	match icon:
		"home":
			_shape(center,[-11,0,0,-10,11,0],tint,2.3)
			_shape(center,[-8,-2,-8,9,-2,9,-2,3,2,3,2,9,8,9,8,-2],tint,2.1)
		"volume":
			_shape(center,[-11,-4,-6,-4,0,-10,0,10,-6,4,-11,4],tint)
			if game.volume>0:
				for r in [6,10]:game.draw_arc(center,r,-0.8,0.8,12,tint,2,true)
			else:
				_shape(center,[4,-3,11,3],tint,2)
				_shape(center,[4,3,11,-3],tint,2)
		"guide":
			_shape(center,[-9,-10,3,-10,9,-4,9,10,-9,10,-9,-10],tint,1.8)
			for y in [-4,0,4]:game.draw_line(center+Vector2(-5,y),center+Vector2(4,y),tint,1.6)
		"play":
			_shape(center,[-6,-10,10,0,-6,10],tint)
		"pause":
			for x in [-7,2]: game.draw_rect(Rect2(center+Vector2(x,-9),Vector2(5,18)),tint)
		"troops":
			for x in [-10,10,0]:
				var p := center+Vector2(x,-3 if x==0 else 1)
				var c := tint if x==0 else Color(tint,0.55)
				_shape(p,[-5,-6,-2,-9,2,-9,5,-6,4,0,0,3,-4,0],c)
				_shape(p,[-7,12,-7,7,-3,4,3,4,7,7,7,12],c)
		"economy":
			for i in 3:
				game.draw_rect(Rect2(center+Vector2(-10+7*i,2-i*6),Vector2(5,8+i*6)),tint)
		"target":
			game.draw_arc(center,9,0,TAU,24,tint,1.7,true)
			for dir in [Vector2.LEFT,Vector2.UP,Vector2.RIGHT,Vector2.DOWN]:
				game.draw_line(center+dir*6,center+dir*13,tint,2)
			game.draw_circle(center,2,tint)
		"clock":
			game.draw_arc(center,8,0,TAU,24,tint,1.6,true)
			_shape(center,[0,-5,0,0,4,2],tint,1.6)

func button(rect: Rect2, caption: String, action: String, active := false, icon := "", primary := false, size := 18) -> void:
	var ink := button_skin(rect,active,primary)
	game.buttons.append({"rect":rect,"action":action})
	var label := rect
	if icon!="":
		_icon(Vector2(rect.position.x+rect.size.x*0.19,rect.get_center().y),icon,ink if primary else CYAN)
		label.position.x += 30
		label.size.x -= 30
	center_text(label,caption,size,ink,primary or size>=21)

func _resource(x: float, kind: String, title: String, tint: Color, balance: Dictionary, rates: Dictionary) -> void:
	game.draw_line(Vector2(x,19),Vector2(x,65),LINE,1)
	resource_icon(Vector2(x+36,42),kind)
	game._text(Vector2(x+68,32),title,16,game.MUTED)
	if rates.has(kind):
		game._text(Vector2(x+114,32),"+%d / %d秒" % [int(rates[kind]),game.sim.rules.economy.income_seconds],15,tint)
	var unlimited: bool = kind == "minerals" and game.sim.debug_unlimited_minerals
	game._text(Vector2(x+67,65),"无限" if unlimited else str(balance[kind]),28,GOLD if unlimited else ICE)

func _wave(rect: Rect2) -> void:
	var sim = game.sim
	var limit := int(sim.rules.wave_limit)
	if sim.wave>=limit:
		center_text(rect,"最终决战  /  %d 波" % limit,21,game.CORAL)
		return
	var seconds := ceili(float(sim.ticks_to_next_wave())/float(sim.rules.tick_rate))
	var tint: Color = game.CORAL if seconds<=3 else GOLD
	var x := rect.position.x
	var y := rect.get_center().y
	center_text(Rect2(x+6,y-18,120,36),"第 %02d / %d 波" % [sim.wave+1,limit],18,ICE)
	_icon(Vector2(x+148,y),"clock",tint)
	center_text(Rect2(x+158,y-18,82,36),"%02d:%02d" % [seconds/60,seconds%60],21,tint,true)

func header() -> void:
	pointer = Vector2(-1,-1) if OS.has_feature("mobile") else game._design_point(game.get_local_mouse_position())
	var sim = game.sim
	game.draw_rect(Rect2(0,0,1440,900),Color("06111e"))
	game.draw_rect(Rect2(0,0,1440,82),Color("0a1c2d"))
	game.draw_line(Vector2(0,82),Vector2(1440,82),LINE)
	game.draw_texture_rect(logo,Rect2(28,9,117,53),false)
	game._text(Vector2(33,76),Menu.TAGLINE,14,game.MUTED)
	var balance: Dictionary = sim.wallet(0)
	var rates: Dictionary = {"minerals":0,"gas":0} if sim.economy.stopped(sim) else sim.economy.rates(0,sim.wave)
	_resource(322,"minerals","矿物",CYAN,balance,rates)
	var faction: Dictionary = game.race_info[sim.races[0]]
	for x in [538,734]:
		game.draw_line(Vector2(x,18),Vector2(x,65),LINE)
	game._text(Vector2(562,33),"我方阵营",16,game.MUTED)
	game._text(Vector2(562,65),faction.name,24,Color(faction.color))
	if not sim.forces.is_empty():
		var force: Dictionary = game.force_info[sim.forces[0]]
		var title := "我方势力"
		if not game.formation_panel.opened and not sim.finished:
			title = "势力策略"
			var rect := Rect2(746,9,174,64)
			var ink := button_skin(rect,game.force_tab)
			game.buttons.append({"rect":rect,"action":"force_panel"})
			_shape(Vector2(895,41),[-4,-7,3,0,-4,7],ink,2)
		game._text(Vector2(762,32),title,16,game.MUTED)
		game._text(Vector2(762,61),force.name,23,Color(force.color))
	if game.formation_panel.opened:
		var status := "战斗继续" if game.started and not game.paused else ("已暂停" if game.paused else "尚未开始")
		game.draw_circle(Vector2(200,42),4,CYAN if game.started and not game.paused else GOLD)
		game._text(Vector2(216,49),status,19,ICE)
		_wave(Rect2(1160,17,250,50))
		return
	button(Rect2(173,19,124,46),"返回主页","menu_home",false,"home",false,17)
	button(Rect2(934,19,90,46),"%d%%" % roundi(game.volume*100),"volume",false,"volume",false,16)
	debug_button()
	button(Rect2(1127,19,115,46),"玩法说明","help",false,"guide",false,17)
	var playing: bool = game.started and not game.paused
	var label := "开始准备" if not game.started else ("暂停战斗" if playing else "继续战斗")
	button(Rect2(1252,15,160,54),label,"start",false,"pause" if playing else "play",not playing,21)
	for team in 2:
		_base_status(team)
	plate(Rect2(595,88,250,42),Color("142c42"),Color("0e2134"),LINE)
	_wave(Rect2(595,88,250,42))

func debug_button() -> void:
	button(Rect2(1034,19,83,46),"Debug","debug",game.sim.debug_unlimited_minerals)

func _base_status(team: int) -> void:
	var sim = game.sim
	var left := team==0
	var tint: Color = CYAN if left else game.CORAL
	var hp := int(sim.bases[team])
	var anchor := Vector2(40 if left else 1400,109)
	_shape(anchor,[0,-12,10,-8,9,3,6,8,0,12,-6,8,-9,3,-10,-8,0,-12],tint,2)
	_shape(anchor,[-6,-5,0,-8,6,-5,5,3,0,8,-5,3],Color(tint,0.65))
	game._text(Vector2(61 if left else 1307,116),"我方基地" if left else "敌方基地",18,tint)
	center_text(Rect2(500 if left else 856,88,84,42),str(hp),19,ICE)
	var bar := Rect2(150 if left else 940,103,350,12)
	var capacity: float = sim.base_max_hp(team)
	var base: float = clampf(float(hp)/capacity,0,1)
	var shield: float = sim.base_extra_hp(team)/capacity
	game.draw_rect(bar.grow(2),Color("23374b"))
	var filled := Rect2(bar.position,Vector2(bar.size.x*base,bar.size.y))
	if not left:filled.position.x = bar.end.x-filled.size.x
	game.draw_rect(filled,tint)
	if shield>0:
		var extra := Rect2(filled.position,Vector2(bar.size.x*shield,bar.size.y))
		if left:extra.position.x = filled.end.x-extra.size.x
		game.draw_rect(extra,GOLD)
	game.draw_rect(Rect2(filled.position,Vector2(filled.size.x,3)),Color(Color.WHITE,0.25))
	for i in range(1,15):
		var x := bar.position.x+roundf(bar.size.x*i/15.0)
		game.draw_line(Vector2(x,103),Vector2(x,115),Color("071827"),2)

## 按当前种族的实际招募价格和限制判断首组部队何时可买。
func _can_recruit() -> bool:
	var sim = game.sim
	var available: Dictionary = sim.wallet(0)
	for kind in game.Catalog.recruitable_units(sim.catalog,sim.races[0]):
		if sim.resource_error(sim.unit_price(kind),available).is_empty() and sim.recruit_limit_error(0,kind).is_empty():
			return true
	return false

func _briefing(rect: Rect2) -> void:
	var sim = game.sim
	var deployed: bool = not sim.formations[0].is_empty()
	var heading := "准备出击" if deployed else "招募第一组部队"
	var message := "点击「开始准备」进入出兵倒计时。" if deployed else "打开「部队配置」招募并布阵。"
	var detail := "已编入 %d 组，每波自动出场。" % sim.formations[0].size() if deployed else "准备好后，点击右上角「开始准备」。"
	if not deployed and not _can_recruit():
		heading = "准备出战"
		message = "点击右上角「开始准备」获取收入。"
		detail = "矿物足够后，打开「部队配置」招募。"
	if not sim.forces.is_empty():
		var force: Dictionary = game.force_info[sim.forces[0]]
		detail = "%s   %s" % [force.name,force.description]
	plate(rect,Color("102b40f5"),Color("041321ed"),Color("63879f"),14)
	var p := rect.position
	var picture := Rect2(p+Vector2(12,12),Vector2(88,88))
	game.draw_texture_rect_region(Menu.ART,picture,Rect2(1054,82,384,384))
	brackets(picture,CYAN,10)
	game._text(p+Vector2(120,33),heading,21,GOLD)
	game._text(p+Vector2(120,65),message,17,ICE)
	game._text(p+Vector2(120,91),detail,16,game.MUTED)

func field(rect: Rect2) -> void:
	game.draw_rect(rect.grow(1),LINE,false,2)
	brackets(rect.grow(1),CYAN,22)
	game._draw_minimap()
	if game.placing_tower:
		if not game.tower_preview_visible:
			game.draw_rect(Rect2(rect.position,Vector2(rect.size.x,38)),Color("051624ee"))
			game._text(rect.position+Vector2(12,26),"拖动查看己方半场，轻点选择建造位置" if OS.has_feature("mobile") else "WASD 或拖动移动镜头，单击己方半场选择塔位",17,CYAN)
	elif not game.sim.finished:
		if game.paused:
			var pause_box := Rect2(rect.get_center()-Vector2(158,32),Vector2(316,64))
			plate(pause_box,Color("142d44fa"),Color("091928fa"),GOLD)
			center_text(pause_box,"已暂停  ·  可打开部队配置",21,GOLD)
		elif not game.started and game.battle_expanded:
			_briefing(Rect2(rect.position.x+16,rect.end.y-128,446,112))
		elif game.sim.wave==0 and game.sim.formations[0].is_empty() and _can_recruit():
			var hint := Rect2(rect.position.x+16,rect.end.y-64,340,48)
			plate(hint,Color("102b40f5"),Color("041321ed"),GOLD)
			center_text(hint,"资源已足够，打开「部队配置」招募",17,GOLD)
	_commands(rect.end.y+12,56 if game.battle_expanded else 44)

func _commands(y: float, h: float) -> void:
	button(Rect2(22,y,194,h),"部队配置","battle_layout",true,"troops",false,22)
	button(Rect2(230,y,126,h),"经济","economy",false,"economy",false,20)
	game._draw_tower_button(Rect2(370,y,207,h))
	var overview := is_equal_approx(game.camera_zoom,1.0)
	var close := is_equal_approx(game._camera_scale(),game.CLOSE_PIXELS_PER_CELL)
	game.draw_line(Vector2(613,y+4),Vector2(613,y+h-4),LINE)
	button(Rect2(650,y,84,h),"全图","camera_all",overview)
	button(Rect2(743,y,84,h),"近景","camera_close",close)
	for i in 3:
		button(Rect2(849+i*80,y,72,h),["己方","中线","敌方"][i],["camera_home","camera_middle","camera_enemy"][i])
	button(Rect2(1102,y,152,h),"跟随交战","camera_combat",game.camera_follow,"target")
	button(Rect2(1287,y,60,h),"−","camera_out",false,"",false,23)
	button(Rect2(1358,y,60,h),"+","camera_in",false,"",false,23)

func footer() -> void:
	var sim = game.sim
	var seconds: int = sim.tick/int(sim.rules.tick_rate)
	game.draw_line(Vector2(22,864),Vector2(1418,864),LINE)
	game.draw_rect(Rect2(22,863,52,3),CYAN)
	_icon(Vector2(32,882),"clock",CYAN)
	game._text(Vector2(49,888),"%02d:%02d" % [seconds/60,seconds%60],16,ICE)
	game._text(Vector2(123,888),"%d 个战场单位" % sim.units.size(),15,game.MUTED)
	if not game.formation_panel.opened:
		var view: Vector2 = game._camera_rect().size
		var nav := "拖动平移" if OS.has_feature("mobile") else "WASD / 拖动平移    + / − 缩放"
		var info := "全图总览" if is_equal_approx(game.camera_zoom,1.0) else "视野 %.0f × %.0f 格" % [view.x,view.y]
		center_text(Rect2(370,866,700,30),nav+"     /     "+info,15,game.MUTED)
	var fps := "%d FPS     " % Engine.get_frames_per_second() if game.show_fps else ""
	game.draw_string(game.FONT,Vector2(1080,888),fps+"v"+str(sim.rules.version),HORIZONTAL_ALIGNMENT_RIGHT,336,15,game.MUTED)
