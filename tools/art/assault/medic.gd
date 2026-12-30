extends Node3D
## Review the actual battlefield actors on fixed paths, without a match.
const Actor := preload("res://scripts/visuals/assault/medic.gd")
const Lift := preload("res://tools/art/assault/medic_airlift.gd")
const Trooper := preload("res://scripts/visuals/assault/trooper.gd")
const Heavy := preload("res://scripts/visuals/assault/demolisher.gd")
const FloorShader := preload("res://tools/art/assault/floor.gdshader")
const DATA := "res://data/forces/远征军/阵地医疗兵/unit.json"
const INK := Color("edf7ff")
const GOLD := Color("78f2d1")
const ICE := Color("9ecad9")
const TITLES := ["待命与转向","跟队小跑","切换伤员","后撤治疗","止疼剂","登机","低空投放","普通阵亡","火焰焚毁","酸液腐蚀"]
const NOTES := ["观察前线","跟随与追赶","每 0.5 秒治疗一次    /    换人间隔 0.3 秒","后撤避险    /    右手保持治疗","左腕施药    /    右手持续治疗另一名队友    ·    0.50 ×","沿跳板进入后舱","机腹投放    /    屈膝缓冲","受击跪倒","踉跄    /    跪倒    /    化灰","失力倒地    /    保留可回收遗体"]
const LENGTH := [2.,2.,3.5,2.25,3.,2.5,2.5,2.5,3.25,3.25]
var actor := Actor.new()
var lift := Lift.new()
var soldier := Trooper.new()
var heavy := Heavy.new()
var camera := Camera3D.new()
var deck := ShaderMaterial.new()
var hud := Control.new()
var font := SystemFont.new()
var scene := 0
var seconds := 0.
var paused := false
var loop := false
var top := false
var yaw := 0.
var speed := 1.
var frame := 0
var output := ""
var fps := 24
var sheets := 0
var step := 0
var data: Dictionary
func _ready() -> void:
	get_window().content_scale_size = Vector2i(1152,648)
	get_viewport().msaa_3d = Viewport.MSAA_2X
	RenderingServer.directional_shadow_atlas_set_size(1024,true)
	data = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0b1723")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d8e6ff")
	env.ambient_light_energy = .54
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	for i in 3:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = [Vector3(-49,33,0),Vector3(-22,-133,0),Vector3(-24,-27,0)][i]
		light.light_energy = [.78,.91,.386][i]
		light.light_color = [Color("fff0da"),Color("81bbff"),Color("e3edff")][i]
		light.shadow_enabled = i==0
		light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		light.directional_shadow_max_distance = 32.
		light.shadow_blur = 1.42
		add_child(light)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(150,150)
	ground.mesh = plane
	deck.shader = FloorShader
	ground.material_override = deck
	add_child(ground)
	add_child(actor)
	actor.setup()
	for body in [lift,soldier,heavy]:
		add_child(body)
		body.setup()
	var canvas := CanvasLayer.new()
	add_child(canvas)
	canvas.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	font.font_names = PackedStringArray(["Noto Sans CJK SC","Microsoft YaHei","PingFang SC","Noto Sans SC"])
	font.font_weight = 600
	hud.draw.connect(_caption)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("first="): scene = clampi(int(arg.trim_prefix("first="))-1,0,LENGTH.size()-1)
		if arg=="top": top = true
		if arg.begins_with("out="): output = arg.trim_prefix("out=")
		if arg.begins_with("fps="): fps = maxi(1,int(arg.trim_prefix("fps=")))
		if arg.begins_with("sheets="): sheets = int(arg.trim_prefix("sheets="))
	if output:
		DirAccess.make_dir_recursive_absolute(output)
		RenderingServer.frame_post_draw.connect(_capture)
	_sample()
func _view(center: Vector3, size: float, azimuth: float, tilt: float) -> void:
	var a := azimuth+yaw
	var b := .852 if top else tilt
	camera.position = center+Vector3(sin(a)*cos(b),sin(b),cos(a)*cos(b))*16.
	camera.look_at(center)
	camera.size = size

