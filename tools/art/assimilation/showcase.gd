extends Node3D
## Independent animation study. Playback and camera can seek in either direction.
const UNITS := ["验尸官","同化之母","爆鼠","同化突击部队","同化爆破手","联动"]
const TYPES := [
	preload("res://tools/art/assimilation/coroner_study.gd"),
	preload("res://tools/art/assimilation/mother_study.gd"),
	preload("res://tools/art/assimilation/blastrat_study.gd"),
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
@export var initial_unit := 0
@export var initial_clip := 0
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
	_switch(initial_unit)
	if initial_clip: _select(initial_clip)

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
			el = .26
			if clip=="move": height = 3.38
			if clip in ["capture","retrieve"]:
				var pulled := smoothstep(.70,1.58,elapsed)
				var track := 1.9-1.18*pulled
				if clip=="retrieve": track += .81*smoothstep(1.34,2.38,elapsed)
				center = Vector3(0.,1.07+.04*pulled,track)
				az = -1.27+.48*pulled
				el = .125
				height = 4.38-(.44 if clip=="capture" else 1.08)*pulled
			elif clip=="vent":
				az = -1.09
				center.y = 1.11
				height = 3.6
			if clip in ["hook","release"]:
				# Keep both wrists and the trailing boot clear of the action tabs.
				az = -.73 if clip=="hook" else -.54
				el = .16
				center = Vector3(0.,1.04,.60) if clip=="hook" else Vector3(0.,1.17,-.15)
				height = 3.45 if clip=="hook" else 3.84
			elif clip=="carry":
				center.y = 1.18
				az = -.52
				el = .18
			elif clip=="death":
				center.y = 1.02
				height = 3.48
			elif clip=="hit": height = 3.4
		1:
			az = -.65
			center = Vector3(0.,.59,actor.body.position.z)
			height = 2.53
			match clip:
				"move":
					az = -1.10
					el = .44
					center.z -= .32
					height = 2.96
				"fire","retreat":
					az = -1.36
					center = Vector3(0.,.83,2.48 if clip=="fire" else .13)
					height = 4.65
				"convert","convert_heavy":
					var front := smoothstep(1.,4.68 if clip=="convert" else 6.66,elapsed)
					az = lerpf(-2.64,-.85 if clip=="convert" else -1.48,front)
					center.z = lerpf(-.71,.38,front)
					center.y = .64-.12*front
					height = lerpf(3.12,2.7,front)
				"load":
					az = -.72-.37*smoothstep(.12,.98,elapsed)+.53*smoothstep(1.29,3.26,elapsed)
					center.x = -.95*(1.-smoothstep(.13,1.54,elapsed))
					height = 3.16-.64*smoothstep(.46,1.75,elapsed)
				"hatch":
					az = -1.47
					el = .28
				"death":
					var open := smoothstep(.20,.95,elapsed)
					var settle := smoothstep(1.36,2.88,elapsed)
					center = Vector3(0.,.80-.73*settle,.56*(1.-open))
					height = 3.66+.6*open-.40*settle
					az = lerpf(-1.02,-.42,open)
					el = .29+.09*open+.21*settle
		2:
			center = actor.focus
			az = -1.08
			el = .36
			height = 2.68
			match clip:
				"burst":
					center = Vector3(0.,.96,actor.focus.z*.47+.34)
					height = 4.64
					az = -1.62
					el = .38
				"release":
					center.y = 1.91
					height = 5.52
				"death":
					center.z = .22
					az = -.81
				"standby","guard":
					az = -.65-.49*smoothstep(.41,.94,elapsed) if clip=="guard" else -.52
					el = .29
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
			if actor.nest.visible: el = .35 if clip=="load" else .52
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
	if unit in [0,2] and not actor.status.is_empty():
		_text(42.,143.,actor.status,17,LIME)
	if unit==1 or unit==5:
		var mother = actor if unit==1 else actor.mother
		var state: String = actor.nest.status if unit==5 and actor.nest.visible else mother.status()
		_draw_magazine(mother,state)
	for i in clips.size():
		var origin := _tab(i).position
		_text(origin.x,origin.y+29.,"%02d"%(i+1),15,LIME if i==index else DIM)
		var px := 18 if clips.size()>8 else 23
		if unit==0: px = mini(px, floori((_tab(i).size.x-25.)/labels[i].length()))
		_text(origin.x+21.,origin.y+29.,labels[i],px,LIME if i==index else INK)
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

func _draw_magazine(mother, state: String) -> void:
	var count := int(mother.magazine.capacity)
	var tint := Color("ffc16e") if mother.alert or mother.blocked else LIME
	_text(42.,143.,"弹仓   %d / %d"%[mother.ammo,count],18,INK)
	for i in count:
		hud.draw_rect(Rect2(42.+i*15.,155.,12.,6.),LIME if i<mother.ammo else Color("38505a"))
	_text(42.,190.,state,16,tint)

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
	if event.keycode==KEY_0 and clips.size()==10:
		_select(9)
		return
	if KEY_1<=event.keycode and event.keycode<=KEY_9 and event.keycode<KEY_1+clips.size():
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
		KEY_F:
			if unit==2:
				_switch(5)
				_select(2)
			elif unit==5:
				_switch(2 if actor.nest.visible else 0)
			else: _switch(5)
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
