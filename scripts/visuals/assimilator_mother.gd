extends Node3D
## V4 mother study. All times below are visual cues, independent of combat.
const MODEL = preload("res://assets/models/assimilator_mother/assimilator_mother.glb")
const SKIN = preload("res://scripts/visuals/assimilator_mother.gdshader")
const MUD = preload("res://scripts/visuals/mudtongue_pool.gdshader")
const HUMAN := "res://assets/models/expedition_assault/expedition_assault.glb"
const BROOD := "res://assets/models/assimilator_converted_assault/assimilator_converted_assault.glb"
const RAT := "res://assets/models/assimilator_blastrat/assimilator_blastrat.glb"
const CLIPS := ["idle","move","convert","hatch","hit","death"]
const NAMES := ["巡视","蠕行","转化","孵化","受击","崩解"]
const LENGTHS := [3.2,3.6,3.4,3.,.8,2.6]
const LAUNCH := 1.2
const AIR := .89
const STRIDE := .8

var body: Node3D
var player: AnimationPlayer
var skin := ShaderMaterial.new()
var mud := ShaderMaterial.new()
var pool := MeshInstance3D.new()
var sap := MultiMeshInstance3D.new()
var cargo: Dictionary = {}
var players: Dictionary = {}
var muzzle: Vector3
var rupture: Vector3
var intake: Node3D
var vent: Node3D


func setup() -> void:
	body = MODEL.instantiate()
	add_child(body)
	player = body.get_node("AnimationPlayer")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	intake = body.get_node("Intake")
	vent = body.get_node("Vent")
	muzzle = _vent_at("hatch",LAUNCH)+Vector3.UP*.052
	rupture = _vent_at("death",.45)
	var shell: MeshInstance3D = body.get_node("Mother")
	var mat: StandardMaterial3D = shell.get_active_material(0)
	skin.shader = SKIN
	skin.set_shader_parameter("pigment",mat.albedo_texture)
	skin.set_shader_parameter("finish",mat.roughness_texture)
	skin.set_shader_parameter("pores",mat.normal_texture)
	skin.set_shader_parameter("glands",mat.emission_texture)
	shell.material_override = skin
	var plane := PlaneMesh.new()
	plane.size = Vector2(4.,9.)
	plane.subdivide_width = 72
	plane.subdivide_depth = 162
	pool.position = Vector3(0.,.003,1.65)
	pool.mesh = plane
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mud.shader = MUD
	mud.render_priority = -10
	pool.material_override = mud
	add_child(pool)
	var drop := SphereMesh.new()
	drop.radius = 1.
	drop.height = 2.
	drop.radial_segments = 8
	drop.rings = 4
	var gel := StandardMaterial3D.new()
	gel.vertex_color_use_as_albedo = true
	gel.roughness = .16
	gel.emission_enabled = true
	gel.emission = Color(.13,.18,.017)
	drop.material = gel
	sap.multimesh = MultiMesh.new()
	sap.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	sap.multimesh.use_colors = true
	sap.multimesh.mesh = drop
	sap.multimesh.instance_count = 40
	sap.multimesh.custom_aabb = AABB(Vector3(-2.,-.1,-2.),Vector3(4.,3.,5.))
	add_child(sap)
	sample("idle",0.)


func _pulse(t: float, a: float, b: float, c: float) -> float:
	return smoothstep(a,b,t)*(1.-smoothstep(b,c,t))


func _vent_at(clip: String, t: float) -> Vector3:
	var anim := player.get_animation(clip)
	var track := anim.find_track(NodePath("Vent"),Animation.TYPE_POSITION_3D)
	return anim.position_track_interpolate(track,t)


