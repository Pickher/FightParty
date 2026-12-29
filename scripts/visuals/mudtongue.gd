extends Node3D
## Mudtongue art study. Actor-local +Z is the broad, leading end.
const MODEL = preload("res://assets/models/assimilator_mudtongue/assimilator_mudtongue.glb")
const SKIN = preload("res://scripts/visuals/mudtongue_skin.gdshader")
const MUD = preload("res://scripts/visuals/mudtongue_pool.gdshader")
const Fire = preload("res://scripts/visuals/infector_fire.gd")
const STEP := 1.10
const PERIOD := 1.6
const STRIKE := .75
const SHED_START := STRIKE-3./96.
const SHED_TIME := .50
const TIPS := ["FrontL","FrontR","MiddleL","MiddleR","RearL","RearR"]

var exposed := false
var body: Node3D
var mesh: MeshInstance3D
var player: AnimationPlayer
var skin := ShaderMaterial.new()
var mud := ShaderMaterial.new()
var patch := MeshInstance3D.new()
var drops := MultiMeshInstance3D.new()
var fire := Fire.new()
var tips: Array[Node3D] = []
var count := 0

func setup() -> void:
	body = MODEL.instantiate()
	add_child(body)
	player = body.get_node("AnimationPlayer")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	mesh = body.get_node("Mudtongue")
	for tip in TIPS: tips.append(body.get_node(tip))
	var mat: StandardMaterial3D = mesh.get_active_material(0)
	skin.shader = SKIN
	skin.set_shader_parameter("pigment",mat.albedo_texture)
	skin.set_shader_parameter("pores",mat.normal_texture)
	skin.set_shader_parameter("finish",mat.roughness_texture)
	skin.set_shader_parameter("glands",mat.emission_texture)
	mesh.material_override = skin
	var plane := PlaneMesh.new()
	plane.size = Vector2(4.,12.)
	plane.subdivide_width = 80
	plane.subdivide_depth = 240
	patch.position = Vector3(0.,.005,1.65)
	patch.mesh = plane
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	patch.custom_aabb = AABB(Vector3(-2.,-.1,-6.),Vector3(4.,.6,12.))
	mud.shader = MUD
	mud.render_priority = -10  # Lay the translucent film down before smoke and flame.
	patch.material_override = mud
	add_child(patch)
	var bead := SphereMesh.new()
	bead.radial_segments = 9
	bead.rings = 4
	bead.radius = 1.
	bead.height = 2.
	var slime := StandardMaterial3D.new()
	slime.vertex_color_use_as_albedo = true
	slime.roughness = .19
	drops.multimesh = MultiMesh.new()
	drops.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	drops.multimesh.use_colors = true
	drops.multimesh.mesh = bead
	drops.multimesh.instance_count = 96
	drops.multimesh.custom_aabb = AABB(Vector3(-2.,-.1,-2.),Vector3(4.,3.,7.5))
	drops.material_override = slime
	add_child(drops)
	add_child(fire)
	fire.setup()
	sample("idle",0.)

func _pulse(t: float, a: float, b: float, c: float) -> float:
	return smoothstep(a,b,t)*(1.-smoothstep(b,c,t))

func _ambush_depth(t: float) -> float:
	# Sink into the mud under load, then drive the bow up with the spines.
	var depth := .113+.32*_pulse(t,0.,.36,.55)-.113*_pulse(t,.45,STRIKE,1.89)
	depth += .048*_pulse(t,.54,2./3.,STRIKE)
	return depth+.33*_pulse(t,1.70,2.12,2.8)

