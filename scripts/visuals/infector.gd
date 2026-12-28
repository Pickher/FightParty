extends Node3D
## Isolated C-variant study. +Z faces the target. All effects use clip time only.
const MODEL = preload("res://assets/models/assimilator_infector/assimilator_infector.glb")
const SKIN = preload("res://scripts/visuals/infector_skin.gdshader")
const GEL = preload("res://scripts/visuals/infector_gel.gdshader")
const GROUND = preload("res://scripts/visuals/infector_ground.gdshader")
const STEP := 1.10
const PERIOD := 1.6
const RELEASE := .80
const IMPACT := 1.46
const TARGET := Vector3(0.,0.,4.60)
const SPLASH_COUNT := 30

var body: Node3D
var player: AnimationPlayer
var mesh_node: MeshInstance3D
var mouth: Node3D
var skin := ShaderMaterial.new()
var gel := ShaderMaterial.new()
var shadow := MeshInstance3D.new()
var patch := MeshInstance3D.new()
var bolt := MeshInstance3D.new()
var drops := MultiMeshInstance3D.new()
var launch: Vector3
var rest_mouth: Vector3

func setup() -> void:
	body = MODEL.instantiate()
	add_child(body)
	player = body.get_node("AnimationPlayer")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	mesh_node = body.get_node("Infector")
	mouth = body.get_node("Mouth")
	var mat: StandardMaterial3D = mesh_node.get_active_material(0)
	skin.shader = SKIN
	skin.set_shader_parameter("pigment",mat.albedo_texture)
	skin.set_shader_parameter("pores",mat.normal_texture)
	skin.set_shader_parameter("finish",mat.roughness_texture)
	skin.set_shader_parameter("reservoirs",mat.emission_texture)
	mesh_node.material_override = skin
	_floor_plane(shadow,false)
	_floor_plane(patch,true)
	gel.shader = GEL
	bolt.mesh = _bead(24)
	bolt.material_override = gel
	add_child(bolt)
	drops.multimesh = MultiMesh.new()
	drops.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	drops.multimesh.mesh = _bead(10)
	drops.multimesh.instance_count = SPLASH_COUNT
	drops.multimesh.custom_aabb = AABB(Vector3(-1.,0.,0.),Vector3(2.,2.3,6.))
	drops.material_override = gel
	add_child(drops)
	# Capture the nozzle once at release. The projectile must not follow recoil
	# or depend on whether a previous frame was sampled.
	player.play("spit")
	player.seek(RELEASE,true)
	launch = mouth.position
	sample("idle",0.)
	rest_mouth = mouth.position

func _floor_plane(node: MeshInstance3D, wet: bool) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(3.6,3.6)
	var mat := ShaderMaterial.new()
	mat.shader = GROUND
	mat.set_shader_parameter("wet",1. if wet else 0.)
	node.mesh = plane
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func _bead(segments: int) -> SphereMesh:
	var bead := SphereMesh.new()
	bead.radial_segments = segments
	bead.rings = segments/2
	bead.radius = 1.
	bead.height = 2.
	return bead

