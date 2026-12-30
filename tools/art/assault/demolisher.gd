extends Node3D
## Isolated art review. No catalogue edits, battle node, AI or simulation.
const Actor := preload("res://scripts/visuals/assault/demolisher.gd")
const RoundFX := preload("res://scripts/visuals/assault/demolisher_round.gd")
const Drop := preload("res://scripts/visuals/assault/air_drop.gd")
const FloorShader := preload("res://tools/art/assault/floor.gdshader")
const DATA := "res://data/forces/远征军/爆破手/unit.json"
const INK := Color("edf7ff")
const GOLD := Color("ffca83")
const ICE := Color("6be3f5")
const TITLES := ["待命与转向","负重行进","左右臂交替开火","震荡榴弹","机体过载","过载连射","低空投放","背甲爆裂","酸蚀阵亡"]
const NOTES := ["重装步兵","步态跟拍","发射动作  ·  0.60 ×","命中重甲  ·  0.40 ×","启动与加速","战场视角  ·  1.50 倍攻速","着地缓冲","普通及火焰击杀","装甲腐蚀  ·  失力跪倒"]
const LENGTH := [2.25,2.50,4.50,2.75,2.75,3.50,2.25,3.50,3.50]
const HIT := Vector3(6.45,.96,0.)
var data: Dictionary
var actor := Actor.new()
var drop := Drop.new()
var grenade := RoundFX.new()
var plate := Node3D.new()
var camera := Camera3D.new()
var deck := ShaderMaterial.new()
var hud := Control.new()
var font := SystemFont.new()
var scene := 0
var seconds := 0.
var paused := false
var loop := false
var top := false
var hold := false
var yaw := 0.
var speed := 1.
var frame := 0
var output := ""
var fps := 24
var sheets := 0
var step := 0
var distance := 0.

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
	ground.rotation.y = PI*.5
	deck.shader = FloorShader
	ground.material_override = deck
	add_child(ground)
	add_child(actor)
	actor.setup()
	add_child(drop)
	drop.setup(Actor,1.57)
	add_child(grenade)
	grenade.setup()
	add_child(plate)
	plate.position = HIT
	plate.rotation.y = .47
	_target()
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
		if arg=="hold": hold = true
		if arg.begins_with("out="): output = arg.trim_prefix("out=")
		if arg.begins_with("fps="): fps = maxi(1,int(arg.trim_prefix("fps=")))
		if arg.begins_with("sheets="): sheets = int(arg.trim_prefix("sheets="))
	if output:
		DirAccess.make_dir_recursive_absolute(output)
		RenderingServer.frame_post_draw.connect(_capture)
	_sample()

func _disc(radius: float, depth: float, pos: Vector3, upright: bool, color: Color) -> void:
	var part := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.radial_segments = 12
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = depth
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = .43
	mat.roughness = .53
	disc.material = mat
	part.mesh = disc
	if upright: part.rotation.z = PI*.5
	part.position = pos
	plate.add_child(part)

func _target() -> void:
	_disc(.69,.19,Vector3(.21,-.86,0.),false,Color("363d47"))
	_disc(.57,.08,Vector3(.21,-.75,0.),false,Color("bb693e"))
	_disc(.127,.69,Vector3(.275,-.44,0.),false,Color("505767"))
	var colors := ["4b5966","d26943","363e4c","abb5b7","7c3f30","ff9a58"]
	for i in 6:
		_disc(.734-.116*i,.26-.032*i,Vector3(.19-.034*i,0,0),true,Color(colors[i]))

func _view(center: Vector3, size: float, azimuth: float, tilt: float) -> void:
	var a := azimuth+yaw
	var b := .852 if top else tilt
	camera.position = center+Vector3(sin(a)*cos(b),sin(b),cos(a)*cos(b))*16.
	camera.look_at(center)
	camera.size = size

func _shoot(age: float, side: int, boost: float) -> void:
	var weapon: Dictionary = data.attack_modes[0]
	var mult: float = data.skills.stimulant.attack_multiplier if boost>=0. else 1.
	actor.sample(seconds,0.,0.,side,age*mult,boost)
	var duration: float = HIT.x/(Actor.CELLS_TO_METRES*weapon.delivery.speed)
	grenade.sample(age,Actor.launch_point(side),HIT,duration,true,true)

