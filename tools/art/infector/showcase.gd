extends Node3D
## Independent animation study. Playback and camera can seek in either direction.
const Actor = preload("res://scripts/visuals/infector.gd")
const FrontUnit = preload("res://scripts/visuals/mudbeast.gd")
const FACE = preload("res://assets/NotoSansSC.ttf")
const GLYPHS = preload("res://tools/art/infector/glyphs.otf")
const FLOOR = preload("res://tools/art/mudbeast/floor.gdshader")
const CLIPS := ["idle", "move", "spit", "hit", "death", "burn"]
const NAMES := ["伺机", "蠕行", "喷射", "受击", "罐爆", "烧灼"]
const LENGTHS := [2.6, 4.8, 3.4, .8, 2.8, 4.2]
const INK := Color("ecf6f8")
const DIM := Color("a5c3cb")
const LIME := Color("d0ed79")
const STEP := 1.0 / 24.0
var actor := Actor.new()
var front: FrontUnit
var show_front := false
var camera := Camera3D.new()
var floor_mat := ShaderMaterial.new()
var hud := Control.new()
var face := FontVariation.new()
var index := 0
var elapsed := 0.
var paused := false
var loop := false
var slow := false
var top := false
var yaw := 0.
var pitch := 0.
var zoom := 1.
var scrubbing := false
var show_targets := false
const PROBES := [Vector2(-.90,-1.09), Vector2(-1.14,.63), Vector2(1.56,1.61)]

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0c141a")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d9eaff")
	env.ambient_light_energy = .72
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	_light(Vector3(-40, 19, 0), Color("ffedda"), 1.03, true)
	_light(Vector3(-23, -149, 0), Color("88dbff"), 1.28)
	_light(Vector3(-25, -65, 0), Color("dae6ff"), .42)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(64, 64)
	ground.mesh = plane
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	floor_mat.shader = FLOOR
	ground.material_override = floor_mat
	add_child(ground)
	add_child(actor)
	actor.setup()
	# The project's compact font lacks 伺, 蠕 and 罐. Keep the extra glyphs local.
	face.base_font = FACE
	face.fallbacks = [GLYPHS]
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.draw.connect(_draw_hud)
	get_viewport().size_changed.connect(_view)
	_display()

func _light(angles: Vector3, tint: Color, energy: float, shadows := false) -> void:
	var light := DirectionalLight3D.new()
	light.light_color = tint
	light.light_energy = energy
	light.rotation_degrees = angles
	light.shadow_enabled = shadows
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.directional_shadow_max_distance = 15.
	light.shadow_blur = 1.4
	add_child(light)

func _process(delta: float) -> void:
	if paused: return
	elapsed += delta * (.4 if slow else 1.)
	while elapsed >= LENGTHS[index]:
		elapsed -= LENGTHS[index]
		if not loop: index = (index + 1) % CLIPS.size()
	_display()

func _display() -> void:
	# Ease into and out of the three-stride take. A loop keeps its exact
	# contact phase and constant speed through the wrap.
	var strength := 1.
	if CLIPS[index] == "move" and not loop:
		strength = smoothstep(0., .20, minf(elapsed, LENGTHS[index]-elapsed))
	actor.sample(CLIPS[index], elapsed, strength)
	var paired: bool = show_front and CLIPS[index]=="spit"
	if paired and front==null:
		front = FrontUnit.new()
		add_child(front)
		front.setup()
		front.position.z = 2.40
	if front!=null:
		front.visible = paired
		if paired: front.sample("idle",2.4*elapsed/LENGTHS[index])
	_view()

func _view() -> void:
	var clip: String = CLIPS[index]
	var wide := clip == "spit"
	var bearing := (-1.29 if wide else -.8) + yaw
	var elevation := .34 if wide else .395
	var angle := clampf((atan2(8., 7.) if top else elevation) + pitch, .14, 1.515)
	var viewport := get_viewport().get_visible_rect().size
	var aspect := viewport.x / maxf(1., viewport.y)
	var center := Vector3(0., .77, actor.body.position.z)
	var height := (3.35 if top else 2.96) * maxf(1., 1.18 / aspect)
	if wide:
		# The shooter and the landing patch stay in frame for the entire arc.
		# Account for the ground axis rotating into screen Y when orbiting.
		center = Vector3(0., .94, 2.15)
		var span_x := 2.45 * absf(sin(bearing)) + .95
		var span_y := 2.45 * absf(cos(bearing)) * sin(angle) + 1.38
		height = maxf(2.25 * span_x / aspect, 2.72 * span_y)
	elif clip == "death":
		# Keep the burst in frame until the shards have landed.
		var settle := 0. if show_targets else smoothstep(1.52, 2.45, elapsed)
		height = lerpf(maxf(height, 4.85 if top else 4.05), height, settle)
		center += Vector3(.32, -.39, .37) * settle
	elif clip == "burn":
		var collapse := smoothstep(2.7, 4.1, elapsed)
		height = lerpf(maxf(height, 4.05), height, collapse)
		center.y = lerpf(1.03, .31, collapse)
	floor_mat.set_shader_parameter("focus", Vector2(center.x, center.z + (.5 if wide else 0.)))
	camera.size = height * zoom
	camera.position = center + Vector3(sin(bearing)*cos(angle), sin(angle), cos(bearing)*cos(angle))*8.
	camera.look_at(center)
	hud.queue_redraw()

