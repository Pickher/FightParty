## 战前界面。共用 1440 × 900 设计尺寸，原生控件负责触屏命中和方向键导航。
extends Control

enum Page { HOME, OPTIONS, EXIT, SETUP, LEAVE, BATTLE, FACTION_PREVIEW }
const Catalog = preload("res://scripts/catalog.gd")
const MenuButtonView = preload("res://scripts/menu_button.gd")
const FONT = preload("res://assets/NotoSansSC.ttf")
const ART = preload("res://assets/menu/orbit.png")
const LOGO = preload("res://assets/menu/wordmark.svg")
const TAGLINE := "阵营博弈·势力增援"
# 阵营、势力与开局参数使用相同的两列。开局参数对双方共同生效。
const PANEL_LEFT := 66.0
const PANEL_WIDTH := 642.0
const COLUMN_STEP := 666.0
const PANEL_INSET := 22.0
const ROW_WIDTH := PANEL_WIDTH - 2 * PANEL_INSET
const GAP := 8.0
const RIVAL := Color("ff9a86")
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
var preview: Dictionary = Catalog.faction_previews.valkyrie
var preview_art: Texture2D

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
	preview_art = null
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
		Page.FACTION_PREVIEW:
			preview_art = load(preview.art)
			initial = _button(Rect2(1106,801,268,67),"返回战前设置","menu_back",true)
		Page.EXIT, Page.LEAVE:
			initial = _button(Rect2(449,489,247,62),"取消","menu_back")
			_button(Rect2(744,489,247,62),"退出游戏" if page==Page.EXIT else "返回主页",
				"menu_quit" if page==Page.EXIT else "menu_leave",true)
	for child in get_children():
		if child is MenuButtonView and not child.disabled and child.action == focus_action:
			initial = child
			break
	initial.grab_focus()
	queue_redraw()

func _button(rect: Rect2, caption: String, action: String, primary := false, selected := false) -> MenuButtonView:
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
	_button(Rect2(564,18,312,64),"阵营预览 · "+preview.name,"faction_preview")
	for team in 2:
		var x := PANEL_LEFT + team * COLUMN_STEP + PANEL_INSET
		_choice_row(Vector2(x,202),team,true)
		_choice_row(Vector2(x,398),team,false)
	var options: Dictionary = game.sim.rules.setup_options
	var column := 0
	for field in options:
		_setting_row(PANEL_LEFT + column * COLUMN_STEP + PANEL_INSET,field,options[field])
		column += 1
	_button(Rect2(66,763,171,67),"返回主页","menu_back")
	_button(Rect2(251,763,171,67),"恢复推荐","setup_reset")
	return _button(Rect2(1064,763,310,67),"确认，开始布阵","setup_confirm",true)

func _choice_row(origin: Vector2, team: int, faction: bool) -> void:
	var ids: Array = game.faction_ids.duplicate() if faction else game.force_info.keys()
	var choices: Array = game.race_choices if faction else game.force_choices
	var info: Dictionary = game.race_info if faction else game.force_info
	var prefix := "setup_race" if faction else "setup_force"
	# 只有一种可用势力时，双方直接显示该势力。
	if ids.size() > 1:ids.append("random")
	var width := (ROW_WIDTH - (ids.size() - 1) * GAP) / ids.size()
	for col in ids.size():
		var id: String = ids[col]
		var caption: String = "随机" if id == "random" else info[id].name
		var rect := Rect2(origin + Vector2(col * (width + GAP),0),Vector2(width,65))
		var btn := _button(rect,caption,"%s:%d:%s" % [prefix,team,id],false,choices[team] == id)
		if id != "random":
			btn.accent = Color(info[id].color).lightened(0.2)
		if faction and id != "random" and choices[1-team] == id:
			btn.mark_taken()

