extends Node3D
## Isolated art turntable. Deterministic transforms also allow reverse stepping.
const Carrier = preload("res://scripts/visuals/assault/airlift.gd")
const Drop = preload("res://scripts/visuals/assault/air_drop.gd")
const Scout = preload("res://scripts/visuals/assault/trooper.gd")
const Heavy = preload("res://scripts/visuals/assault/demolisher.gd")
const FontFace = preload("res://assets/NotoSansSC.ttf")
const FLOOR = preload("res://tools/art/assault/landing_strip.gdshader")
var titles := ["突击部队","爆破手","着地缓冲","破阵战车","负重飞行"]
var notes := ["低空投放   /   3 人","低空投放   /   2 人","动作对照   /   0.35 ×","挂架锁紧   /   升空","直飞   /   转向"]
var lengths := [5.68,4.80,4.0,5.65,5.86]
const INK := Color("e8f3ff")
const ICE := Color("93d9ee")
const GOLD := Color("ffbd67")
const EMPTY := Vector3(0,60,0)
const HEIGHT := 3.4
var ship: Carrier
var loader: Carrier
var camera := Camera3D.new()
var field := ShaderMaterial.new()
var hud := Control.new()
var squads := [[],[]]
var index := 0
var time := 0.
var yaw := 0.
var pitch := 0.
var zoom := 1.
var top := false
var paused := false
var loop := false
var speed := 1.
var out := ""
var fps := 24
var frame := 0
var count := 0
var step := 0
var last := 4
var samples := 0
var finished := false

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0b1723")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d8e6ff")
	env.ambient_light_energy = .61
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	_light(Vector3(-46,28,0),Color("fff0da"),.79,true)
	_light(Vector3(-27,-136,0),Color("86c7ff"),.87)
	_light(Vector3(-30,-58,0),Color("e5efff"),.406)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(180,230)
	field.shader = FLOOR
	floor_mesh.mesh = plane
	floor_mesh.material_override = field
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mesh)
	_setup_actors()
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.draw.connect(_draw_hud)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="): out = arg.trim_prefix("out=")
		if arg.begins_with("first="): index = int(arg.trim_prefix("first="))
		if arg.begins_with("last="): last = int(arg.trim_prefix("last="))
		if arg.begins_with("fps="): fps = int(arg.trim_prefix("fps="))
		if arg.begins_with("sheets="): samples = int(arg.trim_prefix("sheets="))
	if out:
		DirAccess.make_dir_recursive_absolute(out)
		RenderingServer.frame_post_draw.connect(_capture)
	_start(index)

func _setup_actors() -> void:
	ship = Carrier.new()
	loader = Carrier.new()
	add_child(ship)
	ship.setup()
	add_child(loader)
	loader.setup(true)
	for group in 2:
		for i in (3 if group==0 else 2):
			var soldier := Drop.new()
			add_child(soldier)
			soldier.setup(Scout if group==0 else Heavy,1. if group==0 else 1.57)
			squads[group].append(soldier)

func _light(angles: Vector3, tint: Color, energy: float, shadow := false) -> void:
	var lamp := DirectionalLight3D.new()
	lamp.light_energy = energy
	lamp.light_color = tint
	lamp.rotation_degrees = angles
	lamp.shadow_enabled = shadow
	lamp.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	lamp.directional_shadow_max_distance = 52.
	lamp.shadow_blur = 1.36
	add_child(lamp)

func _start(i: int) -> void:
	index = posmod(i,lengths.size())
	time = 0.
	step = 0
	count = samples if samples>0 else roundi(fps*lengths[index])
	if ship: ship.visible = index<2
	if loader: loader.visible = index>2
	for team in squads:
		for soldier in team: soldier.hide()
	_sample()

