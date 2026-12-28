extends Node3D
## Isolated art range. No match, combat loop or hit events.
const Rig := preload("res://scripts/visuals/assault/breaker.gd")
const FONT := preload("res://assets/NotoSansSC.ttf")
const TITLES := ["双仓轮射","飞弹仓特写","命中特写","战场俯视","行进与转向","地面摧毁"]
const LENGTH := [5.2,7.6,5.6,3.96,4.52,3.72]
const RATES := [1.,.5,.25,1.,1.,1.]
const LEAD_IN := [.66,.32,.025,.66]
const GOAL := Vector3(0.,1.36,11.58)
const EMPTY := Vector3(0.,60.,0.)
const TEXT := Color("ecf5fa")
const GOLD := Color("ffb560")
const MUTED := Color("a2bacb")
const GREEN := Color("6ae888")
const RED := Color("ff7352")
const PANEL := Color("07131fed")
var rig := Rig.new()
var camera := Camera3D.new()
var plate := Node3D.new()
var hud := Control.new()
var floor_mat := ShaderMaterial.new()
var index := 0
var last := LENGTH.size()-1
var time := 0.
var yaw := 0.
var pitch := 0.
var zoom := 1.
var top := false
var paused := false
var loop := false
var speed := 1.
var ages := Vector2(-1.,-1.)
var frame := 0
var step := 0
var count := 0
var samples := 0
var fps := 30
var out := ""
var finished := false

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0b1723")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d8e6ff")
	env.ambient_light_energy = .63
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	_light(Vector3(-46,28,0),Color("fff0da"),.84,true)
	_light(Vector3(-27,-136,0),Color("86c7ff"),.82)
	_light(Vector3(-30,-58,0),Color("e5efff"),.37)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(180,230)
	floor_mat.shader = preload("res://tools/art/assault/landing_strip.gdshader")
	floor_mat.set_shader_parameter("boots",PackedVector3Array([EMPTY,EMPTY,EMPTY]))
	floor_mat.set_shader_parameter("carrier",GOAL)
	floor_mat.set_shader_parameter("opacity",.62)
	plane.material = floor_mat
	floor_mesh.mesh = plane
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mesh)
	add_child(rig)
	rig.setup()
	_target()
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

func _solid(shape: PrimitiveMesh,at: Vector3,color: Color,rot := Vector3.ZERO) -> void:
	var part := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = .55
	mat.metallic = .35
	shape.material = mat
	part.mesh = shape
	part.position = at
	part.rotation = rot
	plate.add_child(part)

func _box(at: Vector3, size: Vector3, color: Color, roll := 0.) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	_solid(shape,at,color,Vector3(0.,0.,roll))

# A static steel range plate. Only the missile supplies the impact flash.
func _target() -> void:
	add_child(plate)
	plate.position = GOAL
	plate.rotation.y = .79
	var dark := Color("242f39")
	var edge := Color("566672")
	var stripe := Color("f19640")
	_box(Vector3(0,-1.21,.21),Vector3(2.84,.30,1.62),dark)
	_box(Vector3(0,-1.02,.21),Vector3(2.51,.11,1.31),edge)
	for s in [-1.,1.]:
		_box(Vector3(s*.93,-.31,.255),Vector3(.29,1.53,.4),dark)
		_box(Vector3(s*1.11,-.82,.255),Vector3(.42,.45,.88),edge)
		_box(Vector3(s*1.11,-.79,-.198),Vector3(.26,.14,.027),stripe)
		_box(Vector3(s*1.23,-1.21,-.612),Vector3(.26,.158,.04),stripe)
	for i in 8:
		var angle := PI*(i+.5)/4.
		var v := Vector3(sin(angle),cos(angle),0.)
		_box(v*1.032+Vector3.BACK*.18,Vector3(.82,.136,.2),edge,-angle)
		_box(v*1.03+Vector3.BACK*.074,Vector3(.32,.06,.014),stripe,-angle)
	for i in 6:
		var face := CylinderMesh.new()
		face.radial_segments = 32 if i>0 else 8
		face.top_radius = [1.085,.91,.846,.565,.492,.203][i]
		face.bottom_radius = face.top_radius
		face.height = .24 if i==0 else .028
		var tint := [dark,BRONZE,edge,IVORY,dark,edge]
		_solid(face,Vector3(0,0,.238 if i==0 else .139-.024*i),tint[i],Vector3(PI*.5,0.,0.))
	for i in 4:
		var angle := i*PI*.5
		_box(Vector3(sin(angle)*.37,cos(angle)*.37,.02),Vector3(.023,.17,.055),IVORY,-angle)
const BRONZE := Color("c76732")
const IVORY := Color("bac3ba")

func _start(i: int) -> void:
	index = posmod(i,LENGTH.size())
	time = 0.
	step = 0
	count = samples if samples>0 else roundi(fps*LENGTH[index])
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
		time = step*float(LENGTH[index])/count
	elif not paused:
		time += delta*speed
		if time>=LENGTH[index]: _start(index if loop else index+1)
	_sample()

func _capture() -> void:
	if finished: return
	var file := out.path_join("%05d.jpg"%frame)
	if get_viewport().get_texture().get_image().save_jpg(file,.965)!=OK: get_tree().quit(1)
	frame += 1
	step += 1

func _view(center: Vector3, size: float, angle: float, tilt: float) -> void:
	angle += yaw
	tilt = clampf((1.14 if top else tilt)+pitch,.09,1.52)
	camera.size = size*zoom
	camera.position = center+Vector3(sin(angle)*cos(tilt),sin(tilt),cos(angle)*cos(tilt))*32.
	camera.look_at(center)

