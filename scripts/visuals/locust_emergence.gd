extends RefCounted
## Relative to the summon's birth tick. Each hatchling travels to its own
## interpolated game position, even when the spawn is clamped by a map edge.
const Host = preload("res://scripts/visuals/tunneler_actor.gd")
const JUMP_TIME := .38

static func release(side: int) -> float:
	return Host.RELEASE[0 if side < 0 else 1]

static func place(actor: Node3D, start: Vector3, goal: Vector3, heading: float, side: int, age: float) -> void:
	var t := clampf(age / JUMP_TIME, 0., 1.)
	var out := Vector3(sin(heading),0.,-cos(heading))*side
	var arc := 4.*t*(1.-t)
	actor.visible = age >= 0.
	actor.position = start.lerp(goal,t) + (Vector3.UP*.39+out*.21)*arc
	actor.rotation = Vector3(cos(heading),0.,sin(heading))*(-side*.31*arc)
	actor.scale = Vector3.ONE*lerpf(.72,1.,smoothstep(0.,.28,t))
