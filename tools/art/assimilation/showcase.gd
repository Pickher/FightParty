extends Node3D
## Independent animation study. Playback and camera can seek in either direction.
const UNITS := ["验尸官","同化之母","爆鼠","同化突击部队","同化爆破手","联动"]
const TYPES := [
	preload("res://scripts/visuals/assimilator_coroner.gd"),
	preload("res://scripts/visuals/assimilator_mother.gd"),
	preload("res://scripts/visuals/assimilator_blastrat.gd"),
	preload("res://scripts/visuals/assimilator_converted_assault.gd"),
	preload("res://scripts/visuals/assimilator_converted_demolisher.gd"),
	preload("res://tools/art/assimilation/relay.gd")
]
const FACE = preload("res://assets/NotoSansSC.ttf")
const GLYPHS = preload("res://tools/art/assimilation/glyphs.otf")
const FLOOR = preload("res://tools/art/mudbeast/floor.gdshader")
const INK := Color("ecf6f8")
const DIM := Color("a5c3cb")
const LIME := Color("d0ed79")
const STEP := 1.0 / 24.0
var actor
var unit := 0
var actors := {}
var clips: Array
var labels: Array
var lengths: Array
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
	face.base_font = FACE
	face.fallbacks = [GLYPHS]
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.draw.connect(_draw_hud)
	get_viewport().size_changed.connect(_view)
	_switch(0)

func _switch(which: int) -> void:
	if actor: actor.hide()
	unit = posmod(which,UNITS.size())
	if not actors.has(unit):
		actor = TYPES[unit].new()
		add_child(actor)
		actor.setup()
		actors[unit] = actor
	actor = actors[unit]
	actor.show()
	clips = actor.CLIPS
	labels = actor.NAMES
	lengths = actor.LENGTHS
	yaw = 0.
	pitch = 0.
	zoom = 1.
	scrubbing = false
	_select(0)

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
	while elapsed >= lengths[index]:
		elapsed -= lengths[index]
		if not loop: index = (index + 1) % clips.size()
	_display()

func _display() -> void:
	actor.sample(clips[index], elapsed)
	_view()

# Fixed framing through a strike or launch. Only sustained travel moves the focus.
func _view() -> void:
	var clip: String = clips[index]
	var az := -.78
	var el := .33
	var center := Vector3.ZERO
	var height := 3.0
	match unit:
		0:
			center = actor.focus
			height = 2.96
			center.y += .10
			if clip=="move": height = 3.38
			el = .26
			if clip in ["hook","release"]:
				az = -1.01
				center = Vector3(0.,1.10,.35 if clip=="hook" else -.26)
				height = 3.45
			elif clip=="carry":
				center.y = 1.38
				az = -.68
			elif clip=="death":
				center.y = 1.02
				height = 3.48
			elif clip=="hit": height = 3.4
		1:
			az = -.65
			center = Vector3(0.,.61,actor.body.position.z)
			height = 2.53
			if clip=="convert":
				az = -2.28
				center = Vector3(0.,.54,-.63)
				height = 2.87
			elif clip=="hatch":
				az = -1.17
				el = .4
				center = Vector3(0.,.95,.94)
				height = 3.31
			elif clip=="death": center.y = .36
		2:
			center = actor.focus
			az = -1.08
			el = .36
			height = 4.3 if clip=="burst" else 2.68
		3,4:
			var heavy := unit==4
			az = (-.73 if clip=="attack" else -.55) if heavy else -.80
			el = .26
			center.y = 1.02 if heavy else .93
			height = 3.45 if heavy else 3.1
			if clip=="move": center.z = (.83 if heavy else .94)*elapsed/lengths[index]
			if clip=="attack":
				if heavy: el = .37
				center.z = .62
				height += .59
			if clip=="death":
				height += .52
				center.y = .71
				center.z = -.40
		5:
			center = actor.focus
			height = actor.height
			az = actor.bearing
			el = .34 if clip=="transfer" else .41
	var bearing := az+yaw
	var angle := clampf((.89 if top else el)+pitch,.08,1.51)
	var viewport := get_viewport().get_visible_rect().size
	if top: height *= 1.17
	floor_mat.set_shader_parameter("focus", Vector2(center.x,center.z))
	camera.size = height*zoom*maxf(1.,1.3*viewport.y/maxf(viewport.x,1.))
	camera.position = center+Vector3(sin(bearing)*cos(angle),sin(angle),cos(bearing)*cos(angle))*9.
	camera.look_at(center)
	hud.queue_redraw()

