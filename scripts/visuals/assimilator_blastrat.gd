extends Node3D
## The stage owns travel for sample(). The battle and nest supply world
## positions and accumulated travel separately through play_state().
const MODEL = preload("res://assets/models/assimilator_blastrat/assimilator_blastrat.glb")
const Shock = preload("res://scripts/visuals/blastrat_shock.gd")
const SPILL = preload("res://scripts/visuals/blastrat_spill.gdshader")
const CLIPS := ["idle","move","curl","roll","hit","burst","standby","guard","release","death"]
const NAMES := ["蓄液","奔行","收拢","滚动","受击","自爆","待命","护卫","落地","阵亡"]
const LENGTHS := [2.4,2.4,1.,2.52,.68,1.75,2.6,2.06,.90,1.34]
const BURST_LENGTH := 1.75
const FUSE := .15
const LAND := .48
const RADIUS := .65
const STRIDE := .72
const BREAK := .61
const DROPS := 108

var shock: Shock
var altitude := 0.
var body: Node3D
var player: AnimationPlayer
var skin: StandardMaterial3D
var focus := Vector3(0.,.62,0.)
var spray := MultiMeshInstance3D.new()
var fragments := MultiMeshInstance3D.new()
var flash := OmniLight3D.new()
var puddle := MeshInstance3D.new()
var shade := MeshInstance3D.new()

func setup() -> void:
	body = MODEL.instantiate()
	add_child(body)
	player = body.get_node("AnimationPlayer")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var mesh: MeshInstance3D = body.get_node("Blastrat")
	skin = mesh.get_active_material(0).duplicate()
	mesh.material_override = skin
	var bead := SphereMesh.new()
	bead.radius = 1.
	bead.height = 2.
	bead.radial_segments = 8
	bead.rings = 4
	_batch(spray,bead,DROPS)
	var chip := SphereMesh.new()
	chip.radial_segments = 5
	chip.rings = 2
	_batch(fragments,chip,19)
	var plane := PlaneMesh.new()
	plane.size = Vector2(5.,5.)
	puddle.mesh = plane
	puddle.position.y = .013
	puddle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	puddle.material_override = ShaderMaterial.new()
	puddle.material_override.shader = SPILL
	add_child(puddle)
	shade.mesh = plane
	shade.position.y = .006
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.material_override = ShaderMaterial.new()
	shade.material_override.shader = SPILL
	shade.material_override.render_priority = -1
	add_child(shade)
	flash.light_color = Color("dafa47")
	flash.omni_range = 3.6
	flash.position = Vector3(0.,.78,0.)
	add_child(flash)
	sample("idle",0.)

func _batch(batch: MultiMeshInstance3D, mesh: Mesh, amount: int) -> void:
	batch.multimesh = MultiMesh.new()
	batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	batch.multimesh.use_colors = true
	batch.multimesh.mesh = mesh
	batch.multimesh.instance_count = amount
	batch.multimesh.custom_aabb = AABB(Vector3(-3.,-.1,-3.),Vector3(6.,4.,6.))
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = .19
	batch.material_override = mat
	add_child(batch)

func _pose(clip: String, seconds: float) -> void:
	if player.assigned_animation != clip: player.play(clip)
	player.seek(seconds,true)

# Used by the mother as a detached projectile. Rotate around the sac's centre.
func sample_ball(angle: float) -> void:
	sample("curl",1.)
	shade.visible = false
	body.rotation.x = angle
	body.position = body.basis * Vector3.DOWN * RADIUS
	focus = Vector3.ZERO

func _reset() -> void:
	if shock: shock.hide()
	altitude = 0.
	body.transform = Transform3D.IDENTITY
	body.visible = true
	focus = Vector3(0.,.62,0.)
	flash.visible = false
	puddle.visible = false
	spray.visible = false
	fragments.visible = false
	shade.visible = true
	shade.position = Vector3(0.,.006,0.)
	shade.scale = Vector3(1.,1.,1.18)
	skin.albedo_color = Color.WHITE

