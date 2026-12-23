extends Node3D
## Grapple in grid coordinates. The claw seats first, the body follows under tension.
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const DURATION := .18
var _line := MeshInstance3D.new()
var _head := Node3D.new()
var _flare := Trails.new()

static func travel(t: float) -> float:
	return smoothstep(.19, .79, t)

static func lift(t: float) -> float:
	return sin(PI * travel(t)) * .34

static func _steel(radius: float, length: float, tip: float, tint: Color) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = tip
	mesh.height = length
	mesh.radial_segments = 8
	var paint := StandardMaterial3D.new()
	paint.albedo_color = tint
	paint.metallic = .6
	paint.roughness = .43
	mesh.material = paint
	return mesh

func setup() -> void:
	_line.mesh = _steel(.018, 1., .018, Color("b5bed0"))
	add_child(_line)
	add_child(_head)
	var tip := MeshInstance3D.new()
	tip.mesh = _steel(.065, .19, .008, Color("efba5b"))
	_head.add_child(tip)
	var barb := _steel(.009, .134, .03, Color("bed6ec"))
	for i in 3:
		var tooth := MeshInstance3D.new()
		tooth.mesh = barb
		var frame := Basis(Vector3.UP, i*TAU/3.)
		tooth.transform = Transform3D(frame * Basis(Vector3.FORWARD, -.68), frame * Vector3(.066, -.084, 0))
		_head.add_child(tooth)
	add_child(_flare)
	_flare.setup(9)

func sample(t: float, socket: Vector3, anchor: Vector3) -> void:
	visible = t > .045 and t < .89
	if not visible:
		return
	var to := socket.lerp(anchor, smoothstep(.045, .19, t) * (1.-smoothstep(.69, .89, t)))
	var span := to - socket
	if span.length_squared() < .00001:
		hide()
		return
	var axis := Basis(Quaternion(Vector3.UP, span.normalized()))
	_line.transform = Transform3D(axis.scaled_local(Vector3(1., span.length(), 1.)), socket.lerp(to, .5))
	_head.transform = Transform3D(axis, to)
	_flare.begin()
	_flare.glow(to, Vector3.ONE*.14, Color(1., .38, .045, .72))
	var age := (t-.19)/.23
	if age >= 0. and age < 1.:
		for i in 8:
			var dir := axis * Vector3(cos(i*2.4), -.66, sin(i*2.4))
			_flare.streak(to+dir*age*.17, to+dir*(.12+.16*age), .024, Color(1., .78, .33, 1.-age))
	_flare.finish()
