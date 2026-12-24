## 战前界面。共用 1440 × 900 设计尺寸，原生控件负责触屏命中和方向键导航。
extends Control

enum Page { HOME, OPTIONS, EXIT, SETUP, LEAVE, BATTLE }
const MenuButtonView = preload("res://scripts/menu_button.gd")
const FONT = preload("res://assets/NotoSansSC.ttf")
const ART = preload("res://assets/menu/orbit.png")
const LOGO = preload("res://assets/menu/wordmark.svg")
const TAGLINE := "3v3自走棋大战场"
const ICE := MenuButtonView.ICE
const CYAN := MenuButtonView.CYAN
const GOLD := MenuButtonView.GOLD
const MUTED := Color("adc6d8")
const CANVAS := Rect2(0,0,1440,900)
const VOLUME_BAR := Rect2(288,282,270,64)

var game
var page := Page.HOME
var time := 0.0
var save_error := false
var slider: HSlider
var embers: Array[Vector4] = []

func _ready() -> void:
	size = CANVAS.size
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_force_pass_scroll_events = false
	game.resized.connect(_resize_menu)
	_resize_menu()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 34:
		embers.append(Vector4(rng.randf_range(240,1360),rng.randf_range(225,640),rng.randf(),rng.randf_range(0.05,0.12)))

func _resize_menu() -> void:
	scale = game.size / CANVAS.size

func show_page(next: Page, focus_action := "") -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	slider = null
	page = next
	visible = page != Page.BATTLE
	set_process(page == Page.HOME and game.menu_motion)
	if not visible:
		return
	var initial: Control
	match page:
		Page.HOME:
			initial = _button(Rect2(100,431,406,80),"开始游戏","menu_start")
			_button(Rect2(100,529,406,80),"设置","menu_options")
			_button(Rect2(100,627,406,80),"退出游戏","menu_exit")
		Page.OPTIONS:
			_build_options()
			initial = slider
		Page.SETUP:
			initial = _build_setup()
		Page.EXIT, Page.LEAVE:
			initial = _button(Rect2(449,489,247,62),"取消","menu_back")
			_button(Rect2(744,489,247,62),"退出游戏" if page==Page.EXIT else "返回主页",
				"menu_quit" if page==Page.EXIT else "menu_leave",true)
	for child in get_children():
		if child is MenuButtonView and child.action == focus_action:
			initial = child
			break
	initial.grab_focus()
	queue_redraw()

func _button(rect: Rect2, caption: String, action: String, primary := false, selected := false) -> BaseButton:
	var btn := MenuButtonView.new()
	btn.caption = caption
	btn.action = action
	btn.primary = primary
	btn.highlight_focus = page in [Page.HOME,Page.EXIT,Page.LEAVE]
	btn.selected = selected
	btn.position = rect.position
	btn.size = rect.size
	btn.pressed.connect(game.handle_action.bind(action))
	add_child(btn)
	return btn

func _build_options() -> void:
	slider = HSlider.new()
	slider.position = VOLUME_BAR.position
	slider.size = VOLUME_BAR.size
	slider.step = 5
	slider.value = roundi(game.volume*100)
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# 保留原生滑动、点击和键盘调节，自绘分段刻度。
	for style in ["slider","grabber_area","grabber_area_highlight","focus"]:
		slider.add_theme_stylebox_override(style,StyleBoxEmpty.new())
	for icon in ["grabber","grabber_highlight"]:
		slider.add_theme_icon_override(icon,PlaceholderTexture2D.new())
	slider.value_changed.connect(func(value): game.handle_action("option_volume:%d" % int(value)))
	slider.focus_entered.connect(queue_redraw)
	slider.focus_exited.connect(queue_redraw)
	add_child(slider)
	_toggle(375,"option_fps",game.show_fps)
	_toggle(465,"option_motion",game.menu_motion)
	if not OS.has_feature("mobile"):
		_toggle(555,"option_fullscreen",game.fullscreen)
	_button(Rect2(100,676,245,66),"恢复默认","option_reset")
	_button(Rect2(371,676,274,66),"返回主页","menu_back",true)

