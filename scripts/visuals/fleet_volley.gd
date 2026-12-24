extends "res://scripts/visuals/ground_trails.gd"
## Two shared draw calls for plasma, projectiles, wakes and contact flashes.
const Wave = preload("res://scripts/visuals/fleet_wavefront.gdshader")
const BEAM_TIME := .206
const HIT_TIME := .268
const MAX_PARTS := 32
var _ribbons: MultiMesh
var _count := 0

func setup(capacity: int) -> void:
	super(capacity)
	var batch := MultiMeshInstance3D.new()
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = Wave
	mesh.material = mat
	_ribbons = MultiMesh.new()
	_ribbons.transform_format = MultiMesh.TRANSFORM_3D
	_ribbons.use_custom_data = true
	_ribbons.mesh = mesh
	_ribbons.instance_count = 2*ceili(float(capacity)/MAX_PARTS)
	_ribbons.visible_instance_count = 0
	batch.multimesh = _ribbons

func begin() -> void:
	super()
	_count = 0

func finish() -> void:
	super()
	_ribbons.visible_instance_count = _count

func _band(center: Vector3, axis: Vector3, width: float, kind: int, t: float, phase: float) -> void:
	var span := axis.length()
	if span < .001:
		return
	var frame := Basis(Quaternion(Vector3.RIGHT,axis/span)).scaled_local(Vector3(span,width,width))
	_ribbons.set_instance_transform(_count,Transform3D(frame,center))
	_ribbons.set_instance_custom_data(_count,Color(kind,t,phase,span))
	_count += 1

func _contact(at: Vector3, t: float, phase: float, gold: bool) -> void:
	var size := 1.39 if gold else 1.12
	var hue := Color(1.,.47,.058) if gold else Color(.09,.59,1.)
	var power := 1.-smoothstep(.08,1.,t)
	_band(at,Vector3.RIGHT*size,size,3 if gold else 2,t,phase)
	glow(at,Vector3.ONE*(.56+.4*t),Color(hue,.79*power))
	glow(at,Vector3.ONE*.265,Color(1.,.98,.93,power))
	for k in 10:
		var a := phase+k*2.4
		var v := Vector3(cos(a),.74+sin(k*3.7)*.58,sin(a))*(.29+.051*k)
		var p := at+v*sqrt(t)-Vector3.UP*.29*t*t
		streak(p-v*.22,p,.024+.008*cos(a),Color(hue.lightened(.44),power))

func beam(origin: Vector3, goal: Vector3, age: float) -> void:
	if age < 0. or age >= BEAM_TIME:
		return
	var t := age/BEAM_TIME
	var phase := fposmod(goal.x*3.+goal.z,TAU)
	_band((origin+goal)*.5,goal-origin,.99,0,t,phase)
	_contact(goal,t,phase,false)

static func _arc(origin: Vector3, goal: Vector3, bend: Vector3, t: float) -> Vector3:
	return origin.lerp(goal,t)+bend*(4.*t*(1.-t))

func _lance(origin: Vector3, goal: Vector3, u: float, seed_id: int, outward: Vector3) -> void:
	var side := Vector3.UP.cross(goal-origin).normalized()
	var phase := fposmod(seed_id*2.4,TAU)
	var bow := side.dot(outward)
	var length := origin.distance_to(goal)
	var bend := side*clampf(bow*1.18+.29*sin(phase),-1.39,1.39)+Vector3.UP*(.78+.19*cos(phase))
	bend *= smoothstep(0.,2.8,length)
	var t := u*(.59+.41*u)
	var p := _arc(origin,goal,bend,t)
	var dir := (goal-origin+bend*(4.-8.*t)).normalized()
	var w := .73+.25*sin(PI*t)
	_band(p-dir*.15*w,dir*1.49*w,1.08*w,1,u,phase)
	glow(p,Vector3.ONE*.42,Color(1.,.46,.05,.79))
	glow(p,Vector3.ONE*.14,Color(1.,.98,.8))
	var from := p
	var tail := minf(t,2.23/maxf(.1,length))
	for i in range(1,9):
		var s := i/8.
		var to := _arc(origin,goal,bend,t-tail*s)
		streak(from,to,.093*(1.-.78*s),Color(1.,.38,.02,1.-s))
		streak(from,to,.215*(1.-.78*s),Color(1.,.13,.024,.35*(1.-s)))
		var offset := side*(sin(s*10.+phase+u*6.)*.175*s)
		glow(to+offset,Vector3.ONE*.044,Color(1.,.86,.34,1.-s))
		from = to

func bolt(origin: Vector3, goal: Vector3, age: float, duration: float, acid: bool,
		seed_id: int, outward := Vector3.ZERO) -> void:
	if age < 0. or age >= duration+HIT_TIME:
		return
	if not acid:
		if age >= duration:
			_contact(goal,(age-duration)/HIT_TIME,seed_id*2.4,true)
		else:
			_lance(origin,goal,age/duration,seed_id,outward)
		return
	const SIZE := .073
	const TINT := Color(.37,.97,.044)
	const CORE := Color(.86,1.,.49)
	if age >= duration:
		var t := (age-duration)/.18
		if t >= 1.:
			return
		var power := 1.-smoothstep(.08,1.,t)
		glow(goal, Vector3.ONE*SIZE*(2.9+2.6*t), Color(TINT,power*.75))
		glow(goal, Vector3.ONE*SIZE*1.75, Color(CORE,power))
		for k in 7:
			var a := seed_id*1.54 + k*2.4
			var v := Vector3(cos(a),.7+.56*sin(k*3.7),sin(a))*(1.7+k*.44)*SIZE
			var p := goal+v*sqrt(t)
			streak(p-v*.12,p,SIZE*.42, Color(CORE,power))
		return
	var progress := age/duration
	var at := origin.lerp(goal,progress)
	var axis := origin.direction_to(goal)
	var reach := minf(origin.distance_to(at),SIZE*4.6)
	at.y += .54*progress*(1.-progress)
	for j in 3:
		var drop := at-axis*(reach*(.42+.28*j))
		drop.y += .022*sin(j*3.+progress*6.)
		glow(drop, Vector3.ONE*SIZE*(.52-.11*j), Color(TINT,.88))
	glow(at, Vector3.ONE*SIZE*2.34, Color(TINT,.57))
	glow(at, Vector3.ONE*SIZE, CORE)
	glow(at+axis*SIZE*.22, Vector3.ONE*SIZE*.6, Color.WHITE)
