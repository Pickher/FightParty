extends RefCounted
## A pair of chains on +X carries the load between first and second breaks.
## All offsets are metres in the flight frame. Local +Z points forward.
const Rack := preload("res://scripts/visuals/assault/cargo_rack.gd")
const BELLY := 8.15
const LOAD := Vector3(0.,4.,Rack.VEHICLE_Z)
const BEAM_Y := -.27
const RELEASE := .64
const G := 9.81
const HALF := 1.46
const HEIGHT := Rack.SOCKET_HEIGHT
const COM := Vector3(0.,1.18,0.)
const ANCHOR := Vector3(HALF,HEIGHT,0.)
const ARM := COM-ANCHOR
const LENGTH := BELLY+BEAM_Y-LOAD.y-HEIGHT
const LEAN := .265
const ANGLE := 79.*PI/180.
const CONTACT := 176.*PI/180.
const DESCENT := .8
const FORWARD := 3.
const DOWN := Vector3.DOWN
const START := Vector3(HALF,BELLY+BEAM_Y,LOAD.z)
const REST := .4017
var hit: float
var rate: float
var release_center: Vector3
var velocity: Vector3

static func upper(side: float, station: float) -> Vector3:
	return Vector3(side*HALF,BEAM_Y,station+LOAD.z)

static func lower(side: float, station: float) -> Vector3:
	return Vector3(side*HALF,HEIGHT,station)

func _init() -> void:
	# The last hinge is moving too. Solve for the angular speed that
	# lands the roof first, with no change in velocity at chain failure.
	var arm := Basis(Vector3.BACK,ANGLE)*ARM
	release_center = _pivot(1.)+arm
	var hinge_speed := Vector3(-cos(LEAN),sin(LEAN),0.)*(2.*LEAN*LENGTH/RELEASE)
	hinge_speed += Vector3(0.,-DESCENT,FORWARD)
	var tangent := Vector3.BACK.cross(arm)
	var drop := release_center.y-_roof_height(CONTACT,0.)-COM.y*cos(CONTACT)
	drop += tangent.y*(CONTACT-ANGLE)
	var seconds := (hinge_speed.y+sqrt(hinge_speed.y*hinge_speed.y+2.*G*drop))/G
	hit = RELEASE+seconds
	rate = (CONTACT-ANGLE)/seconds
	velocity = hinge_speed+tangent*rate

func _pivot(u: float) -> Vector3:
	var lean := LEAN*u*u
	var top := START+Vector3(0.,-DESCENT,FORWARD)*RELEASE*u
	return top+Vector3(-sin(lean),-cos(lean),0.)*LENGTH

func pose(t: float) -> Transform3D:
	if t<=RELEASE:
		var u := clampf(t/RELEASE,0.,1.)
		var angle := u*u*(ANGLE+(2.*ANGLE-rate*RELEASE)*(1.-u))
		var turn := Basis(Vector3.BACK,angle)
		return Transform3D(turn,_pivot(u)-turn*ANCHOR)
	var air := minf(t,hit)-RELEASE
	var center := release_center+velocity*air+DOWN*(.5*G*air*air)
	if t<=hit:
		var roll := Basis(Vector3.BACK,ANGLE+rate*air)
		return Transform3D(roll,center-roll*COM)
	# A short rebound and a roof-first skid. Both treads stay up.
	var age := t-hit
	var rock := clampf(age/.19,0.,1.)
	var roll := PI+(CONTACT-PI)*(1.-rock)+.126*sin(TAU*rock)*(1.-rock)
	var pitch := REST*smoothstep(.032,.365,age)+.026*sin(PI*smoothstep(.36,.54,age))
	var skid := clampf(age/.64,0.,1.)
	var turn := Basis(Vector3.UP,-.21*smoothstep(.0,.56,age))*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,roll)
	center += velocity*(.64*skid*(1.-.5*skid))
	var p := center-turn*COM
	p.y = _roof_height(roll,pitch)+.125*sin(PI*rock)
	return Transform3D(turn,p)

# Support points of the actual roof, launcher tubes and forward cab.
# The twin tube ridges contact first. The nose settles on its upper plate.
static func _roof_height(roll: float, pitch: float) -> float:
	var x := absf(sin(roll))*cos(pitch)
	var y := -cos(roll)*cos(pitch)
	var z := sin(pitch)
	var high := maxf(1.02258*x+2.48871*y-1.44969*z,.85010*x+2.48871*y-.96510*z)
	high = maxf(high,maxf(.82547*x+2.44765*y-.20945*z,.79260*x+2.43121*y-.14373*z))
	return maxf(high,.21766*x+2.03697*y+.78439*z)