func _setting_row(x: float, field: String, option: Dictionary) -> void:
	var value := int(game.match_settings[field])
	var custom: bool = game.custom_fields.has(field)
	var col := 0
	var presets: Array = option.choices
	var width := (ROW_WIDTH - 2 * 54 - GAP * (presets.size()+2)) / (presets.size()+1)
	for choice in presets:
		var caption := "%d %s" % [int(choice),option.unit]
		if choice == option.recommended: caption += " ★"
		_button(Rect2(x+col*(width+GAP),623,width,61),caption,"setup_pick:%s:%d" % [field,choice],
			false,not custom and value == int(choice))
		col += 1
	var left := x + col * (width + GAP)
	_button(Rect2(left,623,54,61),"−","setup_step:%s:-1" % field)
	var label := "%d %s" % [value,option.unit] if custom else "自定义"
	_button(Rect2(left+54+GAP,623,width,61),label,"setup_custom:"+field,false,custom)
	_button(Rect2(x+ROW_WIDTH-54,623,54,61),"+","setup_step:%s:1" % field)

func _process(delta: float) -> void:
	if game.backgrounded: return
	time += delta
	queue_redraw()

func _draw() -> void:
	if page not in [Page.LEAVE,Page.FACTION_PREVIEW]:
		draw_texture_rect(ART,CANVAS,false)
	match page:
		Page.HOME:
			_draw_home()
		Page.SETUP:
			_draw_setup()
		Page.FACTION_PREVIEW:
			_draw_faction_preview()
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
	_tracked(Vector2(177,362),TAGLINE.left(4),23,30,GOLD)
	draw_circle(Vector2(304,354),3,MUTED)
	_tracked(Vector2(321,362),TAGLINE.right(4),23,30,ICE)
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
	var rules: Dictionary = game.sim.rules
	draw_rect(CANVAS,Color("04111ee6"))
	_text(Vector2(PANEL_LEFT,73),rules.map_name,42)
	_tracked(Vector2(268,67),"TIDAL NEXUS",17,14,CYAN)
	_text(Vector2(1048,66),"每 %d 波，潮汐井在南北两处切换" % int(rules.economy.tide_period),21,MUTED)
	draw_line(Vector2(66,100),Vector2(1374,100),Color("37637d"),1.5)
	draw_rect(Rect2(66,98,74,4),GOLD)
	for team in 2:
		_draw_side(team)
	var column := 0
	for field in rules.setup_options:
		var x := PANEL_LEFT + column * COLUMN_STEP + PANEL_INSET
		_text(Vector2(x,598),rules.setup_options[field].label,24)
		_text(Vector2(x+116,597),"双方相同",18,MUTED)
		column += 1
	draw_line(Vector2(66,725),Vector2(1374,725),Color("37637d"),1.5)
	var minutes := roundi((rules.first_wave_seconds + (rules.wave_limit-1)*game.match_settings.wave_seconds)/60.0)
	var summary := "%d 秒后出首波   ·   共 %d 波   ·   约 %d 分钟出满" % [rules.first_wave_seconds,rules.wave_limit,minutes]
	draw_string(FONT,Vector2(422,803),summary,HORIZONTAL_ALIGNMENT_CENTER,642,20,MUTED)

