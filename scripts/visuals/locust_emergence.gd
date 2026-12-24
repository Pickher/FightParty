extends RefCounted
## Spawn positions for one six-egg clutch, independent of subsequent host movement.
const SETTLE := .16
const FOLLOW := .64

# Mirror the tilt slightly outward. The membrane and first pose share this axis.
static func headings(heading: float) -> Vector2:
	return Vector2(heading+.21,heading-.21)


static func sites(center: Vector3, heading: float) -> Array[Vector3]:
	var forward := Vector3(cos(heading),0.,sin(heading))
	var right := Vector3(forward.z,0.,-forward.x)
	var result: Array[Vector3] = []
	for offset in [Vector2(-.89,.15),Vector2(.87,.24),Vector2(-.55,.65),
			Vector2(.53,.66),Vector2(-.67,-.56),Vector2(.68,-.58)]:
		result.append(center+right*offset.x+forward*offset.y)
	return result

static func place(actor: Node3D, site: Vector3, goal: Vector3, age: float) -> void:
	actor.visible = age >= 0.
	var step := smoothstep(SETTLE,FOLLOW,age)
	actor.transform = Transform3D(Basis.IDENTITY,site.lerp(goal,step))
