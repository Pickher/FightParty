extends Node3D
## Four-point rigid sling. Inherit the closed bay's transform, in metres.
## The timeline owns the vehicle's height so the tracks stay grounded until lock.
const MODEL := preload("res://assets/models/expedition_breaker/expedition_breaker.glb")
const VEHICLE_Y := -3.08
const VEHICLE_Z := -.28
const SOCKET_HEIGHT := 1.37
const SOCKET_X := 1.46
const GRIP_X := 1.77
const RAM_Y := -.25
const STATIONS := [-1.12, .78]
const STEEL := Color("485566")
const GRAPHITE := Color("1a2330")
const IVORY := Color("dfcbaa")
const SILVER := Color("9eafba")
const SAFETY := Color("ffad30")
const READY := Color("42ddfb")
var vehicle: Node3D
var _clamps: Array[Node3D] = []
var _rails: Array[Node3D] = []
var _locks: Array[Node3D] = []
var _paint := ShaderMaterial.new()
var _mesh: SurfaceTool

func setup() -> void:
	vehicle = MODEL.instantiate()
	add_child(vehicle)
	vehicle.position = Vector3(0,VEHICLE_Y,VEHICLE_Z)
	_paint.shader = Shader.new()
	_paint.shader.code = """
shader_type spatial;
uniform float scorch = 0.;
void fragment() {
	ALBEDO = COLOR.rgb*mix(vec3(1.),vec3(.24,.17,.14),scorch);
	EMISSION = COLOR.rgb * UV.x*(1.-scorch);
	METALLIC = 0.39;
	ROUGHNESS = 0.46;
}"""
	_bridge()
	_receivers()
	# Each opposing pair rides in a transverse channel on the bridge.
	for side in [-1.,1.]:
		var carrier := Node3D.new()
		add_child(carrier)
		_clamps.append(carrier)
		_guides(carrier,side)
		_jaws(carrier,side)
	sample(1.,1.)

func sample(extension: float, lock: float) -> void:
	var stroke := clampf(extension,0.,1.)
	var grip := clampf(lock,0.,1.)
	var socket := lerpf(-.65,VEHICLE_Y+SOCKET_HEIGHT,stroke)
	for i in _clamps.size():
		_clamps[i].position.x = (1. if i==1 else -1.)*lerpf(2.14,GRIP_X,grip)
		_rails[i].scale.y = RAM_Y-socket
		_locks[i].position.y = socket
		_locks[i].get_child(0).visible = grip>.97

## held is the chassis in beam space, frozen at the instant each arm
## releases. Both jaws on a side share a wrist axis along the vehicle.
func sample_arm(i: int, held: Transform3D, age: float) -> void:
	var s := -1. if i==0 else 1.
	var wrist := held*Vector3(s*GRIP_X,SOCKET_HEIGHT,0.)
	wrist.z = 0.
	var angle := atan2(held.basis.x.y,held.basis.x.x)
	# Let the guide slide in its channel under the one-sided load.
	var slide := lerpf(s*GRIP_X,wrist.x,.30)
	if age>0.:
		# Clear the pins along the *current* vehicle normal first. Only
		# then does the unloaded hydraulic ram recoil towards the beam.
		var kick := smoothstep(0.,.09,age)
		var pull := smoothstep(.065,.34,age)
		var settle := smoothstep(.31,.56,age)
		slide = lerpf(slide,s*(2.05-.36*settle),kick)
		wrist += held.basis.x*(s*.38*kick)
		wrist = wrist.lerp(Vector3(slide+s*(.32-.25*settle),-.74-.08*settle,0.),pull)
		angle = lerpf(angle,s*(.46-.32*settle),pull)
	_clamps[i].position.x = slide
	wrist.x -= slide
	var span := wrist-Vector3.UP*RAM_Y
	var turn := Basis(Vector3.BACK,atan2(span.x,-span.y))
	_rails[i].basis = turn*Basis.from_scale(Vector3(1.,span.length(),1.))
	_locks[i].transform = Transform3D(Basis(Vector3.BACK,angle),wrist)
	_locks[i].get_child(0).visible = age<0.