func sample(clip: String, seconds: float) -> void:
	var t := maxf(0.,seconds)
	if clip in ["standby","guard","release","death"]:
		play_state(clip,t)
		return
	_reset()
	var glow := .44
	if clip=="move" or clip=="roll":
		var period := player.get_animation(clip).length
		var distance := TAU*RADIUS if clip=="roll" else STRIDE
		var z := distance*t/period
		body.position.z = z
		focus.z = z
		_pose(clip,fposmod(t,period))
		glow += .2*sin(TAU*t/period)
		if clip=="roll":
			glow += .35
			_trail(t,z)
	else:
		_pose(clip,minf(t,player.get_animation(clip).length))
		match clip:
			"idle": glow += .23*sin(t*TAU/2.4)
			"curl": glow += .41*smoothstep(.15,.47,t)
			"hit": glow += .91*smoothstep(0.,.10,t)*(1.-smoothstep(.10,.33,t))
			"burst":
				var age := t-BREAK
				var charge := clampf(1.+age/FUSE,0.,1.)
				glow = _charge(charge)
				if age < -FUSE:
					focus.z = (age+FUSE)*TAU*RADIUS/(BREAK-FUSE)
					body.position.z = focus.z
					_trail(t,focus.z)
				body.visible = age<.026
				flash.visible = age>-.13 and age<.27
				flash.light_energy = 7.*smoothstep(-.13,.03,age)*(1.-smoothstep(.03,.27,age))
				if age>=0.:
					if not shock:
						shock = Shock.new()
						add_child(shock)
						shock.setup()
					shock.sample(age)
					_scatter(age)
	skin.emission_energy_multiplier = glow
	shade.visible = body.visible
	shade.position.z = body.position.z
	var compact := 1. if clip in ["roll","burst"] else (smoothstep(.26,.46,t) if clip=="curl" else 0.)
	shade.scale = Vector3(1.,1.,1.18).lerp(Vector3(.68,1.,.68),compact)

func _charge(progress: float) -> float:
	skin.albedo_color = Color.WHITE.lerp(Color("ffbe75"),smoothstep(.36,.89,progress))
	return .81+1.11*sin(PI*progress)+5.4*smoothstep(.49,1.,progress)

func _spin(distance: float) -> void:
	# The baked spin compensates for the uneven radius of the carapace.
	var angle := fposmod(distance/RADIUS,TAU)
	_pose("roll",angle*player.get_animation("roll").length/TAU)
	shade.scale = Vector3(.68,1.,.68)

func _fall(t: float, duration: float, variant: int) -> void:
	var u := clampf(t/duration,0.,1.)
	var after := t-duration
	var spring := clampf((after-.045)/.136,0.,1.)
	altitude = (1.-u)*(.82+(7.6+.4*(variant%4))*u)+.82*spring*(1.-spring)
	_pose("release",LAND*u+clampf(after,0.,.24))
	var bank := .53*sin(PI*u)*(1. if variant%2==0 else -1.)
	body.rotation.z = bank
	body.position = Vector3.UP*(altitude+RADIUS)-body.basis.y*RADIUS
	shade.scale = Vector3.ONE*(.68+.135*altitude)
	if after>=0. and after<.23: _landing(after)
	focus.y = .68+.48*altitude
	skin.emission_energy_multiplier = .69+.55*exp(-7.*absf(after))

# A few grains of earth, with no fluid, damaging radius or flash.
func _landing(age: float) -> void:
	var t := age/.23
	spray.visible = true
	spray.position = Vector3.ZERO
	spray.multimesh.visible_instance_count = 14
	for i in 14:
		var a := TAU*i/14.+.14*sin(i)
		var dir := Vector3(cos(a),0.,sin(a))
		var p := dir*(.4+(.59+.18*sin(i*6.71))*t)
		p.y = .023+(.56+.17*cos(i))*t*(1.-t)
		var size := Vector3(.024,.02,.073)*(1.-t)
		var basis := Basis.looking_at(dir).scaled_local(size)
		spray.multimesh.set_instance_transform(i,Transform3D(basis,p))
		spray.multimesh.set_instance_color(i,Color("afa27b").srgb_to_linear())