func _sample() -> void:
	var t := seconds
	var u: float = t/LENGTH[scene]
	actor.visible = scene!=6
	drop.visible = scene==6
	grenade.hide()
	plate.visible = scene in [3,5]
	actor.rotation.y = 0.
	distance = 0.
	var pace: float = data.speed*Actor.CELLS_TO_METRES
	var boost: Dictionary = data.skills.stimulant
	var weapon: Dictionary = data.attack_modes[0]
	var cycle: float = weapon.interval+weapon.attack_duration
	var contact := 1.
	var shadow := Vector2.ZERO
	var radius := Vector2(.94,.86)
	match scene:
		0:
			var turn := smoothstep(.42,1.22,t)-.55*smoothstep(1.44,2.16,t)
			actor.rotation.y = -1.03+.99*turn
			actor.sample(t,0.,0.,1,INF,-1.,-1.,false,Actor.Pose.pulse(t,.42,.78,.9,1.28)-.52*Actor.Pose.pulse(t,1.44,1.71,1.93,2.16))
			_view(Vector3(.14,1.20,0.),3.34,.94-.46*u,.24+.17*u)
		1:
			distance = pace*t
			actor.sample(t,distance,pace)
			_view(Vector3(.41,1.16,0.),3.71,.85-1.14*u,.23+.24*u)
		2,5:
			var hot := scene==5
			var interval: float = cycle/boost.attack_multiplier if hot else cycle
			var age := t*(1. if hot else .6)-.44
			var index := maxi(0,floori((age+.31)/interval))
			var side := 1 if index%2==0 else -1
			_shoot(age-index*interval,side,t+1. if hot else -1.)
			if hot: _view(Vector3(3.14,.76,0.),5.63,-.27+.17*u,.852)
			else: _view(Vector3(.51,1.23,0.),3.76,.28+.93*u,.29+.16*u)
		3:
			_shoot(t*.4-.31,1,-1.)
			_view(Vector3(3.1,.9,0.),5.46,-.22+.17*u,.39+.22*u)
		4:
			var elapsed := maxf(0.,t-.99)
			var ramp := minf(.31,elapsed)
			var v: float = pace*boost.speed_multiplier
			distance = v*(elapsed-ramp+.5*ramp*ramp/.31)
			actor.sample(t,distance,v*ramp/.31,1,INF,t-.31)
			_view(Vector3(.21,1.13,0.),3.9,-1.81+1.78*smoothstep(.13,1.,u),.32+.19*u)
		6:
			var age := t-.78
			drop.sample(age,3.4,Vector3(.95,0.,0.),0.,false)
			var height := drop.offset.position.y
			contact = 1.-.86*smoothstep(.0,1.98,height)
			_view(Vector3(.04,1.13+height*.69,0.),4.48+.61*height,.59+.31*u,.28)
		7:
			var age := t-.26
			var fall := smoothstep(.14,.95,age)
			actor.sample(t,0.,0.,1,INF,-1.,age,false)
			shadow = Vector2(0.,-.76*fall)
			radius = radius.lerp(Vector2(1.52,1.41),fall)
			contact = 1.-smoothstep(2.65,3.12,age)
			_view(Vector3(-.37-.47*fall,1.13-.59*fall,0.),4.49,.31+.49*u,.4+.41*fall)
		8:
			var age := minf(t-.26,2.6) if hold else t-.26
			var down := smoothstep(.33,1.02,age)
			var fall := smoothstep(1.19,1.85,age)
			actor.sample(t,0.,0.,1,INF,-1.,age,true)
			shadow = Vector2(0.,.42*fall)
			radius = radius.lerp(Vector2(1.36,1.6),fall)
			contact = 1.-smoothstep(2.65,3.12,age)
			_view(Vector3(.2+.21*fall,1.14-.22*down-.36*fall,0.),3.83+.54*fall,1.02-.75*u,.29+.41*fall)
	deck.set_shader_parameter("contact",contact)
	deck.set_shader_parameter("radius",radius)
	deck.set_shader_parameter("center",shadow)
	deck.set_shader_parameter("motion",float(scene in [1,4]))
	deck.set_shader_parameter("scroll",distance)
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
	hud.draw_rect(Rect2(36,30,4,50),GOLD)
	_text(52,47,"远征军    /    爆破手",17,GOLD)
	_text(50,79,TITLES[scene],27,INK)
	_text(w-117,50,"%02d  /  09"%(scene+1),17,ICE)
	_text(36,600,"酸蚀倒地  ·  保留转化姿态" if scene==8 and hold else NOTES[scene],18,INK)
	if not output:
		_text(w-343,600,"空格 暂停     1–9 切换     V 俯视     L 循环",14,ICE)
	var span := (w-72.)/9.
	for i in 9:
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
	if e.keycode>=KEY_1 and e.keycode<=KEY_9:
		scene = e.keycode-KEY_1
		seconds = 0.
		yaw = 0.
	match e.keycode:
		KEY_SPACE: paused = not paused
		KEY_L: loop = not loop
		KEY_V: top = not top
		KEY_H: hold = not hold
		KEY_S: speed = .35 if speed==1. else 1.
		KEY_LEFT, KEY_RIGHT:
			paused = true
			seconds = clampf(seconds+(.0416667 if e.keycode==KEY_RIGHT else -.0416667),0.,LENGTH[scene])
