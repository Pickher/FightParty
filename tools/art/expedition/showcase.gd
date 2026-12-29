extends Node3D
## A standalone model stage. No game scenes, simulated units or combat clocks.
const Actor = preload("res://tools/art/expedition/expedition_actor.gd")
const FontFace = preload("res://assets/NotoSansSC.ttf")
const FLOOR = preload("res://tools/art/expedition/floor.gdshader")
const NAMES := ["爆破手","阵地医疗兵","破阵战车","纵火狂徒","防卫运输机","远征之星"]
const CLIPS := [
	["idle","move","overload","fire_r","fire_l","death"],
	["idle","move","heal","death"],
	["idle","move","turn","fire","death"],
	["idle","move","turn","fire","death"],
	["idle","move","turn","fire","land","death"],
	["idle","move","turn","fire","lance","death"]]
const TITLES := {
	"idle":"待机","move":"行进","turn":"转向","overload":"机体过载","fire_r":"右臂榴弹",
	"fire_l":"左臂榴弹","heal":"定点治疗","land":"垂降起飞","lance":"主炮蓄能","death":"被毁"}
const GUNS := ["","","八弹连射","扇扫喷火","腹炮点射","舰炮齐射"]
const CAMERA_HEIGHT := [.84,.87,.57,.68,.69,.82]
const FIELD := [2.62,2.59,2.46,2.51,2.34,2.38]
const STRIDE := [1.26,1.48,1.38,3.55,3.8,3.42]
const GOLD := Color("ffc067")
const WHITE := Color("eef6ff")
const BLUE := Color("91c9dd")
var actor: Actor
var camera := Camera3D.new()
var floor_mat := ShaderMaterial.new()
var ui := Control.new()
var unit := 0
var index := 0
var lap := 0
var done := false
var phase := 0.
var still := false
var repeat := false
var fx := true
var speed := 1.
var yaw := 0.
var pitch := 0.
var zoom := 1.
var capture := ""
var shot_mode := false
var frame := 0
var clip_frame := 0
var last_unit := 5
var fps := 24
var total := 0

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0c1422")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("cfe1ff")
	env.ambient_light_energy = .55
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	_light(Vector3(-40,33,0),Color("fff0d3"),.86,true)
	_light(Vector3(-22,-141,0),Color("85caff"),1.03)
	_light(Vector3(-26,-64,0),Color("e1eaff"),.436)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(48,48)
	floor_mat.shader = FLOOR
	floor_mesh.mesh = plane
	floor_mesh.material_override = floor_mat
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mesh)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.draw.connect(_hud)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="): capture = arg.trim_prefix("out=")
		if arg.begins_with("first="): unit = int(arg.trim_prefix("first="))
		if arg.begins_with("last="): last_unit = int(arg.trim_prefix("last="))
		if arg.begins_with("fps="): fps = int(arg.trim_prefix("fps="))
		if arg == "sheets": shot_mode = true
	if capture:
		DirAccess.make_dir_recursive_absolute(capture)
		RenderingServer.frame_post_draw.connect(_save_frame)
	_select(unit)

func _light(angles: Vector3, tint: Color, energy: float, shadow := false) -> void:
	var light := DirectionalLight3D.new()
	light.light_energy = energy
	light.light_color = tint
	light.rotation_degrees = angles
	light.shadow_enabled = shadow
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.directional_shadow_max_distance = 13.
	light.shadow_blur = 1.25
	add_child(light)

func _select(n: int) -> void:
	if actor: actor.free()
	unit = posmod(n,NAMES.size())
	actor = Actor.new()
	add_child(actor)
	actor.setup(Actor.UNIT_KEYS[unit])
	_start(0)

func _start(i: int) -> void:
	index = posmod(i,CLIPS[unit].size())
	phase = 0.
	lap = 0
	clip_frame = 0
	var length := _duration()
	if capture:
		if index == 0: length = 1.22
		elif index == 1: length = length * (3 if unit < 4 else 1)
		elif _name() == "death": length += .35
		elif _name() in ["fire_r","fire_l","overload","heal","fire","lance"]: length *= 1.28
		total = 1 if shot_mode else roundi(fps*length)
		print("%s %s %d %d" % [actor.key,_name(),frame,total])
	_display()

func _name() -> String:
	return CLIPS[unit][index]

func _duration() -> float:
	return actor.player.get_animation(_name()).length

func _next() -> void:
	if index+1 < CLIPS[unit].size():
		_start(index+1)
	elif capture and unit == last_unit:
		done = true
		get_tree().quit()
	else:
		_select(unit+1)

func _process(delta: float) -> void:
	if capture:
		var fraction := float(clip_frame)/total
		phase = fraction
		if shot_mode: phase = float({"death":.74,"move":.23,"overload":.361,"fire_r":.385,"fire_l":.406,"lance":.592}.get(_name(),.50))
		elif index == 1 and unit < 4:
			lap = int(fraction*3.)
			phase = fposmod(fraction*3.,1.)
		elif _name()=="death": phase = minf(1.,float(clip_frame)/fps/_duration())
	elif not still:
		phase += minf(delta,.1)*speed/_duration()
		if phase >= 1.:
			if repeat:
				lap += 1
				phase = fposmod(phase,1.)
			else: _next()
	_display()

