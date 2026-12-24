extends "res://scripts/visuals/ground_trails.gd"
## A single additive batch for all visible shots, including their contact flashes.
const BEAM_TIME := .175
const HIT_TIME := .18
const MAX_PARTS := 15

func beam(origin: Vector3, goal: Vector3, age: float) -> void:
	if age < 0. or age >= BEAM_TIME:
		return
	var u := age / BEAM_TIME
	var light := 1. - smoothstep(.24, 1., u)
	var width := .041 + .038*light
	streak(origin, goal, width*2.9, Color(.025,.235,1.,.54*light))
	streak(origin, goal, width, Color(.13,.89,1.,light))
	streak(origin, goal, width*.44, Color(.98,1.,1.,light))
	var v := origin.lerp(goal, u)
	streak(v, v.lerp(goal,.21), width*1.2, Color(.48,.94,1.,light))
	glow(goal, Vector3.ONE*(.22+.32*u), Color(.035,.51,1.,.77*light))
	glow(goal, Vector3.ONE*.16,Color(.77,.96,1.,light))
	for k in 4:
		var vec := Vector3(cos(k*2.4),.67+k*.3,sin(k*2.4))*.23
		streak(goal+vec*u,goal+vec*(u+.38),.028,Color(.48,.94,1.,light))

func bolt(origin: Vector3, goal: Vector3, age: float, duration: float, acid: bool, seed_id: int) -> void:
	if age < 0. or age >= duration+HIT_TIME:
		return
	var size := .073 if acid else .137
	var tint := Color(.37,.97,.044) if acid else Color(1.,.42,.018)
	var core := Color(.86,1.,.49) if acid else Color(1.,.93,.5)
	if age >= duration:
		var t := (age-duration)/HIT_TIME
		var power := 1.-smoothstep(.08,1.,t)
		glow(goal, Vector3.ONE*size*(2.9+2.6*t), Color(tint,power*.75))
		glow(goal, Vector3.ONE*size*1.75, Color(core,power))
		for k in 7:
			var a := seed_id*1.54 + k*2.4
			var v := Vector3(cos(a),.7+.56*sin(k*3.7),sin(a))*(1.7+k*.44)*size
			var p := goal+v*sqrt(t)
			streak(p-v*(.12 if acid else .27),p,size*(.42 if acid else .19), Color(core,power))
		return
	var progress := age/duration
	var at := origin.lerp(goal,progress)
	var axis := origin.direction_to(goal)
	var reach := minf(origin.distance_to(at),size*(4.6 if acid else 9.))
	if acid:
		at.y += .54*progress*(1.-progress)
		for j in 3:
			var drop := at-axis*(reach*(.42+.28*j))
			drop.y += .022*sin(j*3.+progress*6.)
			glow(drop, Vector3.ONE*size*(.52-.11*j), Color(tint,.88))
	else:
		streak(at-axis*reach,at,size*.88,Color(tint,.81))
		streak(at-axis*reach*.54,at,size*.44,core)
	glow(at, Vector3.ONE*size*2.34, Color(tint,.57))
	glow(at, Vector3.ONE*size, core)
	glow(at+axis*size*.22, Vector3.ONE*size*.6, Color.WHITE)
