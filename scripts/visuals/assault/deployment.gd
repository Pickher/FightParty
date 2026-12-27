extends RefCounted
## The first/last simulation tick may be absent. Complete both trajectories
## before u=.90. The same view-space trajectory drives the hull and its HUD.
const EDGE := 4.5 # grid cells, including the fins, clamps and the slung vehicle
const HOVER := 1.6 # additional metres over the authored 1.8 m flight pose

static func offset(origin: Vector2, view: Rect2, phase: String, u: float, side: float) -> Vector2:
	if phase not in ["takeoff","arrival"]: return Vector2.ZERO
	# Travel to the top of this camera, not to the top of the entire map.
	var climb := maxf(0.,origin.y-view.position.y)+maxf(EDGE,view.size.y*.077)
	var lead := minf(view.size.x*.091,climb*.31)
	if phase=="takeoff":
		var push := clampf((u-.14)/.72,0.,1.)
		return Vector2(side*lead*push*push, -climb*pow(push,2.32))
	# Start high, pitch back to brake, then settle into the drop pass.
	var dist := clampf((.89-u)/.83,0.,1.)
	return Vector2(-side*lead*dist*dist,-climb*pow(dist,2.23))

static func bearing(heading: Vector2, phase: String, u: float, side: float) -> Vector2:
	var target: Vector2
	var turn: float
	match phase:
		"takeoff":
			target = Vector2(.49*side,-.87)
			turn = smoothstep(.23,.87,u)
		"arrival":
			# Enter on a diagonal, then bank onto the assigned sweep, even if
			# the destination is in the lower half and the sweep faces up.
			target = Vector2(.79*side,.61)
			turn = 1.-smoothstep(.17,.90,u)
		_: return heading
	return Vector2.from_angle(lerp_angle(heading.angle(),target.angle(),turn))

## Local X pitches the nose, Z banks the wings. Keep a slight counter-roll
## while braking. Both angles go to zero before the first passenger release.
static func attitude(phase: String, u: float, side: float, loaded: bool) -> Basis:
	var pitch := 0.
	var roll := 0.
	if phase=="takeoff":
		pitch = .043*sin(PI*smoothstep(.04,.3,u))-.34*smoothstep(.18,.78,u)
		roll = side*.24*sin(PI*smoothstep(.21,.88,u))
	elif phase=="arrival":
		pitch = .24*(1.-smoothstep(.18,.64,u))-.164*sin(PI*smoothstep(.31,.90,u))
		roll = side*(-.32*(1.-smoothstep(.17,.69,u))+.09*sin(PI*smoothstep(.51,.90,u)))
	var inertia := .68 if loaded else 1.
	return Basis(Vector3.RIGHT,pitch*inertia)*Basis(Vector3.BACK,roll*inertia)

static func power(phase: String, u: float) -> float:
	if phase=="takeoff": return smoothstep(.09,.42,u)
	if phase=="arrival":
		return .36*(1.-smoothstep(.46,.83,u))+.78*sin(PI*smoothstep(.22,.89,u))
	return 0.
