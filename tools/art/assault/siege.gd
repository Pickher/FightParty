extends Node3D
## Isolated art range. No match, combat loop or hit events.
const Rig := preload("res://scripts/visuals/assault/siege.gd")
const Transport := preload("res://scripts/visuals/assault_transport.gd")
const Flight := preload("res://scripts/visuals/assault/deployment.gd")
const Release := preload("res://scripts/visuals/assault/siege_release.gd")
const Jets := preload("res://scripts/visuals/ground_trails.gd")
const FONT := preload("res://assets/NotoSansSC.ttf")
const MAIN_TITLES := ["收炮变形","三轮行驶","停车架炮","操作与装填","连续射击","高弧落弹","收架与展开","战场俯视","低空投放","阵地被毁"]
const MAIN_LENGTH := [4.5,3.2,4.3,4.7,4.6,3.7,3.6,3.5,4.2,3.1]
const MAIN_RATES := [.32,1.,.46,.56,1.,.24,1.,1.,.58,1.]
const FALL_TITLES := ["阵地被毁","冲击回放","着火倒地","机械师近景","三轮车被毁","车毁回放"]
const FALL_LENGTH := [2.5,3.5,4.8,4.5,3.4,4.3]
const FALL_RATES := [1.,.48,1.,.79,1.,.53]
@export var casualties := false
var titles: Array
var lengths: Array
var rates: Array
const LONG := Vector3(19.36,0.,0.)
const NEAR := Vector3(8.36,0.,-2.24)
const FAR := Vector3(9.73,0.,2.16)
const EMPTY := Vector3(0.,60.,0.)
const TEXT := Color("ecf5fa")
const GOLD := Color("ffb560")
const MUTED := Color("a2bacb")
const PANEL := Color("07131fed")
var rig := Rig.new()
var carrier: Transport
var drop: Release
var jets: Jets
var camera := Camera3D.new()
var targets := Node3D.new()
var plates: Array[Node3D] = []
var hud := Control.new()
var floor_mat := ShaderMaterial.new()
var index := 0
var last := 0
var time := 0.
var yaw := 0.
var pitch := 0.
var zoom := 1.
var top := false
var paused := false
var loop := false
var speed := 1.
var status := ""
var detail := ""
var progress := 0.
var frame := 0
var step := 0
var count := 0
var samples := 0
var fps := 30
var out := ""
var finished := false

func _playlist() -> void:
	titles = FALL_TITLES if casualties else MAIN_TITLES
	lengths = FALL_LENGTH if casualties else MAIN_LENGTH
	rates = FALL_RATES if casualties else MAIN_RATES
	last = lengths.size()-1

func _ready() -> void:
	_playlist()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0b1723")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d8e6ff")
	env.ambient_light_energy = .47
	env.tonemap_exposure = .82
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	_light(Vector3(-46,28,0),Color("fff0da"),.66,true)
	_light(Vector3(-27,-136,0),Color("86c7ff"),.56)
	_light(Vector3(-30,-58,0),Color("e5efff"),.21)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(180,230)
	floor_mat.shader = preload("res://tools/art/assault/landing_strip.gdshader")
	floor_mat.set_shader_parameter("boots",PackedVector3Array([EMPTY,EMPTY,EMPTY]))
	floor_mat.set_shader_parameter("carrier",EMPTY)
	floor_mat.set_shader_parameter("opacity",.16)
	plane.material = floor_mat
	floor_mesh.mesh = plane
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mesh)
	add_child(rig)
	rig.setup()
	_targets()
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

func _start(i: int) -> void:
	index = posmod(i,lengths.size())
	time = 0.
	step = 0
	count = samples if samples>0 else roundi(fps*lengths[index])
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
		if time>=lengths[index]: _start(index if loop else index+1)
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