func _process(delta: float) -> void:
	if finished: return
	if out:
		if step>=count:
			if index==last:
				finished = true
				get_tree().quit()
				return
			_start(index+1)
		time = step*float(lengths[index])/count
	elif not paused:
		time += delta*speed
		if time>=lengths[index]:
			_start(index if loop else index+1)
	_sample()

func _sample() -> void:
	var feet := PackedVector3Array([EMPTY,EMPTY,EMPTY])
	var t: float = time/lengths[index]
	if index<2:
		_release(feet)
	elif index==2:
		_detail(feet)
	elif index==3:
		loader.pickup(time)
		var high := smoothstep(2.5,4.72,time)
		var center := Vector3(0,3.18+.28*cos(t*TAU)+1.89*high,loader.position.z*.73)
		_view(center,8.38+.57*cos(t*TAU)+.38*high,-1.42+.81*t,.164+.155*t)
	else:
		_cruise(t)
	field.set_shader_parameter("boots",feet)
	var aircraft := loader if loader.visible else ship
	field.set_shader_parameter("carrier",aircraft.position)
	field.set_shader_parameter("opacity",0. if index==2 else clampf(.82-.082*aircraft.position.y,.24,.63))
	field.set_shader_parameter("cargo",loader.rack.vehicle.global_position if loader.visible else EMPTY)
	hud.queue_redraw()

# The same ballistic motion for both classes. Their momentum matches the
# belly hardpoint through release. Only the skeleton continues past touchdown.
func _release(feet: PackedVector3Array) -> void:
	var group: Array = squads[index]
	var gap := 1.08 if index==0 else 1.28
	var v := 2.48
	var first := 1.62
	var final_time := first+(group.size()-1)*gap
	var mid := (first+final_time)*.5
	var clear := maxf(0.,time-final_time+.10)
	var aircraft_z := (time-mid)*v-Carrier.RELEASE_Z+1.67*clear*clear
	var rise := smoothstep(0.,1.85,clear)
	ship.fly(Transform3D(Basis(Vector3.RIGHT,.107*rise),Vector3(0,HEIGHT+.91*rise,aircraft_z)),time)
	for i in group.size():
		var body: Drop = group[i]
		var contact := first+i*gap
		body.position = Vector3(0,0,v*(contact-mid))
		body.sample(time-contact,HEIGHT,Vector3.BACK*v,PI*.5)
		if body.visible: feet[i] = body.position+body.offset.position
	var finish := smoothstep(final_time+.13,final_time+1.76,time)
	var along := .43*(time-mid)-3.76*(1.-smoothstep(0.,2.95,time))
	var center := Vector3(0,lerpf(3.18,1.21,finish),lerpf(along,.26,finish))
	var angle := -1.078+.153*smoothstep(0.,final_time,time)+.117*finish
	if index==1: angle = .727+.129*smoothstep(0.,final_time,time)-.16*finish
	_view(center,lerpf(8.38,4.79,finish),angle,.236+.03*sin(time)+.19*finish)

func _detail(feet: PackedVector3Array) -> void:
	var age := time*.35-.458
	for group in 2:
		var body: Drop = squads[group][0]
		body.position = Vector3(-1.49 if group==0 else 1.48,0.,.0)
		body.sample(age,HEIGHT,Vector3.BACK*2.48,PI*.5-.41,false)
		feet[group] = body.position+body.offset.position
	var approach := 1.-smoothstep(-.46,.13,age)
	_view(Vector3(0.,1.11+1.31*approach,.1+minf(age,0.)*2.48),3.98+1.9*approach,.22-.57*time/4.,.21+.093*time/4.)