func _care(t: float, u: float) -> void:
	var weapon: Dictionary = data.attack_modes[0].delivery
	var period: float = weapon.tick_interval
	var delay: float = weapon.switch_delay
	var distance := 0.
	var pace := 0.
	var turn := 0.
	var dose := -1.
	var raise_arm := 1.
	var clock := t
	heavy.position = Vector3(-.91,0.,3.39)
	heavy.rotation.y = -1.4
	heavy.sample(t)
	soldier.position = Vector3(1.38,0.,1.84)
	soldier.pose("idle",fposmod(t/2.6,1.),1.35)
	var aim := heavy.position+Vector3.UP*1.25
	var recipient := soldier.position+Vector3.UP*1.12
	if scene==2:
		var swap := smoothstep(1.53,1.53+delay,t)
		actor.beam_enabled = t<1.53 or t>=1.53+delay
		turn = sin(PI*swap)
		raise_arm = Actor._pulse(t,.02,.245,3.097,3.46)
		aim = aim.lerp(recipient,swap)
		clock = t-(1.53+delay if swap>0. else .12)
		_view(Vector3(.14,1.01,1.62),4.67,-1.55-.32*u,.64+.087*u)
	elif scene==3:
		distance = 2.83*smoothstep(.13,2.15,t)
		var r := clampf((t-.13)/2.02,0.,1.)
		pace = 2.83*6.*r*(1.-r)/2.02
		heavy.position = Vector3(.26,0.,1.86)
		actor.position.z = -distance
		aim = heavy.position+Vector3.UP*1.25
		_view(Vector3(0.,1.05,.96-distance*.5),3.99+distance*.6,-1.31+.34*u,.26+.12*u)
	else:
		dose = t-.38
		_view(Vector3(.04,.943,1.59),5.06,1.21+.18*u,.56+.146*u)
	var ray := aim-actor.position
	actor.rotation.y = atan2(ray.x,ray.z)
	actor.sample(t,distance,pace,PI,turn,raise_arm,actor.to_local(aim),dose,-1.,"",
			actor.to_local(recipient),fposmod(clock,period)/period)

func _sample() -> void:
	var t := seconds
	var u: float = t/LENGTH[scene]
	lift.visible = scene in [5,6]
	heavy.visible = scene in [2,3,4]
	soldier.visible = scene in [2,4]
	actor.visible = not lift.visible
	actor.transform = Transform3D.IDENTITY
	actor.beam_enabled = true
	var contact := 1.
	var scroll := 0.
	var shadow := Vector2.ZERO
	var radius := Vector2(.55,.61)
	match scene:
		0:
			var pivot := smoothstep(.44,1.18,t)-.64*smoothstep(1.34,1.97,t)
			var turn := Actor._pulse(t,.31,.56,.66,1.05)-.62*Actor._pulse(t,1.22,1.43,1.55,1.94)
			actor.rotation.y = -.63+1.28*pivot
			actor.sample(t,0.,0.,0.,turn)
			_view(Vector3(0.,.91,0.),2.62,.08-.5*u,.175+.102*u)
		1:
			var pace: float = data.speed*Actor.CELLS_TO_METRES
			scroll = t*pace
			actor.sample(t,scroll,pace)
			_view(Vector3(0.,.915,.12),2.89,-.62-1.25*u,.2+.13*u)
		2,3,4:
			_care(t*.5 if scene==4 else t,u)
			shadow = Vector2(actor.position.x,actor.position.z)
		5,6:
			lift.sample(scene==5,u,camera,yaw,top)
			shadow = Vector2(lift.feet.x,lift.feet.z)
			contact = 1.-smoothstep(.0,1.21,lift.feet.y)
		_:
			var age := t-.19
			var style: String = ["death","burn","corrode"][scene-7]
			var fall := smoothstep(.19,.96,age)
			var drift := .56*fall
			var width := 3.01
			if scene==8:
				drift = 1.29*minf(.89,maxf(0.,age))
				fall = smoothstep(.69,1.32,age)
				contact = 1.-smoothstep(1.91,2.78,age)
				width = 3.21
			elif scene==9:
				age = minf(age,2.60)
				fall = smoothstep(.71,1.82,age)
				drift = .52*fall
			actor.sample(t,0.,0.,0.,0.,0.,Vector3.ZERO,-1.,age,style)
			shadow.y = drift
			radius.y += fall*.68
			_view(Vector3(0.,.95-(.34 if scene==8 else .51)*fall,drift+(.36 if scene==8 else .19)),width+.42*fall,-1.13+.45*u,.265+.44*fall)
	deck.set_shader_parameter("contact",contact)
	deck.set_shader_parameter("radius",radius)
	deck.set_shader_parameter("center",shadow)
	deck.set_shader_parameter("motion",float(scene==1))
	deck.set_shader_parameter("scroll",scroll)
	hud.queue_redraw()

