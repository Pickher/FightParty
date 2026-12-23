extends Node3D
## The lock beam and the launched projectile can have separate lifetimes.
## Inputs are absolute grid coordinates, with ground in the XZ plane.
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const DEATH_TIME := .74
# Fractions of the native flight time. Tracking or an unusually close target
# must never delay the impact or make the rocket lean inside the launch tube.
const PITCH := .31
const BOOST := .45
const TURN := BOOST - PITCH
const INITIAL_SPEED := .60
const LEAD := INITIAL_SPEED * TURN * .5
const GOLDEN := 2.399963
const RED := Color(1.,.013,.006)
const EMBER := Color(1.,.204,.021)
const HEAT := Color(1.,.84,.44)

static var _line: CylinderMesh
static var _missile: ArrayMesh
var _glow := Trails.new()
var _solid := MeshInstance3D.new()
var _seed := 0.


func setup(id: int = 0) -> void:
	if _solid.get_parent():
		return
	_seed = fposmod(id*GOLDEN, TAU)
	add_child(_glow)
	_glow.setup(86)
	_solid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_solid)
	if not _line:
		_line = CylinderMesh.new()
		_line.top_radius = 1.
		_line.bottom_radius = 1.
		_line.height = 1.
		_line.radial_segments = 8
		var red := StandardMaterial3D.new()
		red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		red.albedo_color = RED
		_line.material = red
		_missile = _build_missile()


static func _build_missile() -> ArrayMesh:
	# Axial profile, from the exhaust cone up to the red nose.
	var profile := [Vector2(.054,-.19),Vector2(.042,-.134),Vector2(.069,-.126),
			Vector2(.069,-.089),Vector2(.065,-.085),Vector2(.065,.072),
			Vector2(.066,.076),Vector2(.066,.118),Vector2(.045,.169),Vector2(.001,.227)]
	var colors := [Color.SLATE_GRAY,Color.BLACK,RED,Color.BLACK,Color.WHITE,
			Color.BLACK,Color.GOLD,RED,RED]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in profile.size()-1:
		surface.set_color(colors[i])
		for j in 10:
			for v in [0,1,2,1,3,2]:
				var p: Vector2 = profile[i+(v & 1)]
				var a: float = TAU*(j+(v >> 1))/10.
				surface.add_vertex(Vector3(p.x*cos(a),p.y,p.x*sin(a)))
	var alloy := StandardMaterial3D.new()
	alloy.vertex_color_use_as_albedo = true
	alloy.roughness = .39
	alloy.metallic = .35
	alloy.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.set_material(alloy)
	surface.generate_normals()
	return surface.commit()


func aim(a: Vector3, b: Vector3, phase: float, minimum: float = .009) -> void:
	var t := clampf(phase,0.,1.)
	var span := b-a
	visible = span.length_squared() > .000001
	if not visible:
		return
	var radius := maxf(.009,minimum)
	var axis := Basis(Quaternion(Vector3.UP,span.normalized()))
	_solid.mesh = _line
	_solid.visible = true
	_solid.transform = Transform3D(axis.scaled_local(Vector3(radius,span.length(),radius)),(a+b)*.5)
	_glow.begin()
	_glow.streak(a,b,5.*radius,Color(RED,.41+.23*t))
	_glow.streak(a,b,1.35*radius,Color(1.,.15,.085,.76))
	_glow.glow(a,Vector3.ONE*(.11+.08*t),RED)
	_glow.glow(b,Vector3.ONE*(.24+.1*t),Color(RED,.88))
	_glow.glow(b,Vector3.ONE*(.074+.047*t),Color(1.,.74,.61))
	# Four illuminated brackets close on the chosen target during lock.
	var r := lerpf(.258,.094,smoothstep(.0,.94,t))
	for i in 4:
		var d := Vector3.RIGHT.rotated(Vector3.UP,TAU*i*.25+.66*t)
		_glow.streak(b+d*r,b+d*(r+.078),radius*2.5,RED)
	_glow.finish()


static func _elbow(origin: Vector3, goal: Vector3) -> Vector3:
	# Air units are on a different render plane. Only the ground distance
	# should set the height at which the missile clears the hatch.
	var range_xz := (goal - origin).slide(Vector3.UP).length()
	return origin + Vector3.UP * minf(1.10, .46 + .21 * range_xz)