func sample(clip: String, seconds: float) -> void:
	if player.assigned_animation!=clip: player.play(clip)
	var travel := maxf(0.,seconds)*STEP/PERIOD if clip=="move" else 0.
	var t := maxf(0.,seconds)
	if clip in ["idle","move"]: t = fposmod(t,player.current_animation_length)
	else: t = minf(t,player.current_animation_length)
	player.seek(t,true)
	var depth := .113
	var glow := .51
	var ripple := -1.
	var crest := 0.
	var dry := 0.
	var heat := 0.
	var dying := 0.
	var flow := t
	match clip:
		"idle":
			depth -= .091*_pulse(t,0.,1.21,2.6)
			glow += .37*_pulse(t,.15,1.13,2.37)
			flow = sin(TAU*t/2.8)
		"move":
			depth = .248+.017*sin(TAU*t/PERIOD)
			crest = .67+.22*cos(TAU*t/PERIOD)
			flow = t
		"ambush":
			depth = _ambush_depth(t)
			crest = _pulse(t,.18,.54,.81)+.84*_pulse(t,1.65,1.98,2.42)
			glow += .94*_pulse(t,.31,.65,1.38)+1.52*_pulse(t,.66,STRIKE,.95)
			ripple = t-.65 if t<1.81 else t-1.81
		"hit":
			depth -= .093*_pulse(t,0.,.125,.43)
			ripple = t-.07
			glow += 1.07*_pulse(t,0.,.10,.31)
		"death":
			depth += .16*smoothstep(.71,1.63,t)-.095*_pulse(t,.1,.39,.75)
			dying = smoothstep(.38,1.12,t)
			glow = (glow+1.14*_pulse(t,.07,.34,.53))*(1.-dying)
			ripple = t-.75
		"burn":
			depth *= 1.-smoothstep(0.,.24,t)
			dry = smoothstep(.23,2.42,t)
			heat = _pulse(t,.11,1.47,3.39)
			glow *= 1.-smoothstep(.10,.91,t)
	body.visible = clip!="death" or t<1.63
	body.position = Vector3(0.,0. if exposed else -depth,travel)
	skin.set_shader_parameter("glow",glow)
	skin.set_shader_parameter("depth",body.position.y)
	skin.set_shader_parameter("dry",dry)
	skin.set_shader_parameter("heat",heat)
	skin.set_shader_parameter("dead",dying)
	skin.set_shader_parameter("wet",0. if exposed else 1.)
	mud.set_shader_parameter("travel",travel)
	mud.set_shader_parameter("moving",clip=="move")
	mud.set_shader_parameter("exposed",exposed)
	mud.set_shader_parameter("flow",flow)
	mud.set_shader_parameter("ripple",ripple)
	mud.set_shader_parameter("crest",crest)
	mud.set_shader_parameter("dry",dry)
	mud.set_shader_parameter("dead",dying)
	fire.sample(t*1.23 if clip=="burn" else 0.,Vector3(0.,.14,.52),
			Vector3(-.18,.24,.1),Vector3(.18,.21,-.08))
	count = 0
	if not exposed:
		match clip:
			"ambush":
				_splash(t-.52,1.08)
				_splash(t-1.77,.54)
				if t>SHED_START and t<SHED_START+SHED_TIME: _shed(t)
			"hit": _splash(t-.065,.33)
			"death": _splash(t-.73,.46)
			"move": _wake(seconds,travel)
	drops.multimesh.visible_instance_count = count
	drops.visible = count>0

func _bead(p: Vector3, size: float, velocity: Vector3, length: float, seed: float) -> void:
	if size<.002: return
	var axis := Vector3.UP if absf(velocity.normalized().y)<.99 else Vector3.RIGHT
	var basis := Basis.looking_at(velocity,axis).scaled_local(Vector3(1.,1.,length)*size)
	drops.multimesh.set_instance_transform(count,Transform3D(basis,p))
	drops.multimesh.set_instance_color(count,Color("231c29").lerp(Color("525831"),seed))
	count+=1

func _splash(age: float, strength: float) -> void:
	if age<=0. or age>.89: return
	for i in 60:
		var cluster := floori(i/3.)
		var seed := fposmod(sin(67.51*cluster+1.3)*791.12,1.)
		var a := cluster*2.4+.36*seed+.091*(i%3)
		var direction := Vector3(sin(a),0.,cos(a))
		var flight := (age-.033*(i%3)-.084*seed)/((.34+.37*seed)*sqrt(strength))
		if flight<=0. or flight>=1.: continue
		var lift := strength*(.15+.53*seed-.062*(i%3))
		var reach := strength*(.40+.54*fposmod(.414213*i,1.))
		var p := direction*(Vector3(.44,0.,.66)+Vector3.ONE*reach*flight)
		p.y = .04+4.*lift*flight*(1.-flight)
		var r := (.022+.032*seed-.005*(i%3))*(1.-.53*flight)*sqrt(strength)
		var velocity := direction*reach + Vector3.UP*4.*lift*(1.-2.*flight)
		_bead(p,r,velocity,1.+1.8*absf(1.-2.*flight),seed)

func _shed(t: float) -> void:
	# Flick the mud off during acceleration so the points are bare on impact.
	# Sample the release position even if the viewer seeks past the launch.
	var animation := player.get_animation("ambush")
	var u := (t-SHED_START)/SHED_TIME
	var depth := _ambush_depth(SHED_START)
	for i in tips.size():
		var track := animation.find_track(NodePath(TIPS[i]),Animation.TYPE_POSITION_3D)
		var origin := animation.position_track_interpolate(track,SHED_START)-Vector3.UP*depth
		var landing := Vector3(origin.x*1.7+signf(origin.x)*.58,.02,origin.z*1.63)
		var lift := 5.22+.41*sin(2.4*i)
		var p := origin.lerp(landing,u)+Vector3.UP*lift*u*(1.-u)
		var velocity := landing-origin+Vector3.UP*lift*(1.-2.*u)
		_bead(p,(.026-.015*u)*smoothstep(0.,.04,u),velocity,1.+1.2*absf(velocity.normalized().y),.39)

func _wake(t: float, travel: float) -> void:
	for i in 14:
		var u := fposmod(t*2.5+.618034*i,1.)
		var x := (.47+.23*u)*(-1. if i%2==0 else 1.)
		var p := Vector3(x,.039+.081*sin(PI*u),travel+.57-.13*i-.26*u)
		_bead(p,(.016+.013*cos(2.4*i))*sin(PI*u),Vector3.UP,1.,.54)
