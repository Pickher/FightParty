extends Node3D
## Load carrier art study. The cargo is a posed model with no battle state.
const Motion = preload("res://scripts/visuals/capture_motion.gd")
const MODEL = preload("res://assets/models/assimilator_coroner/assimilator_coroner.glb")
const Passenger = preload("res://scripts/visuals/assimilator_cargo.gd")
const CARGO = preload("res://assets/models/expedition_assault/expedition_assault.glb")
const MEMBRANE = preload("res://scripts/visuals/assimilator_coroner.gdshader")
const CLIPS := ["idle","move","hook","carry","release","hit","death","capture","retrieve","vent"]
const NAMES := ["悬停","巡飞","吸取","负重","卸载","受击","坠落","捕获之舌","远距回收","防御毒雾"]
const LENGTHS := [2.4,1.6,3.4,2.4,2.4,.7,2.2,3.25,2.4,5.85]
# Crown of the belt on the scaled, supine assault model.
const BELT := Vector3(-.048,.1956,-.005)
const FOLD := Vector3(0.,.134,.196)
const START := .4
const CONTACT := .75
var body: Node3D
var cargo: Node3D
var passenger: Passenger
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
	# The cup can follow a moving target at the far edge of a nine-cell cast.
	insect.custom_aabb = AABB(Vector3(-2.,-2.,-1.3),Vector3(4.,6.,18.))
	cargo = CARGO.instantiate()
	add_child(cargo)
	var fallen: AnimationPlayer = cargo.get_node("AnimationPlayer")
	fallen.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	fallen.play("death")
	fallen.seek(fallen.current_animation_length,true)
	cargo.get_node("Skeleton3D/Carbine").hide()
	passenger = Passenger.new(cargo.get_node("Skeleton3D"))
	cargo.scale = Vector3.ONE*.62
	sample("idle",0.)

func _pulse(t: float, a: float, b: float, c: float) -> float:
	return smoothstep(a,b,t)*(1.-smoothstep(b,c,t))

func _animate(clip: String, seconds: float) -> void:
	skin.set_shader_parameter("aiming",false)
	cargo.visible = false
	body.transform = Transform3D.IDENTITY
	if player.assigned_animation!=clip: player.play(clip)
	var t := clampf(seconds,0.,player.current_animation_length)
	player.seek(t,true)