func _cruise(t: float) -> void:
	# Constant forward speed, broad bank, then arrest the roll for straight flight.
	var f := clampf((t-.23)/.61,0.,1.)
	var u := f*f*f*(10.+f*(-15.+6.*f))
	var bend := sin(PI*u)
	var pos := Vector3(6.*u,5.49+.18*sin(TAU*t*1.47),-14.+time*6.8)
	var heading := atan2(6.*30.*f*f*(1.-f)*(1.-f),6.8*.61*lengths[index])
	var bank := -.24*sin(2.*PI*u)
	var basis := Basis(Vector3.UP,heading)*Basis(Vector3.RIGHT,.094+.026*sin(t*TAU))*Basis(Vector3.BACK,bank)
	loader.carry(Transform3D(basis,pos),time)
	var pivot := pos+Vector3(0,-.04,.25)
	_view(pivot,8.76+.85*bend,-.62-1.69*t,.303+.266*u+.114*bend)

func _view(center: Vector3, size: float, angle: float, tilt: float) -> void:
	angle += yaw
	tilt = clampf((.852 if top else tilt)+pitch,.09,1.52)
	camera.size = size*zoom
	camera.position = center+Vector3(sin(angle)*cos(tilt),sin(tilt),cos(angle)*cos(tilt))*32.
	camera.look_at(center)

func _capture() -> void:
	if finished: return
	var file := out.path_join("%05d.jpg"%frame)
	if get_viewport().get_texture().get_image().save_jpg(file,.965)!=OK: get_tree().quit(1)
	frame += 1
	step += 1

func _label(x: float,y: float,text: String,size: int,color: Color) -> void:
	hud.draw_string(FontFace,Vector2(x+1,y+2),text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,Color(0,0,0,.49))
	hud.draw_string(FontFace,Vector2(x,y),text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func _draw_hud() -> void:
	var size := hud.size
	hud.draw_rect(Rect2(22,19,294,92),Color("091621dc"))
	hud.draw_rect(Rect2(36,33,4,63),GOLD)
	_label(55,49,"FIGHTPARTY     /     远征军     %02d   —   %02d"%[index+1,lengths.size()],15,ICE)
	_label(53,92,titles[index],33,INK)
	var y := size.y-44.
	_label(35,y,notes[index],23,INK)
	for i in lengths.size():
		var r := Rect2(36+i*51,y+17,46,3)
		hud.draw_rect(r,GOLD if i<index else Color("597589"))
		if i==index:
			r.size.x *= time/float(lengths[index])
			hud.draw_rect(r,GOLD)
	if not out:
		_label(size.x-332,44,"1 – %d   选动作    ← →   切换    空格   暂停"%lengths.size(),16,INK)
		_label(size.x-532,size.y-27,"拖动旋转   滚轮缩放   T 俯视   L 循环   S 慢放   R 复位   [ ] 逐帧",15,ICE)
		_label(36,y-38,("暂停  " if paused else "")+("循环  " if loop else "")+("慢放" if speed<1. else ""),16,GOLD)

func _unhandled_input(event: InputEvent) -> void:
	if out: return
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		yaw -= event.relative.x*.008
		pitch += event.relative.y*.006
	if event is InputEventMouseButton and event.pressed:
		if event.button_index==MOUSE_BUTTON_WHEEL_UP: zoom = maxf(.32,zoom*.90)
		if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: zoom = minf(2.,zoom*1.11)
	if not event is InputEventKey or not event.pressed: return
	if event.keycode in [KEY_BRACKETLEFT,KEY_BRACKETRIGHT]:
		paused = true
		time = clampf(time+(-1. if event.keycode==KEY_BRACKETLEFT else 1.)/fps,0.,lengths[index])
		_sample()
	if event.echo: return
	if event.keycode>=KEY_1 and event.keycode<KEY_1+lengths.size(): _start(event.keycode-KEY_1)
	match event.keycode:
		KEY_LEFT: _start(index-1)
		KEY_RIGHT: _start(index+1)
		KEY_SPACE: paused = not paused
		KEY_T: top = not top
		KEY_S: speed = 1. if speed<1. else .35
		KEY_L: loop = not loop
		KEY_R:
			yaw = 0.
			pitch = 0.
			zoom = 1.
			top = false
			_start(index)
