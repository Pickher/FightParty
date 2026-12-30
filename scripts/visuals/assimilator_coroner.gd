extends Node3D
## Load carrier art study. The cargo is a posed model with no battle state.
const MODEL = preload("res://assets/models/assimilator_coroner/assimilator_coroner.glb")
const CARGO = preload("res://assets/models/expedition_assault/expedition_assault.glb")
const MEMBRANE = preload("res://scripts/visuals/assimilator_coroner.gdshader")
const CLIPS := ["idle","move","hook","carry","release","hit","death"]
const NAMES := ["悬停","巡飞","勾取","负重","卸载","受击","坠落"]
const LENGTHS := [2.4,1.6,3.4,2.4,2.4,.7,2.2]
var body: Node3D
var cargo: Node3D
var player: AnimationPlayer
var skin := ShaderMaterial.new()
var focus := Vector3.ZERO

func setup() -> void:
	body = MODEL.instantiate()
	add_child(body)
	player = body.get_node("AnimationPlayer")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var insect: MeshInstance3D = body.get_node("Coroner")
	var mat: StandardMaterial3D = insect.get_active_material(0)
	skin.shader = MEMBRANE
	skin.set_shader_parameter("paint",mat.albedo_texture)
	skin.set_shader_parameter("pores",mat.normal_texture)
	skin.set_shader_parameter("finish",mat.roughness_texture)
	skin.set_shader_parameter("spots",mat.emission_texture)
	insect.material_override = skin
	insect.custom_aabb = AABB(Vector3(-1.3,-.35,-1.),Vector3(2.6,2.4,2.35))
	cargo = CARGO.instantiate()
	add_child(cargo)
	var fallen: AnimationPlayer = cargo.get_node("AnimationPlayer")
	fallen.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	fallen.play("death")
	fallen.seek(fallen.current_animation_length,true)
	cargo.get_node("Skeleton3D/Carbine").hide()
	cargo.scale = Vector3.ONE*.62
	sample("idle",0.)

func _pulse(t: float, a: float, b: float, c: float) -> float:
	return smoothstep(a,b,t)*(1.-smoothstep(b,c,t))

func sample(clip: String, seconds: float) -> void:
	if player.assigned_animation!=clip: player.play(clip)
	var t := clampf(seconds,0.,player.current_animation_length)
	player.seek(t,true)
	var a := TAU*t/player.current_animation_length
	var h := .81+.065*sin(a*2.)
	var tilt := .046*sin(a)
	var bank := .054*sin(a)
	var z := 0.
	var drift := .046*sin(a)
	var glow := .68+.29*sin(a)
	var still := 0.
	var load_at := Vector3(0.,.134,.196)
	var swing := 0.
	var slip := 0.
	var ground := Vector3(0.,.008,1.126)
	cargo.visible = clip in ["hook","carry","release"]
	match clip:
		"move":
			z = t*1.57
			tilt = .23+.036*sin(2.*a)
			bank *= 2.6
			drift *= 3.
		"hook":
			drift = 0.
			tilt = 0.
			bank = 0.
			h = .81-.57*smoothstep(.12,.77,t)+.14*smoothstep(1.06,1.45,t)
			h += .035*_pulse(t,1.5,1.86,2.11)+.23*smoothstep(2.1,3.22,t)
			glow += .89*_pulse(t,.48,1.,1.69)+.68*_pulse(t,1.6,2.,2.6)
		"carry":
			z = 1.76*t/2.4
			h = .61+.055*sin(a*2.)
			bank = .08*sin(a)
			tilt = .125*sin(a*.5)
			swing = .092*sin(a*2.)
			slip = -.043*sin(a)
		"release":
			drift = 0.
			bank = 0.
			tilt = 0.
			h = .61-.46*smoothstep(0.,.93,t)+.66*smoothstep(1.2,2.21,t)
			z = -.76*smoothstep(1.23,2.34,t)
			glow += .84*_pulse(t,.64,1.03,1.5)
		"hit":
			bank += .62*_pulse(t,0.,.11,.34)-.28*_pulse(t,.16,.33,.65)
			tilt -= .44*_pulse(t,0.,.14,.42)
			h -= .38*_pulse(t,.08,.32,.7)
			glow += 1.57*_pulse(t,0.,.11,.29)
		"death":
			drift = -.31*smoothstep(.18,.94,t)
			bank = -.55*_pulse(t,0.,.29,.89)+.17*_pulse(t,.84,1.,1.22)
			tilt = .36*_pulse(t,.11,.56,.86)
			h = .81+.15*_pulse(t,0.,.19,.64)-.81*pow(smoothstep(.27,.87,t),2.)
			h += .096*_pulse(t,.87,.99,1.21)
			still = smoothstep(.34,1.78,t)
	body.position = Vector3(drift,h,z)
	body.rotation = Vector3(tilt,0.,bank)
	skin.set_shader_parameter("charge",glow)
	skin.set_shader_parameter("still",still)
	focus = Vector3(0.,1.48,z)
	if cargo.visible:
		var grip := body.transform*load_at
		cargo.position = grip+Vector3(0.,0.,slip)
		cargo.rotation = Vector3(tilt*.63,0.,swing+.6*bank)
		if clip=="hook":
			# The hook first raises the breastplate, then draws it between
			# the open limbs. Transfer the weight before gaining altitude.
			var tip: Vector3 = body.transform*body.get_node("Hook").position
			var tow := Vector3(0.,maxf(.008,tip.y-.154),tip.z+.028)
			var pull := smoothstep(1.03,1.17,t)
			cargo.position = ground.lerp(tow,pull).lerp(grip,smoothstep(1.58,1.98,t))
			cargo.rotation.z = -.22*_pulse(t,1.05,1.35,1.94)
		elif clip=="release":
			var fall := clampf((t-.96)/.30,0.,1.)
			cargo.position = grip.lerp(Vector3(0.,.008,.20),fall*fall)
			cargo.position.y += .037*_pulse(t,1.26,1.32,1.41)
