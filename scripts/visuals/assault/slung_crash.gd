extends Node3D
## Seconds relative to the first arm release or the airburst.
## Local +Z is forward. Neither variant alters the live passenger list.
const Carrier := preload("res://scripts/visuals/assault/airlift.gd")
const Fall := preload("res://scripts/visuals/assault/falling_breaker.gd")
const Roll := preload("res://scripts/visuals/assault/roof_fall.gd")
const Effects := preload("res://scripts/visuals/assault/crash_effects.gd")
const BELLY := Roll.BELLY
const LOAD := Roll.LOAD
const STRIKE := LOAD+Vector3(-.86,1.29,.32)
const SKID := .66
const IMPACT := 1.19
const STALL := -.96
var plane := Carrier.new()
var tank := Fall.new()
var roll := Roll.new()
var last_grip: Transform3D
var fx := Effects.new()
var vehicle: Node3D
var rack: Carrier.Rack
var roof_hit: Vector3

func setup() -> void:
	add_child(plane)
	plane.setup(true)
	vehicle = plane.rack.vehicle
	vehicle.reparent(self,false)
	tank.setup(vehicle)
	rack = plane.rack
	rack.reparent(self,false)
	rack.add_belly_armor()
	last_grip = _flight(Roll.RELEASE,Roll.RELEASE).affine_inverse()*roll.pose(Roll.RELEASE)
	add_child(fx)
	fx.setup()
	roof_hit = roll.pose(roll.hit)*Vector3(-1.02258,2.48871,-1.44969)
	sample(-1.)

static func _flight(t: float, release: float) -> Transform3D:
	# Thrust decays on the loaded pass. Carry the remaining velocity through
	# the remaining arm, then bank away from the falling vehicle.
	var a := maxf(0.,t-release)
	var air := minf(a,IMPACT)
	var scrape := clampf((a-IMPACT)/SKID,0.,1.)
	var slide := SKID*scrape*(1.-.5*scrape)
	var pull := air*air/.72 if air<.36 else air-.18
	var x := -4.63*(pull+slide)
	var z := Roll.FORWARD*(minf(t,release+IMPACT)+slide)
	var y := BELLY-Roll.DESCENT*(minf(t,release)+air)
	y -= (BELLY-1.8-Roll.DESCENT*(release+IMPACT))*pow(air/IMPACT,2.)
	var pitch := 0.
	var bank := 0.
	if t<0.:
		var u := clampf(t/STALL,0.,1.)
		z -= 2.1*absf(STALL)*u*u+4.2*maxf(0.,STALL-t)
		y -= Roll.DESCENT*maxf(0.,STALL-t)+.84*smoothstep(.32,1.,u)
		pitch = .052*smoothstep(.71,1.,u)-.255*sin(PI*smoothstep(.21,1.,u))
		pitch += .155*sin(PI*smoothstep(.0,.47,u))
		bank = .086*sin(u*TAU*1.21)*sin(PI*u)
	var turn := Basis(Vector3.UP,-.38*smoothstep(.0,1.52,a))
	turn *= Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,bank)
	return Transform3D(turn,Vector3(x,y,z))

static func ground_point(t: float, release: float, local: Vector3) -> Vector3:
	var frame := _flight(t,release)
	frame.origin.y = 0.
	return frame*local

