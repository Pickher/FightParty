extends Node3D
## A pose sampler in local metres, +X downrange. Rendering has no authority
## over target layers, splash, timers, or how many units occupy the vehicle.
const MODEL := preload("res://assets/models/expedition_siege/expedition_siege.glb")
const Crew := preload("res://scripts/visuals/assault/siege_operator.gd")
const Gear := preload("res://scripts/visuals/assault/siege_running_gear.gd")
const Chassis := preload("res://scripts/visuals/assault/siege_chassis.gd")
const Fall := preload("res://scripts/visuals/assault/siege_fall.gd")
const Fire := preload("res://scripts/visuals/assault/siege_fire.gd")
const Wreck := preload("res://scripts/visuals/assault/siege_wreck.gd")
const Equipment := preload("res://scripts/visuals/assault/siege_equipment.gd")
enum Death { IMPACT, FIRE, ASSIMILATION }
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
var frame := Chassis.new()
var fx: Shot
var load_round := MeshInstance3D.new()
var damage: Damage
var fire: Fire
var wreck: Wreck
var casualty := Fall.new()
var equipment := Equipment.new()
var conversion_ready := false
var lamp := OmniLight3D.new()
var recoil := 0.
var muzzle := Vector3.ZERO
var elevation := 0.
var yaw := 0.
var spread := 0.

func setup(stats: Dictionary = {}, external_shots := false) -> void:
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
	equipment.setup(self,gun)
	gun.rotation.y = PI*.5
	gun.scale = Vector3.ONE*SCALE
	mount = gun.get_node("Mount")
	trunnion = gun.get_node("Trunnion")
	tube = gun.get_node("Tube")
	for n in ["LegR","LegL","Spur"]: legs.append(gun.get_node(n))
	add_child(gear)
	gear.setup()
	add_child(frame)
	frame.setup()
	# In battle the projectile can outlive the crew or leave their camera bounds.
	if not external_shots:
		fx = Shot.new()
		add_child(fx)
		fx.setup()
	load_round.mesh = Shot.round_mesh()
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

func _carriage(distance: float, turn: float, death: float) -> void:
	var strain := smoothstep(.06,.555,death)
	var lower := frame.offset/SCALE
	gear.sample(distance,turn,spread,frame.offset,frame.steer)
	mount.transform = _around(Y*.348,Basis(Z,.33*strain),Y*(lower-.167*strain-.015*recoil))
	for i in 3:
		var pivot: Vector3 = BRACES[i]
		var from: Vector3 = CAPS[i]-pivot
		# Forward feet become the outside spars of the fork. The rear
		# heel swivels up toward the axle underneath the two pillions.
		var dest := Vector3(-from.x*.14,.055,.397) if i!=2 else Vector3(0.,.015,-.405)
		var folding := 1.-smoothstep(.314+.029*i,.48+.029*i,spread)
		var tilt := Basis(Quaternion.IDENTITY.slerp(Quaternion(from.normalized(),dest.normalized()),folding))
		var split := Vector3(from.x,.0,from.z)*.52*strain
		var clear := (lower if spread<.48 else lower*folding)
		legs[i].transform = _around(pivot,Basis(Y,.21*strain)*tilt,Y*clear+split)

static func _mouth(angle: float, pitch: float) -> Vector3:
	return Y*PIVOT+Basis(Y,angle)*Vector3(cos(pitch),sin(pitch),0.)*BARREL

static func _aim(point: Vector3) -> Vector2:
	var angle := -atan2(point.z,point.x)
	var pitch := REST_ANGLE
	for i in 4: pitch = Shot.angle_at(_mouth(angle,pitch),point)
	return Vector2(angle,pitch)

## Shared by detached shells and the rig. Independent of the vehicle yaw.
static func launch_point(target: Vector3) -> Vector3:
	var aim := _aim(target)
	return _mouth(aim.x,aim.y)

func _sight(aim: Vector2, shot: float, feed_time: float) -> void:
	var lock := smoothstep(.698,.959,spread)
	var kick := smoothstep(0.,.069,shot)*(1.-smoothstep(.083,.438,shot))
	var settle := maxf(0.,shot-.072)
	var feed := smoothstep(.353,.751,feed_time)*(1.-smoothstep(1.234,1.647,feed_time))
	var sight := smoothstep(.73,.808,spread)-smoothstep(.808,.946,spread)
	var check := smoothstep(.846,.933,spread)-smoothstep(.933,.997,spread)
	yaw = aim.x*lock-.156*sight+.057*check
	elevation = lerpf(.018,aim.y,smoothstep(.617,.925,spread))+.061*sight-.024*check+.069*kick-.267*feed+.026*sin(26.*settle)*exp(-6.*settle)
	recoil = kick-.11*sin(21.*settle)*exp(-8.*settle)

func _weapon(death: float) -> void:
	var axes := Basis(Y,yaw)
	var slide := Basis(X,REST_ANGLE-elevation)
	var raised := smoothstep(.494,.782,spread)
	var open := smoothstep(.652,.841,spread)
	var offset := mount.position+Vector3(0.,-.361,.115)*(1.-raised)
	# A broken pivot throws the whole cradle clear, then it bounces on
	# one side. Keep the bore and breech together through that rotation.
	if death>=0.:
		var t := clampf(death-.066,0.,2.16)
		var land := .68
		var air := minf(t,land)
		var after := maxf(t-land,0.)
		var fall := smoothstep(.004,land,t)
		var roll := .15*sin(16.*after)*exp(-6.*after)
		var impulse := Vector3(-.175,0.,1.06)*(air+.153*(1.-exp(-6.*after)))
		impulse.y = 4.905*(air*(land-air)+maxf(0.,after*(.217-after)))/SCALE-.591*fall
		offset = offset*(1.-fall)+impulse
		axes = Basis(Z,1.55*fall+roll)*Basis(Y,yaw+fall*1.02)
	trunnion.transform = _around(AXLE,axes,offset)
	tube.transform = trunnion.transform*_around(AXLE,slide,(-.132*recoil-.105*(1.-open))*Vector3(0.,sin(elevation),cos(elevation)))

