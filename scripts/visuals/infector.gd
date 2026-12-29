extends Node3D
## Isolated C-variant study. +Z faces the target. All effects use clip time only.
const MODEL = preload("res://assets/models/assimilator_infector/assimilator_infector.glb")
const SKIN = preload("res://scripts/visuals/infector_skin.gdshader")
const Liquid = preload("res://scripts/visuals/infector_liquid.gd")
const Fire = preload("res://scripts/visuals/infector_fire.gd")
const GROUND = preload("res://scripts/visuals/infector_ground.gdshader")
const STEP := 1.10
const PERIOD := 1.6
var body: Node3D
var player: AnimationPlayer
var mesh_node: MeshInstance3D
var mouth: Node3D
var skin := ShaderMaterial.new()
var liquid := Liquid.new()
var fire := Fire.new()
var shadow := MeshInstance3D.new()
var left: Node3D
var right: Node3D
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
	left = body.get_node("TankLeft")
	right = body.get_node("TankRight")
	var plane := PlaneMesh.new()
	plane.size = Vector2(3.6,3.6)
	shadow.mesh = plane
	shadow.material_override = ShaderMaterial.new()
	shadow.material_override.shader = GROUND
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shadow)
	add_child(liquid)
	add_child(fire)
	# Detached fragments retain the positions at rupture, even on a backward seek.
	player.play("death")
	player.seek(Liquid.BURST,true)
	liquid.setup(player,PackedVector3Array([left.position,right.position]))
	fire.setup()
	sample("idle",0.)
	rest_mouth = mouth.position

# Preview query for one damage pulse. The caller supplies the previous clip
# time, so rewinding or drawing the same frame cannot inflict another hit.
static func splash_reaches(clip: String, previous: float, now: float, offset: Vector2) -> bool:
	return clip=="death" and previous<Liquid.BURST and now>=Liquid.BURST \
			and offset.length_squared() <= Liquid.RADIUS*Liquid.RADIUS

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
	var fall := smoothstep(.61,1.17,t) if clip=="death" else 0.
	shadow.position = Vector3(0.,.004,body.position.z)
	shadow.material_override.set_shader_parameter("step_wave",sin(TAU*phase/PERIOD) if moving else 0.)
	shadow.material_override.set_shader_parameter("collapse",fall)
	var pulse := .42+.16*sin(TAU*phase/player.current_animation_length)
	var feed := -1.
	var charge := 0.
	var expired := 0.
	var scorch := 0.
	match clip:
		"spit":
			feed = (t-.19)*2.55
			if feed>1.31 and t<Liquid.STOP: feed = fposmod(feed,1.31)
			pulse += (.88+.28*sin(25.*t))*smoothstep(.14,.41,t)*(1.-smoothstep(2.16,2.52,t))
			charge = smoothstep(.44,.68,t)*(1.-smoothstep(Liquid.STOP,2.53,t))
		"hit": pulse += .68*smoothstep(0.,.09,t)*(1.-smoothstep(.09,.25,t))
		"death":
			expired = smoothstep(.78,2.07,t)
			pulse = (.45+3.1*smoothstep(.18,Liquid.BURST,t))*(1.-smoothstep(.55,.60,t))
		"burn":
			scorch = smoothstep(.18,2.84,t)
			pulse *= 1.-smoothstep(.1,1.04,t)
	skin.set_shader_parameter("pulse",pulse)
	skin.set_shader_parameter("charge",charge)
	skin.set_shader_parameter("feed",feed)
	skin.set_shader_parameter("expired",expired)
	skin.set_shader_parameter("scorch",scorch)
	skin.set_shader_parameter("embers",scorch*(1.-smoothstep(2.81,4.,t)))
	shadow.scale = Vector3(1.-.19*scorch,1.,1.-.25*scorch)
	liquid.sample(clip,phase,mouth.position)
	fire.sample(phase if clip=="burn" else 0.,mouth.position,left.position,right.position)