func _toggle(y: float, action: String, on: bool) -> void:
	_button(Rect2(288,y,170,58),"关闭",action+":0",false,not on)
	_button(Rect2(475,y,170,58),"开启",action+":1",false,on)

func _build_setup() -> Control:
	var rules: Dictionary = game.sim.rules
	var races: Dictionary = rules.race_setup
	for team in 2:
		var col := 0
		for race in game.Catalog.RACES + ["random"]:
			var caption: String = game._race_name(race)
			if race == races.recommended[team]: caption += " ★"
			_button(Rect2(96+col*155,220+team*121,142,58),caption,
				"setup_race:%d:%s" % [team,race],false,game.race_choices[team]==race)
			col += 1
	var y := 462
	for field in rules.setup_options:
		var option: Dictionary = rules.setup_options[field]
		var value := int(game.match_settings[field])
		var custom: bool = game.custom_fields.has(field)
		var col := 0
		for choice in option.choices:
			var caption := "%d %s" % [int(choice),option.unit]
			if choice == option.recommended: caption += " ★"
			_button(Rect2(96+col*155,y,142,58),caption,"setup_pick:%s:%d" % [field,choice],
				false,not custom and value==int(choice))
			col += 1
		_button(Rect2(561,y,124,58),"自定义","setup_custom:"+field,false,custom)
		if custom:
			_button(Rect2(698,y,48,58),"−","setup_step:%s:-1" % field)
			_button(Rect2(819,y,48,58),"+","setup_step:%s:1" % field)
		y += 121
	_button(Rect2(96,737,171,64),"返回主页","menu_back")
	_button(Rect2(281,737,171,64),"恢复推荐","setup_reset")
	return _button(Rect2(564,737,302,64),"确认，开始布阵","setup_confirm",true)

func _process(delta: float) -> void:
	if game.backgrounded: return
	time += delta
	queue_redraw()

func _draw() -> void:
	if page != Page.LEAVE:
		draw_texture_rect(ART,CANVAS,false)
	match page:
		Page.HOME:
			_draw_home()
		Page.SETUP:
			_draw_setup()
		Page.OPTIONS:
			_draw_options()
		Page.EXIT, Page.LEAVE:
			_draw_confirm()

func _text(pos: Vector2, text: String, pixels: int, color := ICE) -> void:
	draw_string(FONT,pos,text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,color)

func _tracked(pos: Vector2, text: String, pixels: int, spacing: float, color: Color) -> void:
	for letter in text:
		_text(pos,letter,pixels,color)
		pos.x += spacing

func _draw_home() -> void:
	if game.menu_motion:
		_draw_embers()
	draw_texture_rect(LOGO,Rect2(98,132,406,183),false)
	draw_line(Vector2(104,354),Vector2(156,354),Color(CYAN,0.75),1.5)
	draw_line(Vector2(452,354),Vector2(504,354),Color(CYAN,0.75),1.5)
	_text(Vector2(184,362),TAGLINE.left(3),25,GOLD)
	_tracked(Vector2(242,361),TAGLINE.substr(3),21,32,ICE)
	# 屏底快捷键只在使用桌面输入的设备上提示。
	draw_line(Vector2(100,804),Vector2(1340,804),Color("78bbe455"),1)
	draw_rect(Rect2(100,803,44,3),CYAN)
	if not OS.has_feature("mobile"):
		for offset in [100,136]:
			draw_rect(Rect2(offset,831,28,26),Color(MUTED,0.7),false,1.3)
			var mid := Vector2(offset+14,844)
			var dy := 4 if offset==100 else -4
			draw_polyline(PackedVector2Array([mid+Vector2(-6,dy),mid-Vector2(0,dy),mid+Vector2(6,dy)]),ICE,2,true)
		_text(Vector2(177,850),"选择",17,MUTED)
		draw_rect(Rect2(245,831,68,26),Color(MUTED,0.7),false,1.3)
		_text(Vector2(254,850),"ENTER",16)
		_text(Vector2(326,850),"确认",17,MUTED)
	draw_circle(Vector2(1103,844),4,CYAN)
	_text(Vector2(1117,850),"离线模式",17,ICE)
	draw_line(Vector2(1210,835),Vector2(1210,853),Color(MUTED,0.6),1)
	_text(Vector2(1233,850),"VER.  "+str(game.sim.rules.version),17,MUTED)

