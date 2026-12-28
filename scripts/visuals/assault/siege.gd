extends Node3D
## A pose sampler in local metres, +X downrange. Rendering has no authority
## over target layers, splash, timers, or how many units occupy the vehicle.
const MODEL := preload("res://assets/models/expedition_siege/expedition_siege.glb")
const Crew := preload("res://scripts/visuals/assault/siege_operator.gd")
const Gear := preload("res://scripts/visuals/assault/siege_running_gear.gd")
const Shot := preload("res://scripts/visuals/assault/siege_fx.gd")
const Damage := preload("res://scripts/visuals/assault/crash_effects.gd")
const DATA := "res://data/forces/远征军/攻坚小队/unit.json"
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const CELLS_TO_METRES := 2.2
const SCALE := Crew.SCALE
const AXLE := Vector3(0.,.79,0.)
const PIVOT := .79*SCALE
const BARREL := .615*SCALE
const REST_ANGLE := .768
const BRACES := [Vector3(-.214,.35,.156),Vector3(.214,.35,.156),Vector3(0.,.35,-.18)]
const CAPS := [Vector3(-.41,.041,.37),Vector3(.41,.041,.37),Vector3(0.,.041,-.345)]
var speed: float
var cadence: float
var deploy_seconds: float
var pack_seconds: float
var weapon: Dictionary
var members: Array[Node3D] = []
var crew: Array[Crew] = []
var gun: Node3D
var legs: Array[Node3D] = []
var mount: Node3D
var trunnion: Node3D
var tube: Node3D
var gear := Gear.new()
var fx := Shot.new()
var load_round := MeshInstance3D.new()
var damage: Damage
var lamp := OmniLight3D.new()
var recoil := 0.
var muzzle := Vector3.ZERO
var elevation := 0.
var yaw := 0.
var spread := 0.

func setup(stats: Dictionary = {}) -> void:
	if stats.is_empty():
		stats = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	deploy_seconds = stats.skills.deployment.deploy_seconds
	pack_seconds = stats.skills.deployment.pack_seconds
	speed = stats.speed*CELLS_TO_METRES
	weapon = stats.attack_modes[0]
	cadence = float(weapon.attack_duration)+float(weapon.interval)
	gun = MODEL.instantiate()
	add_child(gun)
	for n in ["GunnerRig","LoaderRig","SpotterRig"]:
		var body: Node3D = gun.get_node(n)
		body.owner = null
		body.reparent(self,false)
		var operator := Crew.new()
		operator.setup(body,crew.size())
		crew.append(operator)
		members.append(body)
	gun.rotation.y = PI*.5
	gun.scale = Vector3.ONE*SCALE
	mount = gun.get_node("Mount")
	trunnion = gun.get_node("Trunnion")
	tube = gun.get_node("Tube")
	for n in ["LegR","LegL","Spur"]: legs.append(gun.get_node(n))
	gun.add_child(gear)
	gear.setup()
	add_child(fx)
	fx.setup()
	load_round.mesh = fx.round_mesh()
	add_child(load_round)
	add_child(lamp)
	lamp.shadow_enabled = false
	lamp.light_color = Color("ffb450")
	lamp.omni_range = 3.62
	# Fill the concealed inner faces exposed by the separate mobile joints.
	_joint(trunnion,AXLE+Vector3(0.,.067,.063),.154,.303,0.)
	_joint(mount,Y*.622,.14,.094,PI*.5)
	for pivot in BRACES: _joint(mount,pivot,.111,.202,0.)
	sample(0.)

func _joint(parent: Node3D, pivot: Vector3, radius: float, height: float, tilt: float) -> void:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 12
	mesh.rings = 0
	mesh.top_radius = radius
	mesh.bottom_radius = radius*.974
	mesh.height = height
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("454448")
	mat.metallic = .47
	mat.roughness = .59
	mesh.material = mat
	var cover := MeshInstance3D.new()
	cover.mesh = mesh
	cover.position = pivot
	cover.rotation.z = tilt+PI*.5
	parent.add_child(cover)

func extension(state: String, remaining: float, pack_from := 1.) -> float:
	match state:
		"deploying": return clampf(1.-remaining/deploy_seconds,0.,1.)
		"deployed": return 1.
		"packing": return pack_from*clampf(remaining/pack_seconds,0.,1.)
	return 0.

static func _around(pivot: Vector3, axes: Basis, offset: Vector3) -> Transform3D:
	return Transform3D(axes,pivot+offset-axes*pivot)

func _carriage(distance: float, turn: float, death: float, drop_age: float) -> void:
	var lock := smoothstep(.4,.577,spread)
	var lift := .049*sin(lock*PI)
	var land := smoothstep(-.015,.079,drop_age)*(1.-smoothstep(.082,.286,drop_age))
	var bounce := maxf(0.,drop_age-.18)
	var lower := lift-.049*land+.024*sin(23.*bounce)*exp(-9.*bounce)
	var strain := smoothstep(.06,.555,death)
	gear.sample(distance/SCALE,turn,smoothstep(.554,.756,spread),lower)
	mount.transform = _around(Y*.348,Basis(Z,.33*strain),Y*(lower-.167*strain-.015*recoil))
	for i in 3:
		var pivot: Vector3 = BRACES[i]
		var from: Vector3 = CAPS[i]-pivot
		var dest := Vector3(0.,-.093,.43)
		var folding := 1.-smoothstep(.074+.046*i,.451+.04*i,spread)
		var rotation := Quaternion(from.normalized(),dest.normalized())
		var tilt := Basis(Quaternion.IDENTITY.slerp(rotation,folding))
		if i==2:
			# Telescope the rear spur into the post without swinging its
			# heel down through the floor or back into the operator.
			var axis := Basis(Quaternion(Y,from.normalized()))
			tilt = axis.scaled_local(Vector3(1.,1.-.56*folding,1.))*axis.transposed()
		var split := Vector3(from.x,.0,from.z)*.52*strain
		legs[i].transform = _around(pivot,Basis(Y,.21*strain)*tilt,Y*lower+split)