func sample(clip: String, seconds: float, stride_strength := 1.) -> void:
	var t := maxf(0.,seconds)
	if player.assigned_animation != clip: player.play(clip)
	var phase := minf(t, player.current_animation_length)
	match clip:
		"idle": phase = fposmod(t,2.6)
		"move": phase = fposmod(t,PERIOD)
	player.seek(phase,true)
	var moving := clip == "move"
	if moving and stride_strength < 1.:
		# Crossfade to the watch pose, keeping the socket on the moving skull.
		for i in mesh_node.get_blend_shape_count():
			var value := mesh_node.get_blend_shape_value(i)
			mesh_node.set_blend_shape_value(i,lerpf(1. if i==0 else 0.,value,stride_strength))
		mouth.position = rest_mouth.lerp(mouth.position,stride_strength)
	body.position.z = t*STEP/PERIOD if moving else 0.
	var fall := smoothstep(.55,1.11,t) if clip=="death" else 0.
	shadow.position = Vector3(0.,.004,body.position.z)
	shadow.material_override.set_shader_parameter("step_wave",sin(TAU*phase/PERIOD) if moving else 0.)
	shadow.material_override.set_shader_parameter("collapse",fall)
	var pulse := .42+.16*sin(TAU*phase/player.current_animation_length)
	var feed := -1.
	var charge := 0.
	var expired := 0.
	match clip:
		"spit":
			feed = (t-.25)*2.55
			pulse += 1.1*smoothstep(.14,.41,t)*(1.-smoothstep(.44,.78,t))
			charge = smoothstep(.52,.74,t)*(1.-smoothstep(.80,.97,t))
		"hit": pulse += .68*smoothstep(0.,.09,t)*(1.-smoothstep(.09,.25,t))
		"death":
			expired = smoothstep(.79,1.93,t)
			pulse += .62*smoothstep(.12,.3,t)*(1.-smoothstep(.34,.5,t))
	skin.set_shader_parameter("pulse",pulse)
	skin.set_shader_parameter("charge",charge)
	skin.set_shader_parameter("feed",feed)
	skin.set_shader_parameter("expired",expired)
	_liquid(clip,phase)

func _point(u: float) -> Vector3:
	return launch.lerp(TARGET,u)+Vector3.UP*(3.12*u*(1.-u))

func _liquid(clip: String, t: float) -> void:
	bolt.visible = false
	patch.visible = false
	drops.visible = false
	if clip != "spit" or t < .54: return
	gel.set_shader_parameter("age",t)
	var flight := (t-RELEASE)/(IMPACT-RELEASE)
	var count := 0
	if t < IMPACT:
		if t >= RELEASE:
			bolt.show()
			var stretch := 1.+.72*(1.-smoothstep(0.,.19,flight))+.22*flight
			var size := .124 * (.54+.46*smoothstep(0.,.14,flight))
			var axis := _point(flight+.001)-_point(flight)
			bolt.transform = Transform3D(Basis.looking_at(axis,Vector3.UP).scaled_local(
					Vector3(1.,1.,stretch)*size),_point(flight))
			patch.position = Vector3(bolt.position.x,.007,bolt.position.z)
			patch.material_override.set_shader_parameter("life",-bolt.position.y)
			patch.show()
		else:
			count = _dot(count,mouth.position,Vector3.ONE*.066*smoothstep(.54,.8,t))
		# A short strand pinches off close to the mouth and breaks into beads.
		for i in 10:
			var delay := .014*(i+1)
			var a := (t-RELEASE-delay)/(IMPACT-RELEASE)
			if a<0.: continue
			var point := _point(a)
			var factor := 1.-smoothstep(.14,.83,a+i*.019)
			var r := (.051-.0034*i)*factor
			point += Vector3(.013*i*sin(7.*i),-.016*i,0.)*smoothstep(0.,.23,a)
			count = _dot(count,point,Vector3(r,r,1.8*r))
	else:
		var age := t - IMPACT
		patch.position = TARGET+Vector3.UP*.007
		patch.material_override.set_shader_parameter("life",age)
		patch.show()
		for i in SPLASH_COUNT:
			var seed := fposmod(.619*i+.21,1.)
			var arc := (age-.021*(i%3))/(.19+.32*seed)
			if arc <= 0. or arc >= 1.: continue
			var a := 2.4*floori(i/3.)+.084*(i%3)
			var extent := .31+.49*fposmod(.4142*i+.13,1.)
			var height := (.12+.41*seed)*4.*arc*(1.-arc)
			var point := TARGET+Vector3(sin(a)*extent*arc,height,cos(a)*extent*arc)
			var r := (.014+.039*seed)*(1.-smoothstep(.71,1.,arc))
			count = _dot(count,point,Vector3(r,r*(1.+absf(1.-2.*arc)),r))
	drops.multimesh.visible_instance_count = count
	drops.visible = count > 0

func _dot(i: int, point: Vector3, radii: Vector3) -> int:
	if radii.x <= .001: return i
	drops.multimesh.set_instance_transform(i,Transform3D(Basis.from_scale(radii),point))
	return i+1