func add_belly_armor() -> void:
	# The rollover exposes the unarmoured underside between the treads.
	# Recess the fasteners above the ground line of the original tracks.
	_begin()
	_plate(Vector3(0.,.355,0.),Vector3(1.15,.126,2.98),GRAPHITE)
	for z in [-1.10,-.34,.42,1.18]:
		_plate(Vector3(0.,.29,z),Vector3(.92,.089,.69),STEEL)
		for x in [-.38,.38]:
			_plate(Vector3(x,.23,z),Vector3(.068,.044,.069),SILVER,.018)
	for x in [-.53,.53]:
		_plate(Vector3(x,.24,0.),Vector3(.08,.16,3.08),SILVER)
	for i in 5:
		_plate(Vector3(0.,.235,-.54+.097*i),Vector3(.54,.048,.054),GRAPHITE)
	_end(vehicle)

func scorch(heat: float) -> void:
	_paint.set_shader_parameter("scorch",heat)

# Chamfered plates are baked once into one mesh per moving part.
func _begin() -> void:
	_mesh = SurfaceTool.new()
	_mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	_mesh.set_material(_paint)

func _end(parent: Node3D) -> void:
	var part := MeshInstance3D.new()
	part.mesh = _mesh.commit()
	parent.add_child(part)
	_mesh = null

func _tri(a: Vector3,b: Vector3,c: Vector3) -> void:
	_mesh.set_normal((b-a).cross(c-a).normalized())
	_mesh.add_vertex(a)
	_mesh.add_vertex(c)
	_mesh.add_vertex(b)

func _plate(center: Vector3, size: Vector3, paint: Color, corner := .032, turn := 0.) -> void:
	var x := size.x*.5
	var y := size.y*.5
	var d := minf(corner,minf(x,y)*.82)
	var edge := [Vector3(-x+d,-y,0),Vector3(x-d,-y,0),Vector3(x,-y+d,0),Vector3(x,y-d,0),
		Vector3(x-d,y,0),Vector3(-x+d,y,0),Vector3(-x,y-d,0),Vector3(-x,-y+d,0)]
	var axis := Basis(Vector3.BACK,turn)
	var cap := Vector3.BACK*size.z*.5
	_mesh.set_color(paint)
	_mesh.set_uv(Vector2(1.1 if paint==READY or paint==SAFETY else 0.,0.))
	for i in 8:
		var a: Vector3 = center+axis*edge[i]
		var b: Vector3 = center+axis*edge[(i+1)%8]
		_tri(center+cap,a+cap,b+cap)
		_tri(center-cap,b-cap,a-cap)
		_tri(a-cap,b-cap,b+cap)
		_tri(a-cap,b+cap,a+cap)

func _bridge() -> void:
	_begin()
	for station in STATIONS:
		var z: float = station+VEHICLE_Z
		# The forward section of the aircraft's belly slopes up towards the nose.
		var rise := .57 if station>0. else .12
		_plate(Vector3(0,rise*.5-.06,z),Vector3(1.03,rise+.18,.47),GRAPHITE,.09)
		if station>0.:
			_plate(Vector3(0,.19,z),Vector3(1.085,.25,.36),STEEL,.08)
			_plate(Vector3(0,.14,z),Vector3(1.115,.043,.26),IVORY)
		_plate(Vector3(0,-.09,z),Vector3(1.52,.24,.54),STEEL,.08)
		_plate(Vector3(0,-.23,z),Vector3(3.48,.21,.32),GRAPHITE,.07)
		_plate(Vector3(0,-.205,z),Vector3(3.07,.125,.356),IVORY)
		for s in [-1.,1.]:
			_plate(Vector3(.65*s,-.164,z),Vector3(.16,.35,.364),STEEL,.024,-s*.38)
			_plate(Vector3(1.43*s,-.305,z),Vector3(.25,.14,.41),STEEL)
			_plate(Vector3(1.43*s,-.305,z),Vector3(.143,.047,.42),SAFETY)
	for s in [-1.,1.]:
		_plate(Vector3(.46*s,-.09,-.45),Vector3(.20,.22,2.08),STEEL)
	_end(self)