static func _mouth(angle: float, pitch: float) -> Vector3:
	return Y*PIVOT+Basis(Y,angle)*Vector3(cos(pitch),sin(pitch),0.)*BARREL

static func _aim(point: Vector3) -> Vector2:
	var angle := -atan2(point.z,point.x)
	var pitch := REST_ANGLE
	for i in 4: pitch = Shot.angle_at(_mouth(angle,pitch),point)
	return Vector2(angle,pitch)

func _sight(aim: Vector2, shot: float) -> void:
	var lock := smoothstep(.514,.988,spread)
	var kick := smoothstep(0.,.069,shot)*(1.-smoothstep(.083,.438,shot))
	var settle := maxf(0.,shot-.072)
	var feed := smoothstep(.353,.751,shot)*(1.-smoothstep(1.234,1.647,shot))
	yaw = aim.x*lock
	elevation = lerpf(.182,aim.y,lock)+.069*kick-.267*feed+.026*sin(26.*settle)*exp(-6.*settle)
	recoil = kick-.11*sin(21.*settle)*exp(-8.*settle)

func _weapon(death: float) -> void:
	var axes := Basis(Y,yaw)
	var slide := Basis(X,REST_ANGLE-elevation)
	var offset := mount.position
	# A broken pivot throws the whole cradle clear, then it bounces on
	# one side. Keep the bore and breech together through that rotation.
	if death>=0.:
		var t := maxf(0.,death-.066)
		var land := .68
		var air := minf(t,land)
		var after := maxf(t-land,0.)
		var fall := smoothstep(.004,land,t)
		var roll := .15*sin(16.*after)*exp(-6.*after)
		offset = Vector3(-.175,0.,1.06)*(air+.153*(1.-exp(-6.*after)))
		offset.y = 4.905*(air*(land-air)+maxf(0.,after*(.217-after)))/SCALE-.591*fall
		axes = Basis(Z,1.55*fall+roll)*Basis(Y,yaw+fall*1.02)
	trunnion.transform = _around(AXLE,axes,offset)
	tube.transform = trunnion.transform*_around(AXLE,slide,-.132*recoil*Vector3(0.,sin(elevation),cos(elevation)))

func _refill(t: float, port: Vector3) -> void:
	load_round.visible = t>.568 and t<1.341
	if not load_round.visible: return
	var hand := crew[1].round_in_hand
	var push := smoothstep(1.064,1.341,t)
	var angle := lerpf(1.37,.19,smoothstep(.784,1.127,t))
	load_round.basis = Basis(Y,.12+yaw)*Basis(X,-angle)
	load_round.position = (hand-Y*.118*(1.-smoothstep(.60,.819,t))).lerp(port+Vector3(.096,.011,.253),push)
	load_round.scale = Vector3.ONE*.74*smoothstep(.568,.655,t)*(1.-smoothstep(1.248,1.341,t))

func _wreck(t: float) -> void:
	if t<0.:
		if damage: damage.hide()
		return
	if not damage:
		damage = Damage.new()
		add_child(damage)
		damage.setup()
	damage.show()
	damage.begin(t,t-.095,Vector3(.91,0.,-.2),Vector3.ZERO,true)
	damage.blast(t,Vector3(.046,1.09,.095),.802)
	damage.impact(t-.097,Vector3.ZERO,Vector3(-.47,.27,.86),.62)
	damage.embers(t-.235,Vector3(.12,.537,.21),.58)
	damage.finish()

## target is fixed at release. A second point retargets the sight only after
## the loader has withdrawn their hand. Negative shot_age means hold fire.
func sample(time: float, travel := 0., velocity := 0., extension_ratio := 0.,
		target := Vector3(14.,0.,0.), shot_age := -1., death_age := -1.,
		turn := 0., next_target := Vector3.INF, landing := 10.) -> void:
	spread = clampf(extension_ratio,0.,1.)
	var t := shot_age if spread>=.999 and death_age<0. else -1.
	var aim := _aim(target)
	muzzle = _mouth(aim.x,aim.y)
	if next_target.is_finite() and t>1.35:
		var next := _aim(next_target)
		var f := smoothstep(1.35,1.95,t)
		aim = Vector2(lerp_angle(aim.x,next.x,f),lerpf(aim.y,next.y,f))
	_sight(aim,t)
	_carriage(travel,turn,death_age,landing)
	_weapon(death_age)
	var grips := Transform3D(Basis(Y,yaw),mount.position)
	var port := grips*Vector3(-.19,.832,-.269)*SCALE
	for person in crew:
		person.sample(time,travel,velocity,spread,yaw,recoil,t,death_age,landing,grips,port)
	_refill(t,port)
	var flight := target.length()/(CELLS_TO_METRES*float(weapon.delivery.speed))
	fx.sample(t,muzzle,target,flight)
	lamp.position = muzzle
	lamp.visible = t>=0. and t<.121
	lamp.light_energy = 3.67*(1.-smoothstep(.016,.121,t))
	_wreck(death_age)

func pose_drop(age: float) -> void:
	sample(age,0.,0.,0.,Vector3(14.,0.,0.),-1.,-1.,0.,Vector3.INF,age)