func sample(clip: String, seconds: float) -> void:
	var t := clampf(seconds,0.,LENGTHS[CLIPS.find(clip)])
	if player.assigned_animation!=clip: player.play(clip)
	var moving := clip=="move"
	var period := player.current_animation_length
	var z := STRIDE*t/period if moving else 0.
	player.seek(fposmod(t,period) if moving else t,true)
	body.position.z = z
	body.visible = true
	for prop in cargo.values(): prop.visible = false
	sap.visible = false
	var pressure := .54
	var current := 0.
	var wave := 0.
	var blink := 0.
	var spent := 0.
	var throat := 0.
	var duct := 0.
	var ripple := -1.
	match clip:
		"idle":
			pressure += .42*_pulse(t,0.,1.18,2.85)
			blink = _pulse(t,1.67,1.75,1.88)
		"move":
			pressure += .25*cos(TAU*t/period)
			current = .95-1.9*fposmod(t,period)/period
			wave = .58*sin(PI*t/period)**2
		"convert":
			_convert(t)
			throat = 1.24*_pulse(t,.12,.84,1.33)+1.35*_pulse(t,1.76,2.1,2.45)
			pressure += .84*_pulse(t,.84,1.57,2.24)
			current = -.88+1.62*_pulse(t,.88,1.52,2.07)
			wave = 2.17*_pulse(t,.87,1.47,2.19)
			blink = _pulse(t,1.,1.12,1.33)
			ripple = t-1.03 if t<2.12 else t-2.12
			if t>2.08: _spray(t-2.08,Vector3(0.,.23,-.98),.42,.58)
		"hatch":
			_hatch(t)
			pressure += .77*_pulse(t,.16,.87,1.32)
			duct = 1.83*_pulse(t,.43,LAUNCH,1.61)
			blink = _pulse(t,1.18,1.3,1.52)
			ripple = t-LAUNCH
			_spray(ripple,muzzle,.91,1.)
		"hit":
			blink = _pulse(t,.03,.12,.29)
			pressure += 1.1*_pulse(t,0.,.11,.42)
			ripple = t-.05
		"death":
			pressure += 1.6*_pulse(t,.16,.43,.74)+.89*_pulse(t,.89,1.07,1.26)
			spent = smoothstep(.87,1.66,t)
			ripple = t-.61 if t<1.57 else t-1.57
			_spray(t-.45,rupture,.88,.86)
	skin.set_shader_parameter("pressure",pressure)
	skin.set_shader_parameter("intake",throat)
	skin.set_shader_parameter("vent",duct)
	skin.set_shader_parameter("wave",wave)
	skin.set_shader_parameter("current",current)
	skin.set_shader_parameter("blink",blink)
	skin.set_shader_parameter("spent",spent)
	mud.set_shader_parameter("travel",z)
	mud.set_shader_parameter("moving",moving)
	mud.set_shader_parameter("ripple",ripple)
	mud.set_shader_parameter("flow",sin(TAU*t/period) if clip=="idle" else t)
	mud.set_shader_parameter("crest",.14+.15*wave)
	mud.set_shader_parameter("dead",spent)


# Load a guest mesh only on its first appearance.
func _pose(path: String, clip: String, t: float) -> Node3D:
	if not cargo.has(path):
		var source: PackedScene = load(path)
		var actor: Node3D = source.instantiate()
		add_child(actor)
		cargo[path] = actor
		var motor: AnimationPlayer = actor.find_child("AnimationPlayer",true,false)
		motor.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		players[path] = motor
	var actor: Node3D = cargo[path]
	actor.visible = true
	var anim: AnimationPlayer = players[path]
	if anim.assigned_animation!=clip: anim.play(clip)
	if clip=="move": t = fposmod(t,anim.current_animation_length)
	anim.seek(minf(t,anim.current_animation_length),true)
	return actor


