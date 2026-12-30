extends Node3D
## Animated body only. No combat timer is started, advanced or consumed here.
## Pass a snapshot to pose() in seconds and model units. Negative ages mean
## that the corresponding event is absent, including before a seek.
const MODEL = preload("res://assets/models/assimilator_mother/assimilator_mother.glb")
const SKIN = preload("res://scripts/visuals/assimilator_mother.gdshader")
const STRIDE := .8

class Pose:
	var clock := 0.
	var travel := 0.
	var gait := 0. # blend to a stop without snapping the foot
	var retreating := false
	var brood := 0. # fraction, held while at capacity
	var hatched := -1.
	var loading := -1. # time from start of external intake
	var guard := 0. # seconds into the reversible opening of the eye crown
	var empty := 0.
	var converting := -1.
	var heavy := false
	var exit_age := -1. # requires a confirmed destination
	var shot := -1.
	var hit := -1.
	var death := -1.

var body: Node3D
var player: AnimationPlayer
var skin := ShaderMaterial.new()
var mesh: MeshInstance3D
var intake: Node3D
var vent: Node3D
var flank: Node3D
var _rest := {}
var _tracks := {}
var _weights := PackedFloat32Array()

func setup() -> void:
	body = MODEL.instantiate()
	add_child(body)
	player = body.get_node("AnimationPlayer")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	intake = body.get_node("Intake")
	vent = body.get_node("Vent")
	flank = body.get_node("Flank")
	mesh = body.get_node("Mother")
	var mat: StandardMaterial3D = mesh.get_active_material(0)
	skin.shader = SKIN
	skin.set_shader_parameter("pigment",mat.albedo_texture)
	skin.set_shader_parameter("finish",mat.roughness_texture)
	skin.set_shader_parameter("pores",mat.normal_texture)
	skin.set_shader_parameter("glands",mat.emission_texture)
	mesh.material_override = skin
	_weights.resize(mesh.get_blend_shape_count())
	# Imported track order is not a stable identifier. Resolve it once.
	for clip in player.get_animation_list():
		var anim := player.get_animation(clip)
		var tracks := {}
		for i in anim.get_track_count():
			var path := anim.track_get_path(i)
			match anim.track_get_type(i):
				Animation.TYPE_BLEND_SHAPE:
					var key := path.get_subname(0)
					if key != &"Rest": tracks[i] = mesh.find_blend_shape_by_name(key)
				Animation.TYPE_POSITION_3D:
					var point: Node3D = body.get_node(path)
					_rest[point] = point.position
					tracks[i] = point
		_tracks[clip] = tracks

# The base vertices are Rest. Each shape is a delta, as is each marker
# relative to its rest transform. A reaction must never restart the gait.
func _add(clip: StringName, age: float, strength := 1.) -> void:
	if age<0. or strength<=0.: return
	var anim := player.get_animation(clip)
	var t := minf(anim.length,age)
	var tracks: Dictionary = _tracks[clip]
	for i in tracks:
		var dst = tracks[i]
		if dst is int:
			_weights[dst] += anim.blend_shape_track_interpolate(i,t)*strength
		else:
			dst.position += (anim.position_track_interpolate(i,t)-_rest[dst])*strength

func _pulse(t: float, a: float, b: float, c: float) -> float:
	return smoothstep(a,b,t)*(1.-smoothstep(b,c,t))

func pose(p: Pose) -> void:
	body.position.z = p.travel
	_weights.fill(0.)
	for point in _rest: point.position = _rest[point]
	var alive := 1.-smoothstep(0.,.16,p.death)
	var idle := fposmod(p.clock,3.2)
	var phase := fposmod(absf(p.travel)/STRIDE,1.)
	var firing := 1.-smoothstep(.15,.56,p.shot) if p.shot>=0. else 0.
	var busy := p.converting>=0. or p.exit_age>=0.
	var recoil := 1.-.68*firing
	var watching := smoothstep(0.,.18,p.guard)
	# Reserve room at the shared flank and jaw when several organs pull
	# in opposite directions. Keep full extension for an isolated action.
	var overlap := maxf(watching,p.gait if busy else 0.)
	overlap = maxf(overlap,_pulse(p.loading,0.,.17,.53) if busy or p.gait>0. else 0.)
	var quiet := (1.-.44*overlap)*recoil*(.41 if busy else .86)
	_add(&"retreat" if p.retreating else &"move",phase*1.8,alive*p.gait*(1.-.38*overlap))
	_add(&"idle",idle,alive*quiet*(1.-p.gait))
	var factory := alive*(1.-.33*overlap)
	if p.exit_age>=0.:
		_add(&"emerge",p.exit_age,factory)
	else:
		_add(&"convert_heavy" if p.heavy else &"convert",p.converting,factory)
	var brood_weight := alive*recoil*(.6 if busy else 1.)*(1.-.42*overlap)
	if p.hatched>=0. and p.hatched<.36:
		_add(&"settle",p.hatched,brood_weight)
	else:
		_add(&"hatch",p.brood*10.,brood_weight)
	_add(&"load",p.loading,alive*(1.-.60*overlap))
	_add(&"alert",p.guard,alive*.53)
	_add(&"empty",p.empty,alive*recoil)
	_add(&"fire",p.shot,alive*(1.-.18*overlap))
	_add(&"hit",p.hit,alive*(1.-.43*firing)*(1.-.43*overlap))
	_add(&"death",p.death)
	for i in _weights.size(): mesh.set_blend_shape_value(i,_weights[i])
	_light(p,idle,phase,alive)

func _light(p: Pose, idle: float, phase: float, alive: float) -> void:
	var flash := _pulse(p.hit,0.,.1,.39)
	var pressure := .49+.31*_pulse(idle,0.,1.18,2.85)+flash
	var blink := maxf(_pulse(idle,1.67,1.75,1.88),_pulse(p.hit,.03,.11,.26))
	var wave := .48*sin(PI*phase)**2
	var current := .95-1.9*phase
	if p.converting>=0. and p.exit_age<0.:
		var progress := clampf((p.converting-.57)/(6.43 if p.heavy else 4.43),0.,1.)
		current = -.84+1.74*progress
		wave = smoothstep(.26,.96,p.converting)*(1.6+.51*cos(TAU*progress*3.))
	elif p.exit_age>=0.:
		current = .89
		wave = 1.98*(1.-smoothstep(.1,.62,p.exit_age))
	var pocket := _pulse(p.loading,.04,.3,.53)
	var valve := 1.7*(1.-smoothstep(.04,.44,p.shot)) if p.shot>=0. else 0.
	skin.set_shader_parameter("pressure",pressure*alive+.68*_pulse(p.death,0.,.24,1.13))
	skin.set_shader_parameter("intake",1.45*_pulse(p.converting,.08,.55,1.17)*alive)
	skin.set_shader_parameter("vent",valve*alive)
	skin.set_shader_parameter("wave",wave*alive)
	skin.set_shader_parameter("current",current)
	skin.set_shader_parameter("blink",blink)
	skin.set_shader_parameter("guard",smoothstep(0.,.18,p.guard)*alive)
	skin.set_shader_parameter("pocket",pocket*alive)
	skin.set_shader_parameter("brood",p.brood)
	skin.set_shader_parameter("seal",(1.-smoothstep(0.,.35,p.hatched)) if p.hatched>=0. else 0.)
	skin.set_shader_parameter("spent",smoothstep(.24,1.66,p.death))