func _drive() -> void:
	# Integrate the smooth start and stop exactly, then follow a circular
	# arc. Displacement and the track phase agree even when seeking.
	const RAMP := .55
	const END := 3.87
	const CURVE := -.049
	var a := clampf(time/RAMP,0.,1.)
	var b := clampf((time-END+RAMP)/RAMP,0.,1.)
	var v := rig.cruise*(smoothstep(0.,1.,a)-smoothstep(0.,1.,b))
	var s := RAMP*(a*a*a*(1.-.5*a)-b*b*b*(1.-.5*b))
	s += clampf(time-RAMP,0.,END-RAMP)
	var d := rig.cruise*s
	var offset := d-.5*rig.cruise*(END-RAMP)
	var turn := offset*CURVE
	rig.rotation.y = turn
	rig.position = Vector3(1.-cos(turn),0.,sin(turn))/CURVE
	rig.position.x += 1.32
	rig.sample(time,d,v,d*CURVE,ages,Vector3.INF,time-END+.11)
	var u: float = time/LENGTH[index]
	_view(rig.position+Vector3(0.,1.08,.32),6.33-.72*u,-.39-1.66*u+turn,.43-.18*sin(PI*u))

func _sample() -> void:
	var u: float = time/LENGTH[index]
	rig.transform = Transform3D.IDENTITY
	plate.visible = index in [0,2,3]
	ages = Vector2(-1.,-1.)
	if index<4:
		var t: float = time*RATES[index]-LEAD_IN[index]
		var gap := float(rig.weapon.attack_duration)+float(rig.weapon.interval)
		ages = Vector2(t,t-gap)
		if index==0 and t>=2.*gap: ages.x -= 2.*gap
		rig.sample(t,0.,0.,0.,ages,GOAL)
		if index==0:
			_view(Vector3(0.,1.11,5.23),9.82-.38*sin(PI*u),-1.16-.18*u,.39+.14*u)
		elif index==1:
			var swing := smoothstep(.88,1.68,t)
			_view(Vector3(0.,1.85,.24),2.94+.38*swing,.42-.89*swing+.09*u,.19+.14*u)
		elif index==2:
			_view(Vector3(0.,1.46,10.46),3.60,-2.18+.17*u,.21+.11*u)
		else:
			_view(Vector3(0.,.97,5.33),9.98,-1.57,1.09)
	elif index==4: _drive()
	else:
		rig.sample(time,0.,0.,0.,ages,Vector3.INF,-1.,time-.5)
		_view(Vector3(.06,1.16,.07),7.26+.45*smoothstep(.45,1.25,time),.71-.15*u,.58+.11*u)
	floor_mat.set_shader_parameter("cargo",rig.position)
	hud.queue_redraw()

func _label(x: float,y: float,text: String,size: int,color: Color) -> void:
	hud.draw_string(FONT,Vector2(x+1,y+2),text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,Color(0,0,0,.45))
	hud.draw_string(FONT,Vector2(x,y),text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func _bar(x: float,y: float,w: float,h: float,c: Color) -> void:
	hud.draw_rect(Rect2(x,y,w,h),c)

func _bank(i: int,x: float,y: float) -> void:
	var pod: Rig.Pod = rig.pods[i]
	var count_in_bank := rig.banks[i].shots
	var status := "就绪"
	var remaining := count_in_bank
	var tint := GREEN
	if not pod.loaded:
		status = "装填"
		remaining = 0
		tint = RED
	elif ages[i]>=0. and ages[i]<float(rig.weapon.attack_duration):
		status = "发射"
		remaining -= pod.rounds
		tint = GOLD
	_label(x,y,"左仓" if i==0 else "右仓",19,TEXT)
	for k in count_in_bank:
		_bar(x+53+k*7,y-13,5,13,tint if k<remaining else Color("344853"))
	_label(x+207,y,"%02d"%remaining,19,TEXT)
	_label(x+248,y,status,18,tint)

func _draw_hud() -> void:
	var w := hud.size.x
	var y := hud.size.y-42.
	_bar(26,24,262,84,PANEL)
	_bar(26,24,4,84,GOLD)
	_label(45,53,"远征军     /     破阵战车",17,MUTED)
	_label(44,92,TITLES[index],31,TEXT)
	if index<4:
		_bar(w-348,24,322,84,PANEL)
		for i in 2: _bank(i,w-330,58+i*33)
	var ratio: float = speed*RATES[index]
	_label(34,y,"%02d    /    %02d       %.2f ×"%[index+1,LENGTH.size(),ratio],18,TEXT)
	for i in LENGTH.size():
		var r := 32.+i*53
		_bar(r,y+14,46,3,Color("4a616f"))
		if i<=index: _bar(r,y+14,46 if i<index else 46.*time/LENGTH[i],3,GOLD)
	if not out:
		_label(w-595,y+10,"1–6 切换    空格 暂停    [ ] 逐帧    拖动旋转    T 俯视    L 循环    S 慢放    R 复位",16,TEXT)
		_label(34,y-33,("暂停   " if paused else "")+("循环" if loop else ""),17,GOLD)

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
		time = clampf(time+(-1. if event.keycode==KEY_BRACKETLEFT else 1.)/fps,0.,LENGTH[index])
		_sample()
	if event.echo: return
	if event.keycode>=KEY_1 and event.keycode<KEY_1+LENGTH.size(): _start(event.keycode-KEY_1)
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