func _convert(t: float) -> void:
	if t<1.14:
		# The original assault unit lies along -X in the last frame. Pull the
		# helmet through the chamber first and let the feet leave the floor last.
		var fallen := _pose(HUMAN,"death",1.)
		var pull := smoothstep(.34,1.17,t)
		var squeeze := smoothstep(.43,.94,t)
		fallen.transform = Transform3D(Basis(Vector3.UP,PI*.5).scaled_local(
				Vector3(1.,1.,1.-.44*squeeze)*.475),Vector3(0.,
				.029+squeeze*.079,lerpf(-1.65,-.28,pull)))
		if t>.11 and t<.72:
			_draw_in(t,fallen.transform*Vector3(-.606,.21,0.))
	elif t>=1.88:
		# Unfold the newborn, then translate at the exact stride of its walk.
		var emerge := smoothstep(1.88,2.46,t)
		var clear_lip := smoothstep(1.88,2.34,t)
		var run := maxf(0.,t-2.46)*1.64
		var trooper := _pose(BROOD,"move",run)
		var facing := Basis(Vector3.UP,2.94)
		var orient := facing*Basis(Vector3.RIGHT,1.26*(1.-emerge))
		var position_local := Vector3(0.,.238*(1.-emerge),lerpf(-.38,-1.36,clear_lip))
		position_local += facing.z*(.45*.94*run/1.16)
		trooper.transform = Transform3D(orient*(.20+.25*emerge),position_local)


func _hatch(t: float) -> void:
	if t<.98: return
	var age := maxf(0.,t-LAUNCH)
	var u := clampf(age/AIR,0.,1.)
	var land := maxf(0.,age-AIR)
	var bounce := minf(1.,land/.24)
	var rise := smoothstep(.98,LAUNCH,t)
	var scale_rat := .268
	var radius := .65*scale_rat
	var rat := _pose(RAT,"curl",maxf(0.,.56-land))
	var center := muzzle.lerp(Vector3(0.,radius,2.34),u)
	center.y += 4.16*u*(1.-u)+.54*bounce*(1.-bounce)
	center.z += .33*bounce
	if t<LAUNCH: center = vent.position+Vector3.UP*lerpf(-.27,.052,rise)
	var spin := Basis(Vector3.RIGHT,TAU*(2.7*u+.3*bounce))
	rat.transform = Transform3D(spin*scale_rat,center-spin.y*radius)


func _draw_in(t: float, helmet: Vector3) -> void:
	# Viscous strands attach before the first tug and shorten with the body.
	var reach := smoothstep(.11,.35,t)
	var width := .011*reach*(1.-smoothstep(.55,.72,t))
	var count := 0
	for i in 3:
		var edge := Vector3(.086*(i-1),.063 if i==1 else -.01,0.)
		var a := intake.position+edge
		var b := a.lerp(helmet+edge*.46,reach)
		if b.z>a.z-.018: continue
		var prev := a
		for j in range(1,9):
			var u := j*.125
			var p := a.lerp(b,u)-Vector3.UP*(.19-.15*reach)*u*(1.-u)
			var basis := Basis.looking_at(p-prev,Vector3.UP)
			basis = basis.scaled_local(Vector3(width,width,.75*p.distance_to(prev)))
			sap.multimesh.set_instance_transform(count,Transform3D(basis,(p+prev)*.5))
			sap.multimesh.set_instance_color(count,Color("8aaf35"))
			count+=1
			prev = p
	sap.multimesh.visible_instance_count = count
	sap.visible = count>0


func _spray(age: float, start: Vector3, duration: float, force: float) -> void:
	if age<=0. or age>duration+.1: return
	var count := 0
	for i in sap.multimesh.instance_count:
		var f := fposmod(17.51*sin(i*83.73+1.26),1.)
		var angle := 2.4*i
		var u := (age-.082*f)/((.64+.36*f)*duration)
		if u<=0. or u>=1.: continue
		var ray := Vector3(sin(angle),0.,cos(angle))
		if start.z<-.9: ray.z = -absf(ray.z)
		var end := start+ray*(.48+1.12*f)*force
		end.y = .037
		var lift := (1.9+1.76*f)*force
		var p := start.lerp(end,u)+Vector3.UP*lift*u*(1.-u)
		var tangent := end-start+Vector3.UP*lift*(1.-2.*u)
		var radius := (.017+.018*f)*(1.-.57*u)*force
		var basis := Basis.looking_at(tangent,Vector3.UP).scaled_local(Vector3(1.,1.,1.82)*radius)
		sap.multimesh.set_instance_transform(count,Transform3D(basis,p))
		sap.multimesh.set_instance_color(count,Color("678021").lerp(Color("d5ef75"),f))
		count+=1
	sap.multimesh.visible_instance_count = count
	sap.visible = count>0