func _solid(parent: Node3D, shape: PrimitiveMesh, at: Vector3, tint: Color) -> void:
	var body := MeshInstance3D.new()
	var metal := StandardMaterial3D.new()
	metal.albedo_color = tint
	metal.metallic = .21
	metal.roughness = .47
	shape.material = metal
	body.mesh = shape
	body.position = at
	parent.add_child(body)

func _box(parent: Node3D, at: Vector3, size: Vector3, tint: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	_solid(parent,box,at,tint)

# Hinged practice plates stand just beyond each fixed mark. Nothing in
# this scene acquires a target, spawns units or dispatches combat events.
func _targets() -> void:
	add_child(targets)
	var red := Color("e84328")
	var dark := Color("273546")
	for spot: Vector3 in [LONG,NEAR,FAR]:
		var base := Node3D.new()
		targets.add_child(base)
		base.position = spot+Vector3(.56,0.,-.18)
		base.rotation.y = -.73
		_box(base,Vector3(0.,.082,0.),Vector3(1.46,.164,.68),dark)
		for side in [-1.,1.]:
			_box(base,Vector3(side*.56,.189,0.),Vector3(.217,.24,.49),Color("607380"))
			_box(base,Vector3(side*.56,.203,.247),Vector3(.139,.105,.012),red)
		var plate := Node3D.new()
		plate.position.y = .22
		base.add_child(plate)
		plates.append(plate)
		_box(plate,Vector3(0.,.28,0.),Vector3(.263,.56,.127),dark)
		for i in 5:
			var disc := CylinderMesh.new()
			disc.radial_segments = 10 if i<2 else 24
			disc.top_radius = [.586,.528,.398,.315,.122][i]
			disc.bottom_radius = disc.top_radius
			disc.height = .14 if i==0 else .023
			var tint: Color = [dark,red,TEXT,red,TEXT][i]
			_solid(plate,disc,Vector3(0.,.663,.0 if i==0 else .057+.021*i),tint)
			plate.get_child(-1).rotation.x = PI*.5

func _strike(i: int, age: float) -> void:
	var fall := maxf(age-.016,0.)
	var bounce := maxf(fall-.154,0.)
	plates[i].rotation.x = -1.48*smoothstep(.0,.154,fall)+.245*absf(sin(24.*bounce))*exp(-8.*bounce)

func _march(t: float, stop: float, end_at_center: bool) -> void:
	var a := clampf(t/.38,0.,1.)
	var b := clampf((t-stop+.45)/.45,0.,1.)
	var v := rig.speed*(smoothstep(0.,1.,a)-smoothstep(0.,1.,b))
	var dist := rig.speed*(.38*a*a*a*(1.-.5*a)+clampf(t-.38,0.,stop-.38)-.45*b*b*b*(1.-.5*b))
	var along := dist-(rig.speed*(stop-.415) if end_at_center else 0.)
	var curve := -.068
	var turn := along*curve
	rig.rotation.y = turn
	rig.position = Vector3(sin(turn),0.,cos(turn)-1.)/curve
	var steering := atan(curve*1.927)*clampf(v/rig.speed,0.,1.)
	rig.sample(t,dist,v,0.,Vector3(14.,0.,0.),-1.,-1.,turn,Vector3.INF,10.,steering)

func _duration(spot: Vector3) -> float:
	return spot.length()/(Rig.CELLS_TO_METRES*float(rig.weapon.delivery.speed))

func _volley(t: float, overhead: bool) -> void:
	var volley := maxi(0,floori(t/rig.cadence))
	var age := t-volley*rig.cadence
	var a := NEAR
	var b := FAR
	if not overhead:
		a = Vector3(15.8,0.,3.57)
		b = Vector3(12.1,0.,-3.71)
	if volley%2==1:
		var swap := a
		a = b
		b = swap
	rig.sample(t,0.,0.,1.,a,age,-1.,0.,b)
	status = "瞄准" if age<0. else ("出膛" if age<.16 else ("装填" if age<1.35 else "转向"))
	progress = clampf(age/rig.cadence,0.,1.)
	detail = "%.1f 秒 / 发"%rig.cadence
	if overhead:
		_strike(1,t-_duration(NEAR))
		_strike(2,t-rig.cadence-_duration(FAR))
		status = "对地开火"
		detail = "%.1f 格"%(a.length()/Rig.CELLS_TO_METRES)

func _arc(age: float, u: float) -> void:
	var flight := _duration(LONG)
	rig.sample(age,0.,0.,1.,LONG,age)
	_strike(0,age-flight)
	# Hold both ends of the trajectory in frame through the apex, then
	# follow the descending shell to a close view of the impact.
	var pan := smoothstep(.43*flight,flight+.038,age)
	var focus := Vector3(9.38,3.12,0.).lerp(LONG+Vector3(.12,1.06,0.),pan)
	_view(focus,13.61-8.07*pan,-.13+.38*u,.174+.237*pan)
	status = "瞄准" if age<0. else ("飞行" if age<flight else "命中")
	progress = clampf(age/flight,0.,1.)
	detail = "%.1f 格"%(LONG.length()/Rig.CELLS_TO_METRES)

func _airlift(t: float) -> void:
	if not carrier:
		carrier = Transport.new()
		add_child(carrier)
		carrier.scale = Vector3.ONE*4.
		carrier.rotation.y = PI*.5
		carrier.setup()
		drop = Release.new()
		add_child(drop)
		drop.configure()
		jets = Jets.new()
		add_child(jets)
		jets.setup(8)
	var speed_m := 3.68
	var age := t-1.014
	carrier.position = Vector3(.39+speed_m*age+maxf(0.,age)*maxf(0.,age)*3.3,Flight.HOVER,0.)
	carrier.sample(0.,1.)
	var deck := carrier.transform*carrier.hull_frame().origin
	drop.sample(age,deck.y,Vector3(speed_m,0.,0.))
	jets.begin()
	for key in ["EngineL","EngineR"]:
		var engine := carrier.transform*carrier.mount(key)
		var nozzle := engine.origin
		var thrust := engine.basis.y.normalized()*(1.61+.06*cos(t*31.))
		jets.glow(nozzle,Vector3(.46,.30,.46),Color(.19,.67,1.))
		jets.streak(nozzle,nozzle-thrust,.26,Color(.08,.53,1.,.93))
		jets.streak(nozzle,nozzle-.74*thrust,.13,Color(.68,.96,1.))
	jets.finish()
	var land := smoothstep(-.71,.84,age)
	var focus := Vector3(-2.91,3.35,0.).lerp(Vector3(-.12,.99,0.),land)
	_view(focus,8.73-4.34*land,-.61+1.27*land,.184+.314*land)
	floor_mat.set_shader_parameter("carrier",deck)
	floor_mat.set_shader_parameter("opacity",.76)
	floor_mat.set_shader_parameter("cargo",drop.offset.position+Vector3.UP*.655)
	var boots := PackedVector3Array()
	for m in drop.actor.members: boots.append(drop.offset.position+m.position)
	floor_mat.set_shader_parameter("boots",boots)
	progress = smoothstep(-.79,.51,age)
	status = "投放" if age<0. else ("着地" if age<.543 else "就绪")
	detail = "3 格舱位"

func _casualty(t: float, u: float, scene: int) -> void:
	var driving := scene>=4
	var fire := scene==2 or scene==3
	var lead: float = [.451,.186,.356,.147,.702,.274][scene]
	var age := t-lead
	var mark := Vector3(14.,0.,2.14)
	if driving:
		var advance := minf(age,0.)*rig.speed
		rig.position = Vector3.RIGHT*advance
		rig.sample(t,lead*rig.speed+advance,rig.speed,0.,mark,-1.,age)
		var open := smoothstep(-.147,.847,age)
		var high := scene==4
		var focus := rig.position+Vector3(.037,.986-.59*open,.0)
		_view(focus,(3.734 if high else 3.396)+open*(3.26 if high else 2.717),
				(.626-.48*u if high else -.78+.477*u),(.495+.428*open if high else .227+.145*u))
		status = "行驶" if age<0. else ("爆炸" if age<.214 else ("飞出" if age<.741 else "落地"))
		detail = "三轮车"
	elif fire:
		rig.sample(t,0.,0.,1.,mark,-1.,age,0.,Vector3.INF,10.,0.,-1.,Rig.Death.FIRE)
		var run := smoothstep(.066,3.21,age)
		if scene==2:
			_view(Vector3(-.25,1.063-.517*run,-.455*run),4.72+6.531*run,-.313+.431*u,.478+.516*run)
		else:
			var hip := rig.members[1].transform*rig.crew[1].pose[0].origin
			_view(hip+Vector3(.0,.143,0.),3.22+.36*run,2.173+.776*u,.341+.358*run)
		status = "待命" if age<0. else ("着火" if age<.43 else ("跑动" if age<2.26 else ("倒地" if age<3.17 else "余火")))
		detail = "机械师" if scene==3 else "三人炮组"
	else:
		var open := smoothstep(.013,.777,age)
		rig.sample(t,0.,0.,1.,mark,-1.,age)
		if scene==0:
			_view(Vector3(-.296*open,.95-.51*open,.065),4.265+2.893*open,.628-.49*u,.488+.551*open)
		else:
			_view(Vector3(-.421-.57*open,.97-.61*open,-.03),3.604+.963*open,3.43-.49*u,.282+.095*u)
		status = "待命" if age<0. else ("冲击" if age<.273 else ("失衡" if age<.606 else "倒地"))
		detail = "三人炮组"
	progress = u

func _sample() -> void:
	var u: float = time/lengths[index]
	var t: float = time*rates[index]
	rig.transform = Transform3D.IDENTITY
	targets.visible = not casualties and index in [5,7]
	for i in plates.size():
		plates[i].get_parent().visible = (index==5 if i==0 else index==7)
	progress = u
	rig.visible = index!=8
	if carrier:
		carrier.visible = index==8
		jets.visible = index==8
		drop.visible = index==8
	if index==8:
		_airlift(t)
		hud.queue_redraw()
		return
	floor_mat.set_shader_parameter("carrier",EMPTY)
	floor_mat.set_shader_parameter("opacity",.16)
	match -1 if casualties else index:
		-1: _casualty(t,u,index)
		0:
			var v := rig.extension("packing",.19+rig.pack_seconds-t)
			rig.sample(t,0.,0.,v,Vector3(14.,0.,1.32))
			_view(Vector3(.05,.977,0.),3.82-.73*u,2.34-1.85*u,.56-.18*u)
			status = "收炮" if v>.69 else ("展轮" if v>.39 else ("上车" if v>.03 else "就绪"))
			detail = "%.2f 秒"%rig.pack_seconds
			progress = 1.-v
		1:
			_march(t,3.054,true)
			_view(rig.position+Vector3(.085,1.006,0.),3.17-.27*sin(PI*u),3.88-1.66*u+rig.rotation.y,.516-.184*u)
			status = "行驶" if t<3. else "停车"
			detail = "%.2f 格 / 秒"%(rig.speed/Rig.CELLS_TO_METRES)
		2:
			var v := rig.extension("deploying",rig.deploy_seconds-(t-.216))
			rig.sample(t,0.,0.,v,Vector3(14.,0.,-2.))
			_view(Vector3(-.045,.999,0.),3.16+.6*u,-.52+1.17*u,.32+.331*u)
			status = "下车" if v<.43 else ("架设" if v<.79 else ("校准" if v<1. else "就绪"))
			detail = "%.2f 秒"%rig.deploy_seconds
			progress = v
		3:
			# Isolate the switch, calibration and first round from any recoil.
			var age := t-.87
			var v := rig.extension("deploying",-age)
			rig.sample(t,0.,0.,v,Vector3(14.,0.,0.),-1.,-1.,0.,Vector3.INF,10.,0.,age)
			var lift := smoothstep(.31,1.07,age)
			_view(Vector3(-.28,1.057+.19*lift,-.522),2.49-.47*lift,2.28-.97*u,.44+.43*lift)
			status = "架设" if v<.78 else ("校准" if age<.15 else ("取弹" if age<.79 else ("装填" if age<1.6 else "复位")))
			detail = "炮手" if v>=.78 and age<.15 else "机械师"
		4:
			_volley(t-.32,false)
			_view(Vector3(.026,1.14,.0),3.96-.30*sin(PI*u),.38-.852*u,.30+.14*u)
		5:
			_arc(t-.127,u)
		6:
			var remaining := .31+rig.pack_seconds-t
			var v := rig.extension("packing",remaining) if remaining>0. else rig.extension("deploying",rig.deploy_seconds+.45+remaining)
			rig.sample(t,0.,0.,v,Vector3(14.,0.,0.))
			_view(Vector3(0.,.94,.0),4.12,-.21-.39*u,.967+.13*u)
			status = "收架" if remaining>0. else ("就绪" if v<=0. else "架设")
			detail = "三人炮组"
		7:
			_volley(t-.39,true)
			_view(Vector3(4.41,.62,.0),9.04-.31*u,.26-.49*u,1.114+.187*u)
		9:
			_casualty(t,u,0)
	var boots := PackedVector3Array()
	for person in rig.crew:
		var foot := person.root.position
		var torso := person.root.transform*person.pose[1].origin
		boots.append(rig.transform*foot.lerp(torso,1.-smoothstep(.31,.72,torso.y)))
	floor_mat.set_shader_parameter("boots",boots)
	floor_mat.set_shader_parameter("cargo",rig.position+Vector3.UP*.665)
	hud.queue_redraw()

func _label(x: float,y: float,text: String,size: int,color: Color) -> void:
	hud.draw_string(FONT,Vector2(x+1,y+2),text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,Color(0,0,0,.45))
	hud.draw_string(FONT,Vector2(x,y),text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func _bar(x: float,y: float,w: float,h: float,c: Color) -> void:
	hud.draw_rect(Rect2(x,y,w,h),c)

func _draw_hud() -> void:
	var w := hud.size.x
	var y := hud.size.y-42.
	_bar(26,24,238,82,PANEL)
	_bar(26,24,4,82,GOLD)
	_label(45,53,"远征军     /     攻坚小队",17,MUTED)
	_label(44,91,titles[index],30,TEXT)
	_bar(w-242,24,216,68,PANEL)
	_label(w-226,60,status,20,TEXT)
	hud.draw_string(FONT,Vector2(w-221,60),detail,HORIZONTAL_ALIGNMENT_RIGHT,177,16,MUTED)
	_bar(w-226,75,185,3,Color("344853"))
	_bar(w-226,75,185*progress,3,GOLD)
	_label(34,y,"%02d    /    %02d       %.2f ×"%[index+1,lengths.size(),speed*rates[index]],18,TEXT)
	for i in lengths.size():
		var r := 32.+i*53
		_bar(r,y+14,46,3,Color("4a616f"))
		if i<=index: _bar(r,y+14,46 if i<index else 46.*time/lengths[i],3,GOLD)
	if not out:
		_label(w-662,y+10,"D 换组    数字 切换    空格 暂停    [ ] 逐帧    拖动旋转    T 俯视    L 循环    S 慢放    R 复位",16,TEXT)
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
		time = clampf(time+(-1. if event.keycode==KEY_BRACKETLEFT else 1.)/fps,0.,lengths[index])
		_sample()
	if event.echo: return
	if event.keycode>=KEY_1 and event.keycode<=KEY_9 and event.keycode-KEY_1<lengths.size(): _start(event.keycode-KEY_1)
	match event.keycode:
		KEY_D:
			casualties = not casualties
			_playlist()
			_start(0)
		KEY_0:
			if not casualties: _start(9)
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
