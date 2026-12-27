extends RefCounted
## Shared camera-relative path in grid cells. At 20 Hz the last visible
## sample of the 0.8 s approach can be tick 15 of 16.
const EDGE := 4.5 # including the fins, clamps and slung vehicle
const HOVER := 1.6 # additional metres over the authored 1.8 m flight pose
const TURN := .39
const ALIGNED := .9375
const RUN := 2.35 # distance along the front axis during the bend
const CROSS := 2.04 # distance along the drop pass during the bend
const TURN_SPEED := 3.*RUN/(ALIGNED-TURN)
const EXIT_HANDLE := 2.5*.8*(ALIGNED-TURN)/3. # match the 2.5 cells/s drop pass

static func departure(origin: Vector2, view: Rect2, u: float, side: float) -> Vector2:
	var climb := maxf(0.,origin.y-view.position.y)+maxf(EDGE,view.size.y*.077)
	var lead := minf(view.size.x*.091,climb*.31)
	var push := clampf((u-.14)/.72,0.,1.)
	return Vector2(side*lead*push*push, -climb*pow(push,2.32))

## The only camera-dependent part is the length of the straight run-in.
## Join the bend at its actual starting speed, even at full-map zoom.
static func arrival(distance: float, sweep: Vector2, u: float, side: float) -> Vector2:
	if u>=TURN: return _bend(sweep,u,side,false)
	var remaining := 1.-u/TURN
	var extra := maxf(0.,distance-RUN-TURN_SPEED*TURN)
	var run := RUN + TURN_SPEED*(TURN-u) + extra*remaining*remaining
	return -Vector2(side,0.)*run - sweep*CROSS

## The nose follows the derivative of the same ground path as the hull.
## P1 shares P0's lateral coordinate and P2 lies on the final sweep.
static func _bend(sweep: Vector2, u: float, side: float, tangent: bool) -> Vector2:
	var t := clampf((u-TURN)/(ALIGNED-TURN),0.,1.)
	var start := -Vector2(side,0.)*RUN-sweep*CROSS
	var first := -sweep*CROSS
	var last := -sweep*EXIT_HANDLE
	if tangent: return start.bezier_derivative(first,last,Vector2.ZERO,t).normalized()
	return start.bezier_interpolate(first,last,Vector2.ZERO,t)

static func bearing(heading: Vector2, phase: String, u: float, side: float) -> Vector2:
	if phase=="arrival":
		return _bend(heading,u,side,true)
	if phase=="takeoff":
		var target := Vector2(.49*side,-.87)
		return Vector2.from_angle(lerp_angle(heading.angle(),target.angle(),smoothstep(.23,.87,u)))
	return heading

## Local X pitches the nose. Bank into the turn and level before release.
static func attitude(phase: String, u: float, side: float, loaded: bool, sweep: Vector2) -> Basis:
	var pitch := 0.
	var roll := 0.
	if phase=="takeoff":
		pitch = .043*sin(PI*smoothstep(.04,.3,u))-.34*smoothstep(.18,.78,u)
		roll = side*.24*sin(PI*smoothstep(.21,.88,u))
	elif phase=="arrival":
		pitch = .075*(1.-smoothstep(.18,.53,u))-.083*sin(PI*smoothstep(.44,.89,u))
		roll = side*sweep.y*.32*sin(PI*smoothstep(.29,.92,u))
	var inertia := .68 if loaded else 1.
	return Basis(Vector3.RIGHT,pitch*inertia)*Basis(Vector3.BACK,roll*inertia)

static func power(phase: String, u: float) -> float:
	if phase=="takeoff": return smoothstep(.09,.42,u)
	if phase=="arrival": return .86*(1.-smoothstep(.23,.90,u))
	return 0.