func _display() -> void:
	var action := _name()
	actor.sample(action,phase,fx)
	var moving := action=="move"
	var attack := action.begins_with("fire") or action in ["heal","lance"]
	var falling := action=="death"
	var angle := -.88
	if moving: angle = -1.14
	if attack: angle = -1.22
	if action=="fire_l": angle = -1.01
	if action=="overload": angle = -2.12
	if index==0: angle = -.78+phase*.46
	var tilt := .285 if unit<2 else (.57 if unit<4 else .615)
	if action=="fire" and unit == 4: tilt = .285
	if action=="turn": tilt = .81
	if action=="lance": tilt = .77
	if falling: tilt += phase*.21
	var pad := 1. if attack and unit>=2 else (.78 if attack else 0.)
	var height := float(CAMERA_HEIGHT[unit])
	if falling: height *= 1.-smoothstep(.18,.87,phase)*.59
	if action=="land": height -= .19*sin(PI*phase)
	var center := Vector3(0.,height,pad*.78)
	angle += yaw
	tilt = clampf(tilt+pitch,.105,1.505)
	camera.size = (float(FIELD[unit])+(.31 if attack or falling else 0.))*zoom
	camera.position = center+Vector3(sin(angle)*cos(tilt),sin(tilt),cos(angle)*cos(tilt))*7.
	camera.look_at(center)
	floor_mat.set_shader_parameter("motion",1. if moving else 0.)
	floor_mat.set_shader_parameter("scroll",float(STRIDE[unit])*(phase+lap) if moving else 0.)
	var radius := Vector2(.88,.54) if unit==0 else (Vector2(.49,.41) if unit==1 else Vector2(.92,1.04))
	floor_mat.set_shader_parameter("radius",radius)
	floor_mat.set_shader_parameter("contact",.76 if unit<4 or falling else .39)
	ui.queue_redraw()

func _save_frame() -> void:
	if done: return
	var output := capture.path_join("%05d.jpg"%frame)
	var result := get_viewport().get_texture().get_image().save_jpg(output,.946)
	if result != OK:
		push_error(error_string(result))
		get_tree().quit(1)
		return
	frame += 1
	clip_frame += 1
	if clip_frame >= total: _next()

func _text(pos: Vector2, value: String, size: int, ink: Color) -> void:
	ui.draw_string(FontFace,pos+Vector2(1,2),value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,Color(0,0,0,.46))
	ui.draw_string(FontFace,pos,value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,ink)

func _hud() -> void:
	var size := ui.size
	ui.draw_rect(Rect2(35,32,4,66),GOLD)
	_text(Vector2(55,49),"FIGHTPARTY     /     远征军      %02d  —  06" % (unit+1),15,BLUE)
	_text(Vector2(53,94),NAMES[unit],34,WHITE)
	var name_text: String = GUNS[unit] if _name()=="fire" else TITLES[_name()]
	if unit<2 and _name()=="death": name_text = "阵亡"
	if unit>=4 and index==1: name_text = "巡航"
	if unit>=4 and index==0: name_text = "悬停"
	_text(Vector2(36,size.y-42),name_text,25,GOLD)
	var step_size: float = 118./CLIPS[unit].size()
	for i in CLIPS[unit].size():
		var r := Rect2(38+step_size*i,size.y-27,step_size-4.,3)
		ui.draw_rect(r,WHITE if i < index else Color("547180"))
		if i==index:
			r.size.x *= phase
			ui.draw_rect(r,GOLD)
	if not capture:
		_text(Vector2(size.x-388,42),"1 – 6   换兵种      ← →   动作      空格   暂停",16,WHITE)
		_text(Vector2(size.x-468,size.y-32),"拖动旋转    滚轮缩放    F 特效    L 循环    S 慢放    R 复位",15,BLUE)
		_text(Vector2(36,size.y-87),("暂停   " if still else "")+("循环   " if repeat else "")+("0.4 ×" if speed < 1 else ""),16,BLUE)

func _unhandled_input(event: InputEvent) -> void:
	if capture: return
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		yaw -= event.relative.x*.008
		pitch += event.relative.y*.006
	if event is InputEventMouseButton and event.pressed:
		if event.button_index==MOUSE_BUTTON_WHEEL_UP: zoom = maxf(.43,zoom*.90)
		if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: zoom = minf(2.,zoom*1.11)
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode >= KEY_1 and event.keycode <= KEY_6: _select(event.keycode-KEY_1)
		match event.keycode:
			KEY_LEFT: _start(index-1)
			KEY_RIGHT: _start(index+1)
			KEY_SPACE: still = not still
			KEY_F: fx = not fx
			KEY_S: speed = 1. if speed<1. else .4
			KEY_L: repeat = not repeat
			KEY_R:
				yaw = 0.
				pitch = 0.
				zoom = 1.
				phase = 0.
