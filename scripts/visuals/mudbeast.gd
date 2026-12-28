extends Node3D
## Seekable presentation only. +Z is the twin-sac end. No match state, timers or damage.
const MODEL = preload("res://assets/models/assimilator_mudbeast/assimilator_mudbeast.glb")
const SKIN = preload("res://scripts/visuals/mudbeast_skin.gdshader")
const POOL = preload("res://scripts/visuals/mudbeast_pool.gdshader")
const STRIDE := 1.10
const PERIOD := 1.4
const DROP_COUNT := 45
var body: Node3D
var mesh: MeshInstance3D
var player: AnimationPlayer
var skin := ShaderMaterial.new()
var pool := ShaderMaterial.new()
var patch := MeshInstance3D.new()
var spray := MultiMeshInstance3D.new()

func setup() -> void:
	body = MODEL.instantiate()
	add_child(body)
	player = body.get_node("AnimationPlayer")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	mesh = body.get_node("Mudbeast")
	var pbr: StandardMaterial3D = mesh.get_active_material(0)
	skin.shader = SKIN
	skin.set_shader_parameter("pigment", pbr.albedo_texture)
	skin.set_shader_parameter("pores", pbr.normal_texture)
	skin.set_shader_parameter("finish", pbr.roughness_texture)
	mesh.material_override = skin
	var ground := PlaneMesh.new()
	ground.size = Vector2(5., 5.)
	patch.mesh = ground
	pool.shader = POOL
	patch.material_override = pool
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(patch)
	var bead := SphereMesh.new()
	bead.radial_segments = 10
	bead.rings = 6
	bead.radius = 1.
	bead.height = 2.
	var gel := StandardMaterial3D.new()
	gel.vertex_color_use_as_albedo = true
	gel.roughness = .23
	bead.material = gel
	spray.multimesh = MultiMesh.new()
	spray.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	spray.multimesh.use_colors = true
	spray.multimesh.mesh = bead
	spray.multimesh.instance_count = DROP_COUNT
	spray.multimesh.custom_aabb = AABB(Vector3(-2.6,0.,-2.6),Vector3(5.2,2.,5.2))
	add_child(spray)
	sample("idle", 0.)

func sample(clip: String, seconds: float, stride_strength := 1.) -> void:
	var t := maxf(seconds, 0.)
	var crawl := clip == "move"
	if clip == "idle": t = fposmod(t, 2.4)
	var phase := fposmod(t, PERIOD) if crawl else t
	if player.assigned_animation != clip: player.play(clip)
	player.seek(minf(phase, player.current_animation_length), true)
	if crawl and stride_strength < 1.:
		for i in mesh.get_blend_shape_count():
			mesh.set_blend_shape_value(i, mesh.get_blend_shape_value(i)*stride_strength)
	var travel := STRIDE*t/PERIOD if crawl else 0.
	var drain := smoothstep(.5,1.67,t) if clip == "death" else 0.
	body.position = Vector3(0., -.046*smoothstep(1.13,1.86,t) if clip == "death" else 0., travel)
	body.visible = clip != "death" or t < 1.86
	var pressure := .11
	var radius := 0.
	var opacity := 0.
	var width := 1.
	var length := 1.
	match clip:
		"idle":
			pressure += .23 * pow(sin(PI*t/2.4), 2.)
		"move":
			length += .19 * sin(TAU*phase/PERIOD)
			pressure += .16 * pow(sin(PI*phase/PERIOD), 2.)
		"spread":
			var load_up := smoothstep(.08,.77,t)*(1.-smoothstep(.8,1.15,t))
			pressure += .9*load_up
			var squash := smoothstep(.78,1.12,t)*(1.-smoothstep(1.13,1.7,t))
			width += .24*squash-.16*load_up
			length = width
			radius = lerpf(.49,2.06,1.-pow(1.-clampf((t-.91)/.81,0.,1.),2.))
			opacity = smoothstep(.89,1.04,t)
		"hit":
			pressure += .44*smoothstep(0.,.07,t)*(1.-smoothstep(.07,.28,t))
		"death":
			pressure += .75*smoothstep(.14,.39,t)*(1.-smoothstep(.4,.59,t))
			radius = lerpf(.51,1.41,smoothstep(.42,1.49,t))
			opacity = smoothstep(.43,.71,t)
			width += .27*drain
			length = width
	skin.set_shader_parameter("pressure", pressure)
	skin.set_shader_parameter("drain", drain)
	patch.position = Vector3(0.,.004,travel)
	pool.set_shader_parameter("shadow_width",width)
	pool.set_shader_parameter("shadow_length",length)
	pool.set_shader_parameter("radius",radius)
	pool.set_shader_parameter("opacity",opacity)
	pool.set_shader_parameter("flow",t)
	pool.set_shader_parameter("sink",smoothstep(1.22,1.92,t) if clip == "death" else 0.)
	pool.set_shader_parameter("decay",drain)
	_droplets(clip, t)