func _flight(origin: Vector3, goal: Vector3, t: float) -> void:
	var elbow := _elbow(origin, goal)
	var leg := goal - elbow
	# Round the corner with a short quadratic curve. Its tangents match
	# the vertical ejection at entry and the powered straight run at exit.
	var lift := (elbow.y - origin.y) / (1. + .375 * TURN / PITCH)
	var center: Vector3
	var axis := Vector3.UP
	if t < PITCH:
		var u := t / PITCH
		center = origin + Vector3.UP * lift * u * (1.25 - .25 * u)
	elif t < BOOST:
		var u := (t - PITCH) / TURN
		var rise := elbow - (origin + Vector3.UP * lift)
		center = elbow - rise * (1.-u) * (1.-u) + leg * LEAD * u * u
		axis = rise.lerp(leg * LEAD, u).normalized()
	else:
		var u := (t - BOOST) / (1. - BOOST)
		var advance := INITIAL_SPEED * (1. - BOOST) * u
		center = elbow + leg * (LEAD + advance * (1.-u) + (1.-LEAD) * u * u)
		axis = leg.normalized()
	if axis.is_zero_approx():
		axis = Vector3.UP
	_solid.mesh = _missile
	_solid.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis)), center)
	var nozzle := center - axis * .175
	# Keep the ejection plume vertical and leave a brief flash at motor ignition.
	var kick := 1. - smoothstep(.16, .56, t)
	_glow.glow(origin, Vector3(.24,.36,.24), Color(HEAT, kick))
	_glow.streak(origin, origin.lerp(elbow, minf(.8, t * 2.6)), .102, Color(EMBER, kick))
	var ignition := smoothstep(PITCH, BOOST, t) * (1. - smoothstep(BOOST, .72, t))
	_glow.glow(elbow, Vector3.ONE * .33, Color(EMBER, ignition))
	_glow.glow(elbow, Vector3.ONE * .16, Color(HEAT, ignition))
	var thrust := smoothstep(PITCH, .55, t)
	_glow.glow(nozzle, Vector3.ONE * (.12 + .14 * thrust), EMBER)
	_glow.streak(nozzle, nozzle - axis * (.15 + .43 * thrust), .084, HEAT)
	if t >= BOOST:
		# A tapered jet grows behind the accelerating projectile. Stop at the
		# turn so even a very short launch cannot draw through the mine.
		var tail := elbow - nozzle
		if tail.dot(axis) < 0.:
			var jet := tail.limit_length(.45 + 1.26 * smoothstep(BOOST, 1., t))
			_glow.streak(nozzle, nozzle + jet, .134, Color(EMBER, .84))
			_glow.streak(nozzle, nozzle + jet * .84, .048, Color(HEAT, .94))


func _blast(hit: Vector3, t: float, radius: float) -> void:
	var r := maxf(.04,radius)
	var bloom := (.58+.42*smoothstep(0.,.023,t))*(1.-smoothstep(.052,.292,t))
	_glow.glow(hit,Vector3.ONE*r*.98*bloom,EMBER)
	_glow.glow(hit,Vector3.ONE*r*.61*bloom,HEAT)
	var wave := 1.-pow(1.-clampf(t/.241,0.,1.),2.)
	var rim := hit + Vector3.UP*.03
	for i in 24:
		var dir := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/24.)
		var a := rim+dir*r*wave
		var b := rim+dir.rotated(Vector3.UP,TAU/24.)*r*wave
		_glow.streak(a,b,.054*r,Color(EMBER,.87*(1.-smoothstep(.12,.315,t))))
	for i in 29:
		var a := _seed+GOLDEN*i
		var k := .5+.5*sin(a*5.1)
		var u := clampf(t/(.41+.31*k),0.,1.)
		var dir := Vector3(cos(a),.37+.66*cos(7.*a),sin(a)).normalized()
		var p := hit + dir*r*(.48+.61*k)*(1.-exp(-4.*u))-Vector3.UP*.49*r*u*u
		if p.y < 0. or u >= 1.:
			continue
		_glow.streak(p-dir*r*.192*(1.-u),p,r*.022*(1.-u),HEAT)
		_glow.glow(p,Vector3.ONE*r*.092*(1.-u),Color(EMBER,.8))


func sample(age: float, origin: Vector3, goal: Vector3, progress: float,
		hit_age: float = INF, radius: float = 1.75) -> void:
	var hit := is_finite(hit_age) and hit_age >= 0.
	visible = hit_age < DEATH_TIME if hit else age >= 0.
	if not visible:
		return
	_glow.begin()
	_solid.visible = not hit
	if hit:
		# Carry the last streak into the first flash, even on a low-frame-rate
		# display where the final dash can fit entirely between two frames.
		if hit_age < .048:
			var back := (_elbow(origin, goal) - goal).limit_length(1.58)
			var fade := 1. - smoothstep(0., .048, hit_age)
			_glow.streak(goal, goal + back, .116, Color(EMBER, fade))
			_glow.streak(goal, goal + back, .05, Color(HEAT, fade))
		_blast(goal,hit_age,radius)
	else:
		_flight(origin,goal,clampf(progress,0.,1.))
	_glow.finish()