## 人物按横幅中的顺序标注，预览只显示定位，不读取战斗单位或触发选人。
func _draw_faction_preview() -> void:
	var navy := Color("061422")
	draw_rect(CANVAS,navy)
	draw_texture_rect(preview_art,Rect2(0,0,1440,576),false)
	draw_polygon(PackedVector2Array([Vector2(0,389),Vector2(1440,389),Vector2(1440,576),Vector2(0,576)]),
		PackedColorArray([Color(navy,0),Color(navy,0),navy,navy]))
	var width: float = CANVAS.size.x / preview.members.size()
	for i in preview.members.size():
		var member: Dictionary = preview.members[i]
		draw_string(FONT,Vector2(i*width,513),member.name,HORIZONTAL_ALIGNMENT_CENTER,width,28,ICE)
		draw_string(FONT,Vector2(i*width,549),member.role,HORIZONTAL_ALIGNMENT_CENTER,width,20,CYAN)
	draw_line(Vector2(66,578),Vector2(1374,578),Color("37637d"),1.5)
	draw_rect(Rect2(66,576,74,4),GOLD)
	_text(Vector2(66,624),preview.origin+"   /   "+preview.specialty,21,GOLD)
	_text(Vector2(64,688),preview.name,46)
	_tracked(Vector2(414,682),preview.callsign,18,18,CYAN)
	_text(Vector2(66,740),preview.flavor,23,MUTED)
	draw_line(Vector2(684,606),Vector2(684,750),Color("304d65"),1.5)
	_text(Vector2(732,624),"优势",21,Color("73e6b4"))
	_text(Vector2(732,661),preview.strength,22)
	_text(Vector2(732,706),"短板",21,RIVAL)
	_text(Vector2(732,743),preview.weakness,22)
	draw_line(Vector2(66,778),Vector2(1374,778),Color("37637d"),1.5)
	draw_circle(Vector2(72,835),5,GOLD)
	_text(Vector2(93,843),"阵营预览   ·   暂未开放选用",22,MUTED)

func _draw_side(team: int) -> void:
	var left := PANEL_LEFT + team * COLUMN_STEP
	var x := left + PANEL_INSET
	var side := "我方" if team == 0 else "电脑"
	var accent := CYAN if team == 0 else RIVAL
	var panel := MenuButtonView.outline(Rect2(left,130,PANEL_WIDTH,415),17)
	draw_colored_polygon(panel,Color("0a1d2ff3"))
	draw_polyline(panel,Color(accent,0.38),1.5,true)
	draw_rect(Rect2(left,128,80,4),accent)
	_text(Vector2(x,179),side+"阵营",26,accent)
	_text(Vector2(x+123,178),"决定可招募的兵种",20,MUTED)
	_text(Vector2(x+ROW_WIDTH-84,178),"不可重复",20,ICE)
	var race: String = game.race_choices[team]
	if race == "random":
		_text(Vector2(x,309),"随机选择一个未被对方占用的阵营。",20,MUTED)
	else:
		var profile: Dictionary = game.race_info[race]
		_text(Vector2(x,309),"优势",19,Color("73e6b4"))
		_text(Vector2(x+54,309),profile.strength,20)
		_text(Vector2(x+302,309),"短板",19,RIVAL)
		_text(Vector2(x+356,309),profile.weakness,20)
	draw_line(Vector2(x,336),Vector2(x+ROW_WIDTH,336),Color("304d65"),1.25)
	var force: String = game.force_choices[team]
	var info: Dictionary = game.force_info.get(force,{})
	_text(Vector2(x,377),side+"势力",26,accent)
	_text(Vector2(x+123,376),info.get("flavor","每波自动派出援军"),20,MUTED)
	_text(Vector2(x+ROW_WIDTH-84,376),"可以相同",20,ICE)
	var description: String = info.get("description","随机选择一种势力，本局固定。")
	_text(Vector2(x,507),"每波免费增援",19,GOLD)
	_text(Vector2(x+132,507),description,20)

func _draw_confirm() -> void:
	var exit := page == Page.EXIT
	draw_rect(CANVAS,Color("010712bb"))
	var panel := MenuButtonView.outline(Rect2(398,300,644,300),22)
	draw_colored_polygon(panel,Color("0b1a2bf9"))
	draw_polyline(panel,Color("507794"),1.5,true)
	draw_rect(Rect2(449,299,80,4),GOLD)
	_text(Vector2(449,376),"退出游戏？" if exit else "返回主页？",35)
	_text(Vector2(449,435),"确定要退出 FightParty 吗？" if exit else "当前对局将结束，已保存的阵容会保留。",22,MUTED)
