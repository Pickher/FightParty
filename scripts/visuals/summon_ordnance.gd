extends Node3D
## Distances are in map cells. The projectile clock is supplied by the attack event.
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const Jet = preload("res://scripts/visuals/interceptor_pose.gd")
const HIT_TIME := .17
const LIMIT := 144
const PLASMA := Color(.061,.58,1.)
const WHITE := Color(1.,.92,.89)
const TAU_STEP := 2.399963
var glow := Trails.new()


func setup() -> void:
	add_child(glow)
	# Two exhausts per jet plus muzzle and impact lights.
	glow.setup(16*LIMIT+1024)
	glow.extra_cull_margin = 8.


func begin() -> void:
	glow.begin()


func finish() -> void:
	glow.finish()


func engines(pose: Transform3D, phase: float, move: float, born: float, death: float) -> void:
	var power := (.26+.74*move)*smoothstep(.03,.52,born)*(1.-smoothstep(.0,.29,death))
	if power < .01:
		return
	for side in [-1.,1.]:
		var local := Jet.EXHAUST
		local.x *= side
		var fold: float = .94*(1.-smoothstep(.035,.89,born))-.13*sin(PI*born)
		var pivot := Vector3(.212*side,0.,0.)
		local = pivot+(local-pivot).rotated(Vector3.BACK,fold*side)
		var at := pose*local
		var path := pose.basis.z*(.48+.67*power+.082*sin(phase*31.+side))
		glow.streak(at,at-path,.047*power,Color(PLASMA,.69))
		glow.streak(at,at-.54*path,.021*power,Color(.45,.98,1.,.95))
		glow.glow(at,Vector3.ONE*.091*power,Color(PLASMA,.59))


func scatter(p: Vector3, age: float, seed_value: float) -> void:
	var t := clampf(age,0.,1.)
	var size := sin(PI*sqrt(t))
	if size < .001:
		return
	glow.glow(p,Vector3.ONE*.44*size,Color(PLASMA,.69))
	for i in 11:
		var a := i*TAU_STEP+seed_value
		var d := Vector3(cos(a),.37+sin(a*4.)*.42,sin(a))
		var reach := (.43+sin(a*3.1)*.22)*sqrt(t)
		var v := d*reach
		v.y -= .61*t*t
		glow.streak(p+v,p+v-d*.13*size,.023*size,PLASMA.lerp(WHITE,.29))


func _impact(at: Vector3, hue: Color, age: float, size: float, id: int) -> void:
	var t := clampf(age/HIT_TIME,0.,1.)
	var flare := 1.-smoothstep(.02,.88,t)
	glow.glow(at,Vector3.ONE*.39*size*flare,Color(hue,.92))
	glow.glow(at,Vector3.ONE*.171*size*flare,WHITE)
	for i in 10:
		var a := id*.717+i*TAU_STEP
		var d := Vector3(cos(a),.09+.52*sin(3.*a),sin(a))
		var p := at+d*size*(.28+.13*cos(4.*a))*sqrt(t)
		var length := .15*size*(1.-t)
		glow.streak(p,p-d*length,.028*size*(1.-t),hue.lerp(WHITE,.31))


func pulse(a: Vector3, b: Vector3, age: float, duration: float, hit: bool, id: int) -> void:
	if age < .0 or age >= duration+HIT_TIME:
		return
	var flash := 1.-smoothstep(.008,.091,age)
	var dir := (b-a).normalized()
	glow.glow(a,Vector3.ONE*.179*flash,Color(PLASMA,.91))
	glow.streak(a-dir*.026,a+dir*.239*flash,.058*flash,PLASMA.lerp(WHITE,.66))
	if age >= duration:
		if hit:
			_impact(b,PLASMA,age-duration,.8,id)
	else:
		var head := a.lerp(b,age/duration)
		var tail := a.lerp(b,maxf(.0,(age-.027)/duration))
		glow.streak(head,tail,.064,PLASMA)
		glow.streak(head,head.lerp(tail,.69),.029,WHITE)
		glow.glow(head,Vector3.ONE*.105,Color(.18,.68,1.,.9))
