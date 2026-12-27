extends Node3D
## Metres, local +Z along the incoming flight path. t=0 is the last
## load-bearing pin breaking. Parts have independent transforms after release.
const Carrier := preload("res://scripts/visuals/assault/airlift.gd")
const Fall := preload("res://scripts/visuals/assault/falling_breaker.gd")
const Effects := preload("res://scripts/visuals/assault/crash_effects.gd")
const DETACH := .19
const RACK_HIT := 1.17
const HULL_HIT := 1.12
const SPEED := 4.7
const BELLY := 5.68
const LOAD := Vector3(0.,BELLY+Carrier.Rack.VEHICLE_Y,Carrier.Rack.VEHICLE_Z)
var plane := Carrier.new()
var tank := Fall.new()
var fx := Effects.new()
var vehicle: Node3D
var rack: Carrier.Rack
var torn: Transform3D
var tank_hit: Vector3
var hull_hit: Vector3
var nozzle: Vector3

func setup() -> void:
	add_child(plane)
	plane.setup(true)
	vehicle = plane.rack.vehicle
	vehicle.reparent(self,false)
	tank.setup(vehicle)
	rack = plane.rack
	rack.reparent(self,false)
	add_child(fx)
	fx.setup()
	_sample_plane(DETACH)
	torn = _bridge()
	_sample_plane(-.31)
	nozzle = plane.transform*plane.craft.transform*plane.craft.mount("EngineL").origin
	tank_hit = LOAD+tank.pose(Fall.HIT).origin+Vector3(.13,0.,1.53)
	tank_hit.y = .04
	hull_hit = ground_point(HULL_HIT,Vector3(1.,0.,2.48))
	sample(-1.)

static func _flight(t: float) -> Transform3D:
	var air := clampf(t,0.,HULL_HIT)
	# Forward momentum and a starboard pull after the first pod fails.
	# The remaining thrust is lost over the first third of a second.
	var scrape := clampf((t-HULL_HIT)/.69,0.,1.)
	var slide := .69*scrape*(1.-.5*scrape)
	var pull := air*air/.68 if air<.34 else air-.17
	var z := SPEED*(minf(t,HULL_HIT)+slide)
	var x := -5.25*(pull+slide)
	var y := BELLY-(BELLY-1.8)*pow(air/HULL_HIT,2.)
	var yaw := -.41*smoothstep(.0,1.57,t)
	var wave := 1.-smoothstep(-.77,-.31,t)
	var turn := Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,.045*wave)
	var roll := .036*wave*sin(4.*t)+.032*sin(PI*smoothstep(-.30,0.,t))
	turn *= Basis(Vector3.BACK,roll)
	return Transform3D(turn,Vector3(x,y+.074*sin(5.*t)*wave,z))

static func ground_point(t: float, local: Vector3) -> Vector3:
	var frame := _flight(t)
	frame.origin.y = 0.
	return frame*local

func _sample_plane(t: float) -> void:
	var clip := .85*clampf(t/HULL_HIT,0.,1.)+maxf(0.,t-HULL_HIT)
	plane.craft.sample_breakup(clip)
	plane.fly(_flight(t),t)
	plane.jets.visible = t<-.31
	if t>=-.31:
		# The other pod briefly counters the roll before its jet goes out.
		plane.jets.visible = t<.32
		plane.jets.begin()
		var exhaust := plane.craft.transform*plane.craft.mount("EngineR")
		var thrust := 1.-smoothstep(.02,.32,t)
		var tip := exhaust.origin-exhaust.basis.y.normalized()*thrust*(1.75+.22*cos(t*47.))
		plane.jets.streak(exhaust.origin,tip,.25,Color(.09,.47,1.,thrust))
		plane.jets.streak(exhaust.origin,exhaust.origin.lerp(tip,.68),.13,Color(.69,.97,1.,thrust))
		plane.jets.finish()

func _bridge() -> Transform3D:
	var tr := plane.transform*plane.craft.transform*plane.craft.hull_frame()
	tr.basis = tr.basis.orthonormalized()
	return tr

func _broken_rack(t: float) -> Transform3D:
	var air := clampf((t-DETACH)/(RACK_HIT-DETACH),0.,1.)
	var ground := clampf((t-RACK_HIT)/.32,0.,1.)
	var travel := (RACK_HIT-DETACH)*air+.32*ground*(1.-.5*ground)
	var p := torn.origin+Vector3(-2.62,0.,-1.79)*travel
	p.y = lerpf(torn.origin.y,.524,air*air)+.15*sin(PI*ground)
	var end := Basis(Vector3.UP,-.49)*Basis(Vector3.RIGHT,-.233)*Basis(Vector3.BACK,PI)
	var spin := torn.basis.slerp(end,air)*Basis(Vector3.BACK,-.041*sin(PI*ground))
	return Transform3D(spin,p)

func sample(t: float) -> void:
	_sample_plane(t)
	rack.transform = _bridge() if t<DETACH else _broken_rack(t)
	rack.break_locks(t)
	if t<0.:
		vehicle.transform = rack.transform*Transform3D(Basis.IDENTITY,LOAD-Vector3.UP*BELLY)
	else:
		vehicle.transform = Transform3D(Basis.IDENTITY,LOAD)*tank.pose(t)
	tank.sample(maxf(0.,t))
	fx.begin(t-Fall.HIT,t-HULL_HIT,hull_hit)
	fx.failure(t,nozzle,plane.transform*plane.craft.transform*plane.craft.mount("EngineL").origin)
	fx.clamps(t,Vector3(0.,LOAD.y+Carrier.Rack.SOCKET_HEIGHT,LOAD.z))
	fx.impact(t-Fall.HIT,tank_hit,Vector3(.96,0.,3.9),.81)
	fx.blast(t-Fall.HIT-.15,LOAD+tank.pose(Fall.HIT+.15).origin+Vector3.UP*1.48,1.16)
	fx.impact(t-HULL_HIT,hull_hit,Vector3(-4.5,0.,4.),1.27)
	fx.blast(t-HULL_HIT-.027,hull_hit+Vector3.UP*.78,1.91)
	fx.scrape(t-RACK_HIT,_broken_rack(RACK_HIT).origin,1.)
	for side in [-1.,1.]:
		var touch := HULL_HIT+.35
		var strike := ground_point(touch,Vector3(4.*side,0.,-1.78))
		fx.scrape(t-touch,strike,.76)
	fx.embers(t-1.07,vehicle.position+Vector3(0.,1.25,.0),.58)
	fx.embers(t-1.52,ground_point(t,Vector3(.58,.86,.24)),.95)
	fx.finish()