## 火星沿着枪口向上漂移，淡入淡出，固定相位不消耗战局随机数。
func _draw_embers() -> void:
	for ember in embers:
		var t := fposmod(time*ember.w+ember.z,1.0)
		var p := Vector2(ember.x+t*145,910-t*ember.y)
		var glow := Color(GOLD,sin(t*PI)*0.72)
		var trail := Vector2(65,-44)*ember.w
		draw_line(p,p+trail,Color(glow,glow.a*0.16),5,true)
		draw_line(p,p+trail,glow,1.4,true)

## 左侧渐变遮罩，给设置文字留出对比度，保留右侧角色。
func _header(title: String, subtitle: String, y: float, width: float) -> void:
	var shade := Color("04101df2")
	draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(width,0),Vector2(width+320,0),
		Vector2(width+320,900),Vector2(width,900),Vector2(0,900)]),
		PackedColorArray([shade,shade,Color(shade,0),Color(shade,0),shade,shade]))
	_text(Vector2(96,y),title,42)
	_tracked(Vector2(300,y-4),subtitle,17,14,CYAN)
	draw_line(Vector2(96,y+32),Vector2(width,y+32),Color("37637d"),1.5)
	draw_rect(Rect2(96,y+30,74,4),GOLD)

func _draw_options() -> void:
	_header("游戏设置","OPTIONS",199,645)
	_text(Vector2(100,322),"音效音量",23)
	_text(Vector2(100,412),"显示帧率",23)
	_text(Vector2(100,502),"主页动效",23)
	if not OS.has_feature("mobile"):
		_text(Vector2(100,592),"全屏显示",23)
	for i in 20:
		var fill := (GOLD if slider.has_focus() else CYAN) if i<roundi(game.volume*20) else Color("28475f")
		draw_rect(Rect2(288+i*13.5,302,10,25),fill)
	_text(Vector2(578,322),"%d%%" % roundi(game.volume*100),23,GOLD if slider.has_focus() else ICE)
	if save_error:
		_text(Vector2(100,782),"设置保存失败",18,GOLD)

func _draw_setup() -> void:
	_header("开局设置","MATCH SETUP",106,869)
	var rules: Dictionary = game.sim.rules
	_text(Vector2(549,101),"首次交战后公开种族   ·   ★ 推荐",19,MUTED)
	for team in 2:
		_text(Vector2(96,201+team*121),rules.race_setup.labels[team],22)
	var y := 443
	for field in rules.setup_options:
		_text(Vector2(96,y),rules.setup_options[field].label,22)
		if game.custom_fields.has(field):
			draw_string(FONT,Vector2(746,y+55),str(game.match_settings[field]),HORIZONTAL_ALIGNMENT_CENTER,73,21,CYAN)
		y += 121
	var minutes := roundi((rules.first_wave_seconds + (rules.wave_limit-1)*game.match_settings.wave_seconds)/60.0)
	_text(Vector2(96,691),"共 %d 波，出满约 %d 分钟。之后先没有可攻击部队的一方失败。" % [rules.wave_limit,minutes],19,MUTED)

func _draw_confirm() -> void:
	var exit := page == Page.EXIT
	draw_rect(CANVAS,Color("010712bb"))
	var panel := MenuButtonView.outline(Rect2(398,300,644,300),22)
	draw_colored_polygon(panel,Color("0b1a2bf9"))
	draw_polyline(panel,Color("507794"),1.5,true)
	draw_rect(Rect2(449,299,80,4),GOLD)
	_text(Vector2(449,376),"退出游戏？" if exit else "返回主页？",35)
	_text(Vector2(449,435),"确定要退出 FightParty 吗？" if exit else "当前对局将结束，已保存的阵容会保留。",22,MUTED)
