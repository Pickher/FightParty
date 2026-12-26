extends Node3D
## Standalone, seekable model viewer. No game scene or simulation is loaded.
const Actor = preload("res://scripts/visuals/assault/trooper.gd")
const Boarding = preload("res://scripts/visuals/assault/boarding.gd")
const FontFace = preload("res://assets/NotoSansSC.ttf")
const FLOOR = preload("res://tools/art/assault/floor.gdshader")
const CLIPS := ["idle","move","limp","fire","death","burn","corrode","board","exit"]
const TITLES := ["持枪待命","小步跑进","负伤跛行","步枪连射","冲击倒地","燃烧挣扎","毒蚀倒地","登机撤离","着陆出舱"]
const LENGTHS := [1.5,2.8,3.52,2.33,1.875,3.92,3.875,Boarding.BOARD_DURATION,Boarding.EXIT_DURATION]
const GOLD := Color("ffc067")
const WHITE := Color("eef6ff")
const BLUE := Color("98cfdf")
var actor := Actor.new()
var team := Boarding.new()
var camera := Camera3D.new()
var floor_mat := ShaderMaterial.new()
var ui := Control.new()
var index := 0
var elapsed := 0.
var still := false
var repeat := false
var speed := 1.
var yaw := 0.
var pitch := 0.
var zoom := 1.
var top := false
var capture := ""
var frame := 0
var step := 0
var last := 8
var samples := 0
var fps := 24
var count := 0
var done := false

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
	_light(Vector3(-40,33,0),Color("fff0d3"),.79,true)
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
	add_child(actor)
	actor.setup()
	add_child(team)
	team.setup()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="): capture = arg.trim_prefix("out=")
		if arg.begins_with("first="): index = int(arg.trim_prefix("first="))
		if arg.begins_with("last="): last = int(arg.trim_prefix("last="))
		if arg.begins_with("fps="): fps = int(arg.trim_prefix("fps="))
		if arg.begins_with("sheets="): samples = int(arg.trim_prefix("sheets="))
	if capture:
		DirAccess.make_dir_recursive_absolute(capture)
		RenderingServer.frame_post_draw.connect(_save_frame)
	_start(index)

func _light(angles: Vector3, tint: Color, energy: float, shadow := false) -> void:
	var light := DirectionalLight3D.new()
	light.light_energy = energy
	light.light_color = tint
	light.rotation_degrees = angles
	light.shadow_enabled = shadow
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.directional_shadow_max_distance = 40.
	light.shadow_blur = 1.25
	add_child(light)

func _start(i: int) -> void:
	index = posmod(i,CLIPS.size())
	elapsed = 0.
	step = 0
	actor.visible = index < 7
	team.visible = not actor.visible
	floor_mat.set_shader_parameter("airfield",team.visible)
	if capture:
		count = samples if samples>0 else roundi(fps*LENGTHS[index])
		print("%s %d %d" % [CLIPS[index],frame,count])
	_display()

func _process(delta: float) -> void:
	if done: return
	if capture:
		if step>=count:
			if index==last:
				done = true
				get_tree().quit()
				return
			_start(index+1)
		elapsed = step*float(LENGTHS[index])/count
	elif not still:
		elapsed += delta*speed
		if elapsed>=LENGTHS[index]:
			_start(index if repeat else index+1)
	_display()

func _view(center: Vector3, size: float, angle: float, tilt: float) -> void:
	angle += yaw
	tilt = clampf((.852 if top else tilt)+pitch,.105,1.505)
	camera.size = size*zoom
	camera.position = center+Vector3(sin(angle)*cos(tilt),sin(tilt),cos(angle)*cos(tilt))*28.
	camera.look_at(center)

func _display() -> void:
	if team.visible: _airfield()
	else: _infantry()
	ui.queue_redraw()

func _infantry() -> void:
	var action: String = CLIPS[index]
	var length := actor.player.get_animation(action).length
	var falling := index>=4
	var fired := index==3
	var moving := index in [1,2]
	var t := elapsed/float(LENGTHS[index])
	var u := elapsed/length
	if falling: u = clampf((elapsed-.23)/length,0.,1.)
	else: u = fposmod(u,1.)
	actor.pose(action,u,PI*.5)
	var collapse := smoothstep(.03,.86,u) if index==4 else smoothstep(.36,.96,u)
	if not falling: collapse = 0.
	actor.position.z = -1.21*(1.-pow(1.-minf(1.,u*1.36),2.)) if index==4 else 0.
	var z := .28 if fired else .04
	var x := 0.
	if index==4: z = actor.position.z-.28*collapse
	if index==5: z = .31*collapse
	if index==6: x = -.36*collapse
	var angle := float([-.78,1.13,-1.57,-.94,1.31,-1.14,1.01][index])
	angle += (t-.5)*float([.64,1.08,.85,.54,.39,.84,.76][index])
	var size := 2.62+(.42 if fired or falling else 0.)
	_view(Vector3(x,.88-.61*collapse,z),size,angle,.196+.17*t+.38*collapse)
	floor_mat.set_shader_parameter("motion",1. if moving else 0.)
	floor_mat.set_shader_parameter("scroll",elapsed*(2.25 if index==1 else 1.125) if moving else 0.)
	floor_mat.set_shader_parameter("center",Vector2(x,z if falling else 0.))
	var radius := Vector2(.6,.46).lerp(Vector2(.69,1.26),collapse)
	if index==6: radius = radius.lerp(Vector2(1.27,.65),collapse)
	floor_mat.set_shader_parameter("radius",radius)
	floor_mat.set_shader_parameter("contact",.83)