func _refill(t: float, port: Vector3) -> void:
	load_round.visible = t>.568 and t<1.341
	if not load_round.visible: return
	var hand := crew[1].round_in_hand
	var push := smoothstep(1.064,1.341,t)
	var angle := lerpf(1.37,.19,smoothstep(.784,1.127,t))
	load_round.basis = Basis(Y,.12+yaw)*Basis(X,-angle)
	load_round.position = (hand-Y*.118*(1.-smoothstep(.60,.819,t))).lerp(port+Vector3(.096,.011,.253),push)
	load_round.scale = Vector3.ONE*.74*smoothstep(.568,.655,t)*(1.-smoothstep(1.248,1.341,t))

func _wreck(t: float, riding: bool) -> void:
	if t<0.:
		if damage: damage.hide()
		return
	if not damage:
		damage = Damage.new()
		add_child(damage)
		damage.setup()
	damage.show()
	damage.begin(t,t-.095,Vector3(.91,0.,-.2),Vector3.ZERO,true)
	if riding:
		damage.blast(t,Vector3(.02,.75,0.),1.04)
		damage.impact(t-.426,Vector3(.16,.06,-.03),Vector3(.45,.31,.07),.33)
		damage.impact(t-.781,Vector3(1.07,.06,.96),Vector3(.32,.16,.22),.22)
	else:
		damage.blast(t,Vector3(.046,1.09,.095),.802)
	damage.impact(t-.097,Vector3.ZERO,Vector3(-.47,.27,.86),.62)
	damage.embers(t-.235,Vector3(.12,.537,.21),.58)
	damage.finish()

## target is fixed at release. A second point retargets the sight only after
## the loader has withdrawn their hand. Negative shot_age means hold fire.
## first_load is an optional loading pose after deployment. It never delays
## a real shot and cannot produce a kick, muzzle flash or projectile.
func sample(time: float, travel := 0., velocity := 0., extension_ratio := 0.,
		target := Vector3(14.,0.,0.), shot_age := -1., death_age := -1.,
		turn := 0., next_target := Vector3.INF, landing := 10., steering := 0.,
		first_load := -1., death_kind := Death.IMPACT) -> void:
	if wreck and wreck.visible: wreck.sample(-1.)
	var riding := extension_ratio<.55
	var charred := death_kind==Death.FIRE and not riding
	var hold := death_kind==Death.ASSIMILATION and not riding
	var blast := death_age if not charred and not hold else -1.
	var broken := blast if not riding else -1.
	conversion_ready = hold and death_age>=1.95
	spread = clampf(extension_ratio,0.,1.)
	var ready := spread>=.9999 and death_age<0.
	var t := shot_age if ready else -1.
	var feed := first_load if ready and t<0. else t
	var aim := _aim(target)
	muzzle = _mouth(aim.x,aim.y)
	if next_target.is_finite() and t>1.35:
		var next := _aim(next_target)
		var f := smoothstep(1.35,1.95,t)
		aim = Vector2(lerp_angle(aim.x,next.x,f),lerpf(aim.y,next.y,f))
	_sight(aim,t,feed)
	frame.suspension(spread,travel,velocity,landing,steering)
	_carriage(travel,turn,broken)
	_weapon(broken)
	var center := gun.transform*trunnion.transform*AXLE
	frame.sample(spread,center)
	frame.sight(spread,center,yaw,recoil)
	frame.visible = broken<.16
	gear.visible = broken<.16
	var port := center+Basis(Y,yaw)*Vector3(-.19,.042,-.269)*SCALE
	var stamp := time-maxf(0.,death_age)
	for person in crew:
		person.sample(stamp,spread,yaw,recoil,feed,landing,port,frame)
	equipment.sample(crew,death_age,riding,charred)
	if death_age>=0.:
		for person in crew: casualty.sample(person,death_age,riding,charred)
		if riding:
			if not wreck:
				wreck = Wreck.new()
				add_child(wreck)
				wreck.setup(self)
			wreck.sample(death_age)
		elif charred and not fire:
			fire = Fire.new()
			add_child(fire)
			fire.setup(crew)
	if fire: fire.sample(death_age if charred else -1.)
	_refill(feed,port)
	if fx:
		var flight := target.length()/(CELLS_TO_METRES*float(weapon.delivery.speed))
		fx.sample(t,muzzle,target,flight)
	lamp.position = muzzle
	lamp.visible = t>=0. and t<.121
	lamp.light_energy = 3.67*(1.-smoothstep(.016,.121,t))
	_wreck(blast,riding)

## Reserved for a future assimilation visual. The caller owns conversion
## timing, unit replacement and cleanup. Anchors are in rig-local metres.
func conversion_anchors() -> Array[Transform3D]:
	var anchors: Array[Transform3D] = []
	if conversion_ready:
		for person in crew:
			var pose := person.root.transform*person.pose[0]
			anchors.append(pose.orthonormalized())
	return anchors

func pose_drop(age: float) -> void:
	sample(age,0.,0.,0.,Vector3(14.,0.,0.),-1.,-1.,0.,Vector3.INF,age)
