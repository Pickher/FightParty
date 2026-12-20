extends "res://scripts/visuals/swarm_effect.gd"
## One visual per native shot. Reuse the shared wet-particle and mist meshes.
## The clock is absolute, so seeking cannot leave a second trail or impact.
const VENOM := Color(.18,.74,.015)
const CORE := Color(.81,1.,.14)
const IVORY := Color(.98,.79,.44)
const TEAL := Color(.13,.78,.65)
static var _needle_mesh: ArrayMesh
var _needle: MeshInstance3D


func setup_shot(kind: String, from: Vector3, to: Vector3, flight_time: float, seed_value: int) -> void:
	position = from
	_goal = to
	_acid = kind == "roach"
	_flight = maxf(.001, flight_time)
	_end = _flight + (.39 if _acid else .198)
	_phase = fposmod(seed_value*GOLDEN, TAU)
	_prepare(28 if _acid else 15, 8 if _acid else 3)
	if not _acid:
		if not _needle_mesh:
			_needle_mesh = _carve()
		_needle = MeshInstance3D.new()
		_needle.mesh = _needle_mesh
		_needle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_needle)


# A ridged spine with swept barbs and a coloured root. Its tip is at +X.
static func _carve() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sections := [Vector2(-.19,.004),Vector2(-.136,.014),Vector2(-.093,.031),
			Vector2(-.036,.019),Vector2(.024,.029),Vector2(.142,.009),Vector2(.19,.0005)]
	var paint := [TEAL,Color("287380"),Color("ca8b58"),Color("753858"),IVORY,Color("fffad2")]
	for i in sections.size()-1:
		for j in 8:
			var a := TAU*j/8.
			var b := TAU*(j+1)/8.
			var edge := Vector3(0,cos(a),sin(a))
			var next := Vector3(0,cos(b),sin(b))
			var q: Vector2 = sections[i]
			var r: Vector2 = sections[i+1]
			var start := Vector3.RIGHT*q.x
			var finish := Vector3.RIGHT*r.x
			var u := start+edge*q.y
			var v := start+next*q.y
			var s := finish+edge*r.y
			var t := finish+next*r.y
			var shade: Color = paint[i]
			tool.set_color(shade.darkened(.17*(j%2)))
			for point in [u,s,v,v,s,t]:
				tool.add_vertex(point)
	for j in 3:
		var a := TAU*j/3.
		var radial := Vector3(0,cos(a),sin(a))
		var tangent := Vector3.RIGHT.cross(radial)
		var tip := Vector3(-.169,0,0)+radial*.061
		var root := Vector3(-.074,0,0)+radial*.018
		var front := Vector3(.054,0,0)+radial*.019
		for sign_value in [-1.,1.]:
			tool.set_color(IVORY if sign_value > 0 else Color("b66d57"))
			for point in [tip,root+tangent*.013*sign_value,front]:
				tool.add_vertex(point)
	tool.generate_normals()
	var mesh := tool.commit()
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.surface_set_material(0,material)
	return mesh


func sample(age: float, goal: Vector3 = Vector3.INF, confirmed: bool = true) -> void:
	if goal.is_finite():
		_goal = goal
	visible = age >= 0. and age < _end and (confirmed or age < _flight)
	if not visible:
		return
	if _needle:
		_needle.visible = age < _flight
	if age < _flight:
		_in_flight(age)
	else:
		_contact((age-_flight)/(_end-_flight))


func _in_flight(age: float) -> void:
	var t := age/_flight
	var delta := _goal-position
	var arc := minf(delta.length()*.068,.205) if _acid else .018
	var center := delta*t+Vector3.UP*4.*arc*t*(1.-t)
	var velocity := delta+Vector3.UP*4.*arc*(1.-2.*t)
	# The battlefield separates its air and ground layers by 100 pixels.
	# Limit visual pitch so a rising spine is legible from directly above.
	if not _acid:
		var slope := .85*Vector2(delta.x,delta.z).length()
		velocity.y = clampf(velocity.y,-slope,slope)
	velocity = velocity.normalized()
	if velocity.is_zero_approx():
		velocity = Vector3.RIGHT
	var facing := Basis(Quaternion(Vector3.RIGHT,velocity))*Basis(Vector3.RIGHT,_phase+age*29.)
	var width := minf(1.,.46+age*36.)
	var count := 0
	if _acid:
		_put(_beads,0,center,Vector3(.144,.078,.079)*width,VENOM,facing)
		for i in 5:
			var a := GOLDEN*i
			var at := center+facing*Vector3(.061*cos(3.*a),.048*cos(a),.043*sin(a))*width
			_put(_beads,i+1,at,Vector3(.072,.039,.032)*width,VENOM.lerp(CORE,.31+.15*sin(a)),facing)
		count = 6
	else:
		_needle.transform = Transform3D(facing.scaled_local(Vector3.ONE*width),center)
	# Droplets separate from the acid stream. Only a few tiny motes
	# trace the path of the much faster-looking, nearly straight spine.
	for i in (13 if _acid else 6):
		var f := (i+1.)/(14. if _acid else 7.)
		var past := t-f*minf(.46,.046/_flight)
		if past < 0.:
			break
		var a := _phase+i*GOLDEN
		var p := delta*past+Vector3.UP*4.*arc*past*(1.-past)
		var r := (.046 if _acid else .018)*(1.-f)*width
		var tint := VENOM.lerp(CORE,.6*f) if _acid else TEAL
		if _acid:
			p += facing*Vector3(0.,cos(a),sin(a))*f*.077
		_put(_beads,count,p,Vector3(1.8+.46*sin(a),1.,1.)*r,tint,facing)
		count += 1
	_beads.visible_instance_count = count
	var glow := Color(.48,1.,.032,.49) if _acid else Color(.25,.88,.72,.46)
	_put(_mist,0,center-velocity*.061,Vector3.ONE*(.329 if _acid else .21)*width,glow)
	_mist.visible_instance_count = 1


func _contact(t: float) -> void:
	var center := _goal-position
	var normal := -center.normalized()
	var n := 0
	for i in _beads.instance_count:
		var a := _phase+i*GOLDEN
		var u := t/(.80+.20*sin(5.61*a))
		if u >= 1.:
			continue
		var dir := (Vector3(cos(a),.35+.75*sin(4.13*a),sin(a))+normal*.62).normalized()
		var radius := (.267 if _acid else .209)*(.88+.47*sin(a*5.3))
		var p := center+dir*radius*(1.-exp(-4.5*u))
		p.y -= (.394 if _acid else .098)*u*u
		p.y = maxf(.012-position.y,p.y)
		var w := (.031 if _acid else .013)*(1.-u)*(.76+.26*sin(7.2*a))
		var tint := VENOM.lerp(CORE,.8*(1.-u)) if _acid else IVORY.lerp(TEAL,i%2)
		var stretch := (1.7 if _acid else 3.9)+1.76*(1.-u)
		_put(_beads,n,p,Vector3(w*stretch,w,w),tint,Basis(Quaternion(Vector3.RIGHT,dir)))
		n += 1
	_beads.visible_instance_count = n
	for i in _mist.instance_count:
		var a := _phase+i*GOLDEN
		var p := center+Vector3(cos(a),.9+sin(a*4.6),sin(a))*t*.177
		var tint := Color(.53,1.,.091) if _acid else Color(1.,.83,.42)
		var opacity := (.72 if i==0 else .26)*(1.-smoothstep(.0,.86,t))
		_put(_mist,i,p,Vector3.ONE*(.23+.24*t),Color(tint,opacity))
	_mist.visible_instance_count = _mist.instance_count