func _droplets(clip: String, t: float) -> void:
	spray.visible = clip in ["spread", "death"]
	if not spray.visible: return
	var count := 0
	for i in DROP_COUNT:
		# Launch in small, uneven clusters. Smaller beads trail the leading jet.
		var cluster := floori(i/3.)
		var tail := i%3
		var seed := fposmod(sin(81.13*cluster+4.7)*248.41,1.)
		var amount := fposmod(sin(19.73*cluster+.98)*517.26,1.)
		var a := cluster*2.399963 + seed*.45 + .043*tail
		var direction := Vector3(sin(a),0.,cos(a))
		var pos: Vector3
		var basis := Basis.IDENTITY
		var stretch := Vector3.ONE
		var radius: float
		var tint := Color("164538").lerp(Color("748e29"),amount)
		if clip == "spread":
			var start := .921 + .224*seed + .037*tail
			if t <= start: continue
			var flight := .265 + .302*amount - .039*tail
			var age := (t-start)/flight
			var arc := minf(age,1.)
			var extent := 1.64+.64*seed+.14*amount-.156*tail
			var peak := 1.65*flight*flight
			var y := .093*(1.-arc)+4.*peak*arc*(1.-arc)
			pos = direction*lerpf(.86,extent,arc)+Vector3.UP*(.012+y)
			radius = (.021+.044*seed)*(1.-.32*tail)*smoothstep(0.,.12,age)
			var flatten := smoothstep(.96,1.055,age)
			var axis := (direction*(extent-.86)+Vector3.UP*(4.*peak*(1.-2.*arc)-.093)).normalized()
			basis = Basis.looking_at(axis,Vector3.UP).slerp(Basis.IDENTITY,flatten)
			var speed := absf(1.-2.*arc)
			stretch = Vector3(.78,.78,1.12+1.55*speed).lerp(Vector3(1.63,.2,1.63),flatten)
			radius *= 1.-.82*smoothstep(1.04,1.55,age)
			tint = tint.lerp(Color("0c1c1a"),flatten*.93)
		else:
			# Gas escapes through the remains. Nothing is fired out on death.
			var age := (t-(.87+.75*amount+.054*tail))/(.21+.36*seed)
			if age <= 0. or age >= 1.: continue
			radius = (.02+.053*amount)*(1.-.25*tail)*smoothstep(0.,.65,age)*(1.-smoothstep(.86,1.,age))
			pos = direction*(.29+seed*.91+.036*tail)
			pos.y = .004
			stretch.y = .68
			tint = Color("102d1a").lerp(Color("374515"),seed)
		spray.multimesh.set_instance_color(count,tint)
		spray.multimesh.set_instance_transform(count,Transform3D(basis.scaled_local(stretch*radius),pos))
		count += 1
	spray.multimesh.visible_instance_count = count