func _receivers() -> void:
	_begin()
	for z in STATIONS:
		for side in [-1.,1.]:
			# Bolt the receiver to the flank above the tread, below the launch tube.
			_plate(Vector3(side*1.282,SOCKET_HEIGHT,z),Vector3(.34,.262,.35),GRAPHITE,.053)
			_plate(Vector3(side*1.41,SOCKET_HEIGHT,z),Vector3(.10,.216,.29),SILVER)
			_plate(Vector3(side*1.45,SOCKET_HEIGHT,z),Vector3(.04,.152,.18),STEEL)
	_end(vehicle)

func _guides(carrier: Node3D, s: float) -> void:
	_begin()
	for station in STATIONS:
		var z: float = station+VEHICLE_Z
		_plate(Vector3(-s*.305,-.217,z),Vector3(.75,.127,.231),SILVER)
		_plate(Vector3(0,-.253,z),Vector3(.34,.29,.406),STEEL,.07)
		_plate(Vector3(0,-.23,z),Vector3(.365,.117,.287),IVORY)
		_plate(Vector3(0,-.253,z),Vector3(.181,.181,.432),GRAPHITE,.062)
		_plate(Vector3(0,-.253,z),Vector3(.103,.103,.441),SILVER,.034)
		_plate(Vector3(0,-.423,z),Vector3(.257,.273,.324),GRAPHITE,.047)
		_plate(Vector3(0,-.494,z),Vector3(.283,.105,.348),IVORY)
	_end(carrier)
	var ram := Node3D.new()
	ram.position.y = RAM_Y
	carrier.add_child(ram)
	_rails.append(ram)
	_begin()
	for station in STATIONS:
		var z: float = station+VEHICLE_Z
		_plate(Vector3(0,-.5,z),Vector3(.132,1.,.234),GRAPHITE)
		for dz in [-.095,.095]:
			_plate(Vector3(s*.048,-.5,z+dz),Vector3(.089,.96,.082),SILVER)
		_plate(Vector3(s*.069,-.5,z),Vector3(.033,.93,.065),STEEL)
		_plate(Vector3(0,-.345,z),Vector3(.198,.374,.293),STEEL)
		_plate(Vector3(0,-.497,z),Vector3(.217,.058,.308),GRAPHITE)
	_end(ram)

func _jaws(carrier: Node3D, s: float) -> void:
	var jaw := Node3D.new()
	carrier.add_child(jaw)
	_locks.append(jaw)
	_begin()
	for station in STATIONS:
		_plate(Vector3(.148*s,.023,station+VEHICLE_Z),Vector3(.019,.064,.202),READY)
	_end(jaw)
	_begin()
	for station in STATIONS:
		var z: float = station+VEHICLE_Z
		_plate(Vector3(0,.122,z),Vector3(.222,.439,.303),STEEL,.061)
		_plate(Vector3(-s*.15,0,z),Vector3(.435,.203,.246),GRAPHITE)
		_plate(Vector3(0,.036,z),Vector3(.285,.332,.357),IVORY,.064)
		_plate(Vector3(s*.13,.023,z),Vector3(.029,.091,.226),GRAPHITE)
		_plate(Vector3(0,.034,z),Vector3(.172,.182,.366),STEEL,.054)
		_plate(Vector3(0,.034,z),Vector3(.115,.115,.374),GRAPHITE,.037)
		_plate(Vector3(0,.034,z),Vector3(.074,.074,.38),SILVER,.026)
		_plate(Vector3(0,.237,z),Vector3(.251,.064,.336),SAFETY)
		for sign_y in [-1.,1.]:
			_plate(Vector3(-s*.18,sign_y*.141,z),Vector3(.33,.056,.29),STEEL)
	_end(jaw)