func _airfield() -> void:
	var board := index==7
	team.sample(board,elapsed)
	var feet := PackedVector3Array()
	for soldier in team.crew:
		feet.append(soldier.position if soldier.visible else Vector3.UP*20.)
	floor_mat.set_shader_parameter("boots",feet)
	floor_mat.set_shader_parameter("radius",Vector2(.68,.96)*Boarding.SIZE)
	floor_mat.set_shader_parameter("pad_scale",Boarding.SIZE)
	floor_mat.set_shader_parameter("toe",Boarding.TOE.z)
	floor_mat.set_shader_parameter("center",Vector2.ZERO)
	floor_mat.set_shader_parameter("contact",.95-.57*team.lift)
	var wide := smoothstep(Boarding.BOARD_CLEAR-.84,Boarding.BOARD_CLEAR+.91,elapsed) if board else 1.-smoothstep(.98,2.93,elapsed)
	var approach := 1.-smoothstep(.24,2.42,elapsed) if board else 0.
	var fan := 0. if board else smoothstep(2.97,5.16,elapsed)
	var target := Vector3(0,1.35,Boarding.TOE.z-.18)
	target = target.lerp(Vector3(0,1.39,-2.3),approach)
	target = target.lerp(Vector3(0,1.20,Boarding.TOE.z-1.63),fan)
	target = target.lerp(Vector3(0,1.48+team.lift*.87,-.5),wide)
	var size := lerpf(5.52+2.33*approach+1.08*fan,7.37,wide)
	var angle := 2.12+.36*sin(elapsed*.37) if board else -2.11-.39*sin(elapsed*.385)
	var finish := 0. if board else smoothstep(Boarding.EXIT_CLEAR-.29,Boarding.EXIT_DURATION-.33,elapsed)
	target = target.lerp(Vector3(0,1.22,-2.81),finish)
	angle = lerpf(angle,-2.39,finish)
	_view(target,lerpf(size,9.83,finish),angle,.32+.16*wide+.14*fan+.095*approach+.045*finish)

func _save_frame() -> void:
	if done: return
	var path := capture.path_join("%05d.jpg"%frame)
	if get_viewport().get_texture().get_image().save_jpg(path,.958)!=OK:
		get_tree().quit(1)
	frame += 1
	step += 1

func _text(pos: Vector2, value: String, size: int, ink: Color) -> void:
	ui.draw_string(FontFace,pos+Vector2(1,2),value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,Color(0,0,0,.46))
	ui.draw_string(FontFace,pos,value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,ink)

func _hud() -> void:
	var viewport := ui.size
	if index>=7: ui.draw_rect(Rect2(18,18,291,94),Color("0b1521cc"))
	ui.draw_rect(Rect2(35,32,4,66),GOLD)
	_text(Vector2(55,49),"FIGHTPARTY     /     远征军      %02d  —  09" % (index+1),15,BLUE)
	_text(Vector2(53,94),"突击部队",34,WHITE)
	_text(Vector2(36,viewport.y-42),TITLES[index],25,GOLD)
	for i in CLIPS.size():
		var r := Rect2(38+i*19,viewport.y-27,15.,3.)
		ui.draw_rect(r,WHITE if i<index else Color("557180"))
		if i==index:
			r.size.x *= elapsed/float(LENGTHS[index])
			ui.draw_rect(r,GOLD)
	if not capture:
		_text(Vector2(viewport.x-326,42),"1 – 9   选动作      ← →   切换      空格   暂停",15,WHITE)
		_text(Vector2(viewport.x-530,viewport.y-32),"拖动旋转    滚轮缩放    T 俯视    L 循环    S 慢放    R 复位    [ ] 逐帧",15,BLUE)
		var status := ("暂停   " if still else "")+("循环   " if repeat else "")+("0.4 ×" if speed < 1. else "")
		_text(Vector2(36,viewport.y-84),status,16,BLUE)

func _unhandled_input(event: InputEvent) -> void:
	if capture: return
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		yaw -= event.relative.x*.008
		pitch += event.relative.y*.006
	if event is InputEventMouseButton and event.pressed:
		if event.button_index==MOUSE_BUTTON_WHEEL_UP: zoom = maxf(.32,zoom*.90)
		if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: zoom = minf(2.,zoom*1.11)
	if not event is InputEventKey or not event.pressed: return
	if event.keycode in [KEY_BRACKETLEFT,KEY_BRACKETRIGHT]:
		still = true
		elapsed = clampf(elapsed+(-1. if event.keycode==KEY_BRACKETLEFT else 1.)/fps,0.,LENGTHS[index])
	if event.echo: return
	if event.keycode >= KEY_1 and event.keycode <= KEY_9: _start(event.keycode-KEY_1)
	match event.keycode:
		KEY_LEFT: _start(index-1)
		KEY_RIGHT: _start(index+1)
		KEY_SPACE: still = not still
		KEY_T: top = not top
		KEY_S: speed = 1. if speed<1. else .4
		KEY_L: repeat = not repeat
		KEY_R:
			yaw = 0.
			pitch = 0.
			zoom = 1.
			top = false
			_start(index)