func sample(clip: String, seconds: float) -> void:
	match clip:
		"capture":
			var u := clampf((seconds-CONTACT)/.6,0.,1.)
			cast_live(seconds-START,.35,.6,Vector3(0.,.9+.79*Motion.lift(u),4.2-2.56*u),Vector3.FORWARD)
			return
		"retrieve":
			cast_corpse(seconds-START,.35,.3,Vector3.BACK*4.4)
			return
		"vent":
			vent(seconds-START)
			return
	_animate(clip,seconds)
	var t := clampf(seconds,0.,player.current_animation_length)
	var a := TAU*t/player.current_animation_length
	var h := .81+.065*sin(a*2.)
	var tilt := .046*sin(a)
	var bank := .054*sin(a)
	var z := 0.
	var drift := .046*sin(a)
	var glow := .68+.29*sin(a)
	var still := 0.
	var swing := 0.
	var slip := 0.
	var trail := 0.
	var sway := 0.
	var lag := 0.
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
			h = .81-.57*smoothstep(.12,.77,t)+.14*smoothstep(1.11,1.45,t)
			h += .035*_pulse(t,1.5,1.86,2.11)+.23*smoothstep(2.1,3.22,t)
			glow += .89*_pulse(t,.48,1.,1.69)+.68*_pulse(t,1.6,2.,2.6)
		"carry":
			z = 1.76*t/2.4
			h = .61+.055*sin(a*2.)
			bank = .08*sin(a)
			tilt = .125*sin(a*.5)
			swing = .092*sin(a*2.)
			slip = -.043*sin(a)
			trail = -.14*sin(a*.5)-.09*sin(a*2.)
			sway = -.12*sin(a)-.08*sin(a*2.)
			lag = .067*(cos(2.*a)-cos(a))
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
		var grip := body.transform*FOLD
		cargo.position = grip+Vector3(0.,0.,slip)
		cargo.rotation = Vector3(tilt*.63,0.,swing+.6*bank)
		if clip=="hook":
			# The edge seats before tension builds. Once the claws have
			# closed, the disc peels free without lifting the belt again.
			cargo.position = ground
			if t>1.11 and t<1.91:
				cargo.rotation.z = -.023*_pulse(t,1.11,1.45,1.91)
				var socket: Vector3 = body.transform*body.get_node("Hook").position
				cargo.position = socket-cargo.basis.orthonormalized()*BELT
			elif t>=1.91:
				cargo.position = grip
			# The boots and wrists trail the pull, overshoot at the claws,
			# then settle as the carrier climbs.
			trail = .50*_pulse(t,1.12,1.61,1.97)-.33*_pulse(t,1.76,2.03,2.39)
			trail += .20*_pulse(t,2.18,2.49,2.91)-.08*_pulse(t,2.67,2.96,3.4)
			sway = .13*_pulse(t,1.37,1.79,2.11)-.11*_pulse(t,1.94,2.24,2.72)
			lag = -.14*_pulse(t,1.21,1.42,1.65)+.22*_pulse(t,1.61,1.84,2.03)
			lag += -.14*_pulse(t,1.98,2.21,2.50)+.06*_pulse(t,2.48,2.73,3.15)
		elif clip=="release":
			var fall := clampf((t-.96)/.30,0.,1.)
			cargo.position = grip.lerp(Vector3(0.,.008,.20),fall*fall)
			cargo.position.y += .037*_pulse(t,1.26,1.32,1.41)
			trail = .09*_pulse(t,0.,.41,.91)-.06*_pulse(t,.56,.85,1.17)
		passenger.suspend(cargo.position.y-ground.y,trail,sway,lag)

# All times here are relative to launch. Retiming only the two working
# strokes lets the same model follow impact/release ticks at different ranges.
func _clock(age: float, flight: float, duration: float, stroke: float) -> float:
	if age<0.: return maxf(0.,START+age)
	if age<flight: return lerpf(START,CONTACT,age/flight)
	if age<flight+duration: return CONTACT+stroke*(age-flight)/duration
	return CONTACT+stroke+age-flight-duration

func _aim(point: Vector3, normal: Vector3, axis: Vector3, weight: float) -> void:
	if weight<=0.: return
	var center: Node3D = body.get_node("Hook")
	var rest := center.position
	var shift := (body.transform.affine_inverse()*point-rest)*weight
	var to := body.basis.inverse()*normal.normalized()
	var turn := Basis(Quaternion.IDENTITY.slerp(Quaternion(axis,to),weight))
	skin.set_shader_parameter("aiming",true)
	skin.set_shader_parameter("cup",rest)
	skin.set_shader_parameter("offset",shift)
	skin.set_shader_parameter("swivel",turn)
	for key in ["Lip","Neck"]:
		var marker: Node3D = body.get_node(key)
		marker.position = rest+shift+turn*(marker.position-rest)
	center.position = rest+shift

func _charge(power: float) -> void:
	skin.set_shader_parameter("charge",power)
	skin.set_shader_parameter("still",0.)