func _sample_plane(t: float, release: float) -> void:
	var a := maxf(0.,t-release)
	var clip := .85*minf(1.,a/IMPACT)+maxf(0.,a-IMPACT)
	plane.craft.sample_breakup(clip)
	plane.transform = _flight(t,release)
	var recovery := smoothstep(STALL,-.46,t)*(1.-smoothstep(.05,.64,t))
	plane.craft.vector_thrust((.62+.38*sin(t*16.))*recovery)
	plane.jets.begin()
	for i in 2:
		var power := 1.-smoothstep(STALL,.02+.36*i,t)
		if power<=0.: continue
		var pulse := 1.-.75*pow(sin(38.*t+1.42*i),4.)*smoothstep(STALL,-.33,t)
		var thrust := power*pulse
		var socket := plane.craft.transform*plane.craft.mount("EngineL" if i==0 else "EngineR")
		var tip := socket.origin-socket.basis.y.normalized()*thrust*(1.78+.12*cos(t*47.))
		plane.jets.glow(socket.origin,Vector3.ONE*.43,Color(.14,.65,1.,thrust))
		plane.jets.streak(socket.origin,tip,.25,Color(.09,.47,1.,thrust))
		plane.jets.streak(socket.origin,socket.origin.lerp(tip,.68),.13,Color(.69,.97,1.,thrust))
	plane.jets.finish()
	var beam := plane.transform*plane.craft.transform*plane.craft.hull_frame()
	beam.basis = beam.basis.orthonormalized()
	# The pivot of the transverse beam yields as the hull hits its side.
	beam.basis = beam.basis.slerp(plane.basis,.87*smoothstep(.63,1.13,a))
	# On impact the retracted jaws press the beam into the bay. Support
	# the lowest outer jaw across both stations as the fuselage rolls.
	var floor_y := 1.03*beam.basis.y.y+1.91*absf(beam.basis.x.y)+.7*absf(beam.basis.z.y)
	beam.origin.y = maxf(beam.origin.y,floor_y)
	rack.transform = beam
	rack.scorch(smoothstep(.11,1.25,a))

func _snap(age: float, side: float, chassis: Transform3D) -> void:
	if age<0. or age>.78: return
	for z in Carrier.Rack.STATIONS:
		fx.jaw_snap(age,chassis*Roll.lower(side,z),side)

## The caller chooses the crash clip. No projectile, hit signal or
## previous time sample is needed to start an airburst at t = 0.
func sample(t: float, airburst := false) -> void:
	var release := 0. if airburst else Roll.RELEASE
	var hull_time := release+IMPACT
	var tank_age := t-(Fall.HIT if airburst else roll.hit)
	var hull_age := t-hull_time
	var hull_hit := ground_point(hull_time,release,Vector3(1.,0.,2.48))
	var tank_hit := LOAD+Fall.IMPACT if airburst else roof_hit
	_sample_plane(t,release)
	var mounted := Transform3D(Basis.IDENTITY,LOAD-Vector3.UP*BELLY)
	if t<0.:
		vehicle.transform = rack.transform*mounted
		tank.set_damage(0.)
	elif airburst:
		vehicle.transform = Transform3D(Basis.IDENTITY,LOAD)*tank.pose(t)
		tank.sample(t)
	else:
		vehicle.transform = roll.pose(t)
		tank.set_damage(.85*smoothstep(0.,.37,tank_age))
	rack.sample_arm(0,mounted,t)
	var held := mounted
	if not airburst and t>0.:
		held = last_grip if t>=release else rack.transform.affine_inverse()*vehicle.transform
	rack.sample_arm(1,held,t-release)
	fx.begin(tank_age,hull_age,hull_hit,tank_hit,airburst)
	var initial := Transform3D(Basis.IDENTITY,LOAD)
	_snap(t,-1.,initial)
	_snap(t-release,1.,initial if airburst else roll.pose(release))
	if airburst:
		fx.air_hit(t,STRIKE)
		fx.embers(t-.48,vehicle.position+Vector3(0.,1.34,.0),.79)
	else:
		fx.roof_skid(tank_age,vehicle.transform)
	fx.impact(tank_age,tank_hit+Vector3.UP*.065,Vector3(2.1,0.,3.),.96)
	fx.impact(hull_age,hull_hit,Vector3(-4.5,0.,3.),1.23)
	fx.blast(hull_age-.03,hull_hit+Vector3.UP*.92,1.74)
	for side in [-1.,1.]:
		var strike := ground_point(hull_time+.35,release,Vector3(4.*side,0.,-1.78))
		fx.scrape(hull_age-.35,strike,.76)
	fx.embers(hull_age-.35,ground_point(t,release,Vector3(.58,.86,.24)),.95)
	fx.finish()