func _text(x: float, y: float, value: String, size: int, color: Color) -> void:
	hud.draw_string(face, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

func _bar() -> Rect2:
	return Rect2(40., hud.size.y - 57., hud.size.x - 80., 3.)

func _tab(i: int) -> Rect2:
	return Rect2(40. + 113.*i, hud.size.y - 112., 100., 44.)

# Probe state is evaluated from the start of the take so scrubbing restores
# the bars. Their one-segment loss is illustrative, with no unit stats.
func _draw_targets() -> void:
	var age := elapsed-Actor.Liquid.BURST
	for offset in PROBES:
		var anchor := camera.unproject_position(Vector3(offset.x,.01,offset.y))
		var hit := Actor.splash_reaches("death",0.,elapsed,offset)
		var color := Color("ffa16f") if hit else Color("a8e4f6")
		var flash := 1.-smoothstep(.02,.42,age) if hit else 0.
		hud.draw_circle(anchor,9.,Color("0c191ee0"))
		hud.draw_arc(anchor,8.+flash*9.,0.,TAU,36,color,2.,true)
		hud.draw_circle(anchor,3.+flash*2.,color)
		var origin := anchor-Vector2(38.,32.)
		hud.draw_rect(Rect2(origin,Vector2(76.,10.)),Color("0b161de0"))
		for j in 3:
			var fill := color
			if hit and j==2: fill = Color("362829").lerp(Color.WHITE,flash)
			hud.draw_rect(Rect2(origin+Vector2(3.+j*24.,3.),Vector2(22.,4.)),fill)
		if age>=0.: _text(origin.x+21.,origin.y-7.,"受击" if hit else "圈外",17,color)

func _draw_hud() -> void:
	var w := hud.size.x
	var h := hud.size.y
	hud.draw_rect(Rect2(40, 39, 4, 65), LIME)
	_text(61, 53, "FIGHTPARTY    /    同化者", 16, DIM)
	_text(59, 99, "感染者", 36, INK)
	_text(w-250., 52., "T  " + ("俯视" if top else "近景") + "      拖动旋转    滚轮缩放", 15, DIM)
	if CLIPS[index]=="spit":
		_text(w-250., 81., "F  " + ("隐藏" if show_front else "显示") + "前排蚀泥兽",15,LIME)
	if CLIPS[index]=="death":
		_text(w-250., 81., "D  " + ("隐藏" if show_targets else "显示") + "溅射目标",15,LIME)
		if show_targets: _draw_targets()
	for i in CLIPS.size():
		var origin := _tab(i).position
		_text(origin.x, origin.y+29., "%02d" % (i+1), 15, LIME if i == index else DIM)
		_text(origin.x+26., origin.y+29., NAMES[i], 23, LIME if i == index else INK)
	var mode := ("暂停" if paused else "播放") + ("    循环" if loop else "    顺播")
	_text(w-366., h-84., mode + ("    0.4×" if slow else "    1.0×"), 17, LIME)
	_text(w-194., h-84., "%0.2f  /  %0.2f  s" % [elapsed, LENGTHS[index]], 17, INK)
	var bar := _bar()
	hud.draw_rect(bar, Color("476171"))
	bar.size.x *= elapsed / LENGTHS[index]
	hud.draw_rect(bar, LIME)
	hud.draw_circle(Vector2(bar.end.x, bar.get_center().y), 4., LIME, true, -1., true)
	_text(40., h-21., "1 – 6   选动作      空格   暂停      [   ]   逐帧      L   循环      S   慢放", 15, DIM)
	_text(w-262., h-21., "R   复位重播      H   隐藏界面", 15, DIM)

func _select(i: int) -> void:
	index = posmod(i, CLIPS.size())
	elapsed = 0.
	_display()

func _seek(x: float) -> void:
	paused = true
	elapsed = clampf((x-_bar().position.x)/_bar().size.x, 0., 1.) * LENGTHS[index]
	_display()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if scrubbing:
			_seek(event.position.x)
		else:
			yaw -= event.relative.x * .008
			pitch = clampf(pitch + event.relative.y * .006, -.72, 1.06)
			_view()
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			scrubbing = hud.visible and event.pressed and _bar().grow(12.).has_point(event.position)
			if scrubbing: _seek(event.position.x)
			elif hud.visible and event.pressed:
				for i in CLIPS.size():
					if _tab(i).has_point(event.position): _select(i)
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom * (.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1./.9), .32, 2.)
			_view()
	if not event is InputEventKey or not event.pressed: return
	if event.keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
		paused = true
		elapsed = clampf(elapsed + (-STEP if event.keycode == KEY_BRACKETLEFT else STEP), 0., LENGTHS[index])
		_display()
		return
	if event.echo: return
	if event.keycode >= KEY_1 and event.keycode <= KEY_6:
		_select(event.keycode - KEY_1)
		return
	match event.keycode:
		KEY_LEFT: _select(index-1)
		KEY_RIGHT: _select(index+1)
		KEY_SPACE: paused = not paused
		KEY_T:
			top = not top
			pitch = 0.
		KEY_F:
			if CLIPS[index]=="spit": show_front = not show_front
		KEY_D:
			if CLIPS[index]=="death": show_targets = not show_targets
		KEY_L: loop = not loop
		KEY_S: slow = not slow
		KEY_H: hud.visible = not hud.visible
		KEY_R:
			yaw = 0.
			pitch = 0.
			zoom = 1.
			top = false
			paused = false
			elapsed = 0.
	_display()