func _text(x: float, y: float, value: String, size: int, color: Color) -> void:
	hud.draw_string(face, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

func _bar() -> Rect2:
	return Rect2(40., hud.size.y - 57., hud.size.x - 80., 3.)

func _tab(i: int) -> Rect2:
	return Rect2(40.+(hud.size.x-432.)*i/clips.size(),hud.size.y-116.,
			(hud.size.x-432.)/clips.size(),44.)

func _unit_tab(i: int) -> Rect2:
	var x := hud.size.x-45.
	for j in range(UNITS.size()-1,i-1,-1): x -= UNITS[j].length()*19.+38.
	return Rect2(x,29.,UNITS[i].length()*19.+38.,46.)

func _draw_hud() -> void:
	var w := hud.size.x
	var h := hud.size.y
	hud.draw_rect(Rect2(40,39,4,65),LIME)
	_text(61,53,"FIGHTPARTY    /    同化者",16,DIM)
	_text(59,99,UNITS[unit],36,INK)
	for i in UNITS.size():
		var r := _unit_tab(i)
		if i==unit:
			hud.draw_rect(r,Color("233935"))
			hud.draw_rect(Rect2(r.position.x,r.end.y-2.,r.size.x,2.),LIME)
		_text(r.position.x+19.,58.,UNITS[i],19,LIME if i==unit else INK)
	_text(w-403.,104.,"Q / E   切换    F  联动    T  "+("俯视" if top else "近景")+"     拖动旋转",15,DIM)
	for i in clips.size():
		var origin := _tab(i).position
		_text(origin.x,origin.y+29.,"%02d"%(i+1),15,LIME if i==index else DIM)
		_text(origin.x+26.,origin.y+29.,labels[i],23,LIME if i==index else INK)
	var mode := ("暂停" if paused else "播放")+("    循环" if loop else "    顺播")
	_text(w-366.,h-87.,mode+("    0.4×" if slow else "    1.0×"),17,LIME)
	_text(w-194.,h-87.,"%0.2f  /  %0.2f  s" % [elapsed,lengths[index]],17,INK)
	var bar := _bar()
	hud.draw_rect(bar,Color("476171"))
	bar.size.x *= elapsed/lengths[index]
	hud.draw_rect(bar,LIME)
	hud.draw_circle(Vector2(bar.end.x,bar.get_center().y),4.,LIME)
	_text(40.,h-21.,"数字键   选动作      空格   暂停      [   ]   逐帧      L   循环      S   慢放",15,DIM)
	_text(w-356.,h-21.,"滚轮缩放      R   复位重播      H   隐藏界面",15,DIM)

func _select(i: int) -> void:
	index = posmod(i, clips.size())
	elapsed = 0.
	_display()

func _seek(x: float) -> void:
	paused = true
	elapsed = clampf((x-_bar().position.x)/_bar().size.x, 0., 1.) * lengths[index]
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
				for j in UNITS.size():
					if _unit_tab(j).has_point(event.position):
						_switch(j)
						return
				for i in clips.size():
					if _tab(i).has_point(event.position): _select(i)
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom * (.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1./.9), .32, 2.)
			_view()
	if not event is InputEventKey or not event.pressed: return
	if event.keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
		paused = true
		elapsed = clampf(elapsed + (-STEP if event.keycode == KEY_BRACKETLEFT else STEP), 0., lengths[index])
		_display()
		return
	if event.echo: return
	if event.keycode >= KEY_1 and event.keycode < KEY_1 + clips.size():
		_select(event.keycode - KEY_1)
		return
	match event.keycode:
		KEY_LEFT: _select(index-1)
		KEY_RIGHT: _select(index+1)
		KEY_SPACE: paused = not paused
		KEY_T:
			top = not top
			pitch = 0.
		KEY_Q: _switch(unit-1)
		KEY_E: _switch(unit+1)
		KEY_F: _switch(0 if unit==5 else 5)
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