func _process(delta: float) -> void:
	if output:
		var count := sheets if sheets>0 else roundi(LENGTH[scene]*fps)
		if step>=count:
			if scene==LENGTH.size()-1:
				RenderingServer.frame_post_draw.disconnect(_capture)
				get_tree().quit()
				return
			step = 0
			scene += 1
		seconds = LENGTH[scene]*(step+.38)/count if sheets>0 else float(step)/fps
	elif not paused:
		seconds += delta*speed
		if seconds>=LENGTH[scene]:
			seconds -= LENGTH[scene]
			if not loop: scene = (scene+1)%LENGTH.size()
	_sample()

func _capture() -> void:
	var file := output.path_join("%05d.jpg"%frame)
	if get_viewport().get_texture().get_image().save_jpg(file,.962)!=OK: get_tree().quit(1)
	step += 1
	frame += 1

func _text(x: float, y: float, s: String, size: int, color: Color) -> void:
	hud.draw_string(font,Vector2(x+1,y+2),s,HORIZONTAL_ALIGNMENT_LEFT,-1,size,Color(0,0,0,.64))
	hud.draw_string(font,Vector2(x,y),s,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func _caption() -> void:
	var scale_hud := hud.size.y/648.
	var w := hud.size.x/scale_hud
	hud.draw_set_transform(Vector2.ZERO,0.,Vector2.ONE*scale_hud)
	if lift.visible:
		hud.draw_rect(Rect2(26,19,224,74),Color(.012,.052,.082,.81))
	hud.draw_rect(Rect2(36,30,4,50),GOLD)
	_text(52,47,"远征军    /    阵地医疗兵",17,GOLD)
	_text(50,79,TITLES[scene],27,INK)
	_text(w-117,50,"%02d  /  10"%(scene+1),17,ICE)
	_text(36,600,NOTES[scene],18,INK)
	if not output:
		_text(w-343,600,"空格 暂停     1–0 切换     V 俯视     L 循环",14,ICE)
	var span := (w-72.)/10.
	for i in 10:
		var line := Rect2(36.+span*i,616.,span-6.,3.)
		hud.draw_rect(line,Color("38556a"))
		if i<=scene:
			if i==scene: line.size.x *= seconds/LENGTH[scene]
			hud.draw_rect(line,GOLD if i==scene else ICE)

func _unhandled_input(e: InputEvent) -> void:
	if output: return
	if e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		yaw += e.relative.x*.009
	if not e is InputEventKey or not e.pressed or e.echo: return
	if e.keycode>=KEY_0 and e.keycode<=KEY_9:
		scene = 9 if e.keycode==KEY_0 else e.keycode-KEY_1
		seconds = 0.
		yaw = 0.
	match e.keycode:
		KEY_SPACE: paused = not paused
		KEY_L: loop = not loop
		KEY_V: top = not top
		KEY_S: speed = .35 if speed==1. else 1.
		KEY_LEFT, KEY_RIGHT:
			paused = true
			seconds = clampf(seconds+(.0416667 if e.keycode==KEY_RIGHT else -.0416667),0.,LENGTH[scene])