# All distances and heights here are in model units. The root remains
# under the control of the simulation, even while the shell is airborne.
func play_state(phase: String, age: float, distance: float = 0., moving: bool = false,
		duration: float = 0., variant: int = 0) -> void:
	var t := maxf(age,0.)
	if phase=="burst":
		sample("burst",BREAK+t)
		return
	_reset()
	var glow := .57
	match phase:
		"load":
			var u := clampf(t/(duration if duration>0. else .3),0.,1.)
			_pose("load",u*.3)
			var lift := smoothstep(.21,1.,u)
			body.scale = Vector3.ONE*(1.-.42*lift)
			body.rotation.x = 2.68*lift
			altitude = .82*lift
			body.position = Vector3.UP*(altitude+RADIUS*body.scale.y)-body.basis.y*RADIUS
			shade.scale = Vector3.ONE*(.68-.49*lift)
			glow += 1.63*sin(PI*u)
		"release":
			_fall(t,duration if duration>0. else LAND,variant)
			return
		"fuse":
			var u := clampf(t/(duration if duration>0. else FUSE),0.,1.)
			_pose("fuse",FUSE*u)
			glow = _charge(u)
			flash.visible = u>.14
			flash.light_energy = 7.*smoothstep(-.13,.03,(u-1.)*FUSE)
			shade.scale = Vector3.ONE*(.68+.32*u)
		"death":
			_pose("death",minf(t,1.34))
			body.position.z = .36*(1.-exp(-10.*t))
			body.position.y = .21*sin(PI*clampf(t/.262,0.,1.))
			shade.position.z = body.position.z
			glow *= 1.-smoothstep(.03,.29,t)
			skin.albedo_color = Color.WHITE.lerp(Color("766678"),smoothstep(.11,.69,t))
			var scale_left := 1.-smoothstep(.95,1.34,t)
			body.visible = scale_left>0.
			shade.visible = body.visible
			body.scale = Vector3.ONE*maxf(.001,scale_left)
			shade.scale *= maxf(.001,scale_left)
		"hit":
			sample("hit",minf(.68,t*1.94))
			return
		"guard","standby","roll","approach":
			if moving:
				_spin(distance)
				_trail(t,0.)
				glow += .23+.15*sin(2.*distance/RADIUS)
				if phase=="guard": glow += .66
			elif phase=="guard":
				_pose("guard",minf(t,.9))
				glow += .83+.53*sin(14.*t)
				shade.scale = Vector3.ONE*(1.-.32*smoothstep(.67,.9,t))
			elif phase=="standby":
				_pose("standby",fposmod(t,2.6))
				glow += .21*sin(TAU*t/2.6)
			else:
				_spin(distance)
		_:
			sample("idle",fposmod(t,2.4))
			return
	skin.emission_energy_multiplier = glow

func _trail(t: float, z: float) -> void:
	spray.visible = true
	spray.position.z = z
	var count := 0
	for i in 22:
		var age := fposmod(t*3.3+.618*i,1.)
		if age>t*3.3: continue
		var side := 1. if i%2==0 else -1.
		var p := Vector3(side*(.08+.33*age),.018+(.41+.23*sin(3.7*i))*age*(1.-age),-.18-age*1.72)
		var s := (.021+.01*sin(2.4*i))*(1.-age)
		spray.multimesh.set_instance_transform(count,Transform3D(Basis.IDENTITY.scaled(Vector3(s,s,s*1.9)),p))
		spray.multimesh.set_instance_color(count,Color("989834").srgb_to_linear())
		count += 1
	spray.multimesh.visible_instance_count = count

func _scatter(age: float) -> void:
	puddle.visible = true
	puddle.material_override.set_shader_parameter("age",age)
	spray.position = Vector3.ZERO
	var count := 0
	for i in DROPS:
		var cluster := floori(i/3.)
		var seed := fposmod(sin(83.1*cluster)*811.34,1.)
		var off := i%3
		var theta := 2.4*cluster+.039*off+.21*seed
		var radial := Vector3(cos(theta),0.,sin(theta))
		var u := (age-.016*off-.04*seed)/(.39+.48*seed)
		if u<=0. or u>=1.: continue
		var h := .70+.17*cos(34.*cluster)
		var arc := 1.2+4.3*seed-.47*off+.21*cos(7.82*i)
		var reach := 1.2+.88*fposmod(.41*cluster,1.)-.17*off+.09*sin(2.1*i)
		var p := radial*(.41+reach*u) + Vector3.UP*(h+arc*u)*(1.-u)
		var v := radial*reach+Vector3.UP*(arc-h-2.*arc*u)
		var r := (.04+.046*seed-.015*off)*(1.-.55*u)
		var axes := Basis.looking_at(v).scaled_local(Vector3(1.,1.,1.+1.85*absf(v.normalized().y))*r)
		spray.multimesh.set_instance_transform(count,Transform3D(axes,p))
		var tint := Color("66870c").lerp(Color("c5db28"),fposmod(.382*i,1.))
		spray.multimesh.set_instance_color(count,tint.srgb_to_linear())
		count += 1
	spray.multimesh.visible_instance_count = count
	spray.visible = count>0
	count = 0
	for i in fragments.multimesh.instance_count:
		var u := age/(.62+.19*sin(1.7*i))
		if u>=1.: continue
		var radial := Vector3(cos(2.4*i),0.,sin(2.4*i))
		var p := radial*(.58+(.84+.61*sin(3.7*i))*u)
		p.y = (.79+(3.13+1.9*cos(1.32*i))*u)*(1.-u)
		var axes := Basis(radial,12.*u+i).scaled_local(Vector3(.071,.19,.34)*(1.-u*u))
		fragments.multimesh.set_instance_transform(count,Transform3D(axes,p))
		var tint := Color("966382") if i%4 else Color("edcba9")
		fragments.multimesh.set_instance_color(count,tint.srgb_to_linear())
		count += 1
	fragments.multimesh.visible_instance_count = count
	fragments.visible = count>0
