extends RefCounted
## Ground coordinates for one six-egg clutch. The two outer sacs stay still
## while they split. Their occupants then unfold and join the displayed units.
const Clutch = preload("res://scripts/visuals/tunneler_clutch.gd")
const SETTLE := .16
const FOLLOW := .64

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
	var rise := smoothstep(0.,.21,age)
	var size := .63+.37*rise
	var p := site.lerp(goal,step)
	p.y += .048*(1.-rise)+.024*sin(PI*rise)
	actor.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*size),p)