# Brace against the load, peel the disc at the apex, then recoil while
# the victim finishes travelling to the simulation's landing point.
func cast_live(age: float, flight: float, pull: float, target: Vector3, normal: Vector3) -> void:
	var t := _clock(age,flight,pull,.6)
	_animate("capture",t)
	var brace := _pulse(t,.04,.39,.57)
	var strike := _pulse(t,.38,.61,.87)
	var free := t-CONTACT-.6*Motion.LET_GO
	var winch := _pulse(free,-.6*Motion.LET_GO,.025,.26)
	var snap := _pulse(free,.095,.275,.56)
	body.position = Vector3(0.,.81+.056*brace-.15*strike+.24*winch-.087*snap,
		-.112*brace+.135*strike-.31*winch+.078*snap)
	body.rotation.x = -.14*brace+.19*strike-.21*winch+.16*snap
	body.rotation.z = -.098*winch+.061*snap
	_charge(.68+1.05*brace+.9*winch+.72*snap)
	var u := clampf((t-START)/(CONTACT-START),0.,1.)
	var start := Vector3(0.,1.30,.61)
	var spot := start.lerp(target-normal*.012,u)
	spot.y += .13*sin(PI*u)
	if free>0.:
		# Break contact immediately, before the chest falls. Blend back to
		# the baked flick over its last few frames regardless of cast range.
		var r := clampf(free/.16,0.,1.)
		var curl := sin(PI*r)
		var retreat := 1.-(1.-r)*(1.-r)*(1.+1.25*r)
		spot = spot.lerp(body.transform*Vector3(-.11,.52,.78),retreat)
		spot += Vector3(.072,.22,0.)*curl
		normal = normal.slerp(Vector3.FORWARD,retreat)
	_aim(spot,normal,Vector3.FORWARD,smoothstep(0.,.25,u)*(1.-smoothstep(.076,.16,free)))
	focus = Vector3(0.,1.07,maxf(0.,target.z)*.5)

# A dead passenger follows the disc. Bring the belt up before drawing the
# legs across the terrain, then hand the weight to the existing four claws.
func cast_corpse(age: float, flight: float, retract: float, origin: Vector3) -> void:
	var t := _clock(age,flight,retract,.3)
	_animate("retrieve",t)
	var reach := _pulse(t,.38,.73,.97)
	var haul := _pulse(t,.82,1.,1.24)
	body.position = Vector3(0.,.81-.2*smoothstep(.36,.75,t)+.045*haul,.10*reach)
	body.rotation.x = -.083*_pulse(t,.12,.36,.52)+.12*reach
	_charge(.72+.9*reach+1.18*haul)
	var u := clampf((age-flight)/maxf(.001,retract),0.,1.)
	var grip := body.transform*FOLD
	cargo.visible = true
	cargo.rotation = Vector3.ZERO
	cargo.position = origin.lerp(grip,smoothstep(.08,1.,u))
	cargo.position.y = lerpf(.008,grip.y,smoothstep(.015,.83,u))+.083*sin(PI*u)
	var trail := .61*_pulse(u,.05,.60,1.)-.34*_pulse(t,.99,1.15,1.36)
	var lag := -.17*_pulse(u,.09,.36,.68)+.2*_pulse(t,.97,1.075,1.18)
	passenger.suspend(cargo.position.y-.008,trail,.082*sin(TAU*u),lag)
	var travel := clampf((t-START)/(CONTACT-START),0.,1.)
	var spot := Vector3(0.,1.29,.61).lerp(cargo.position+BELT,travel)
	spot.y += .33*sin(PI*travel)
	_aim(spot,Vector3.UP,Vector3.UP,smoothstep(0.,.25,travel)*(1.-smoothstep(1.05,1.115,t)))
	focus = Vector3(0.,1.03,cargo.position.z*.5)

# A ranged hit vents the flank sacs. The cloud has its own world transform
# and lifetime, even when the caster immediately leaves or is destroyed.
func pulse_fog(age: float) -> void:
	if age<0. or age>.74: return
	_charge(.74+2.3*_pulse(age,0.,.14,.52)+1.4*_pulse(age,.17,.33,.74))

func vent(age: float) -> void:
	_animate("vent",age+START)
	var hit := _pulse(age,0.,.074,.21)
	var expel := _pulse(age,.1,.27,.53)
	body.rotation = Vector3(-.23*hit+.24*expel,0.,.37*hit-.17*expel)
	body.position = Vector3(.097*hit,.81-.135*hit+.117*expel+.036*sin(6.*age),-.091*hit)
	_charge(.7)
	pulse_fog(age)
	focus = Vector3(0.,1.16,0.)
