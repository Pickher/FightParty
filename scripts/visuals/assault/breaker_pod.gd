extends Node3D
## A sealed cassette of twenty small missiles, fired one cell at a time.
## +Z is forward. The first pod is the crew's left (+X in model space).
const CENTER := Vector3(1.046,2.066,0.)
const COLS := 4
const ROWS := 5
const CELLS := COLS*ROWS
const TIP := .158
const TAIL := .147
const STEEL := Color("697581")
const DEEP := Color("1b212a")
const BLACK := Color("0b1017")
const SILVER := Color("acb4b6")
const BRONZE := Color("b95a21")
const AMBER := Color("ea8239")
const IVORY := Color("eee9d3")
const HOT := Color("ff5930")
const READY := Color("23e73c")
const WAIT := Color("fa2317")
const STEP := .131
const COUNT := 5
var side := 1.
var open := 1.
var loaded := true
var rounds := 0
var lamp: MeshInstance3D
var caps := MultiMesh.new()
var panels := MultiMesh.new()
static var _armour: ArrayMesh
static var _nose: ArrayMesh
static var _cover: ArrayMesh
static var _indicators: ArrayMesh
static var _metal: StandardMaterial3D
static var _signals: Array[StandardMaterial3D] = []
static var _tool: SurfaceTool

func setup(sign_x: float) -> void:
	side = sign_x
	position = CENTER
	position.x *= side
	if not _armour: _make_parts()
	var frame := MeshInstance3D.new()
	frame.mesh = _armour
	add_child(frame)
	lamp = MeshInstance3D.new()
	lamp.mesh = _indicators
	lamp.scale.x = side
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lamp)
	_batch(panels,_cover,COUNT)
	_batch(caps,_nose,CELLS)
	# Store in reverse firing order. Shrinking the visible prefix empties
	# the correct tube without updating twenty transforms every frame.
	for i in CELLS:
		caps.set_instance_transform(CELLS-1-i,Transform3D(Basis.IDENTITY,bore(i)))

func _batch(group: MultiMesh, mesh: Mesh, count: int) -> void:
	group.transform_format = MultiMesh.TRANSFORM_3D
	group.instance_count = count
	group.mesh = mesh
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = group
	add_child(batch)

static func _port(index: int) -> Vector3:
	var row := floori(float(index)/COLS)
	var column := index%COLS
	if row%2==1: column = COLS-1-column
	return Vector3((column-1.5)*.132,(2-row)*.108,0.)

func bore(index: int) -> Vector3:
	return socket(index,side)

static func socket(index: int, sign_x: float) -> Vector3:
	var port := _port(index%CELLS)
	return Vector3(port.x*sign_x,port.y,.135)

## Age in seconds from the start of this bank's salvo. A negative age is idle.
func sample(age: float, interval: float, shots: int, reload_time: float) -> void:
	var end := interval*shots
	var rearmed := end+reload_time
	rounds = clampi(floori((age+.000001)/interval),0,shots)
	loaded = age<end or age>=rearmed
	lamp.material_override = _signals[1 if loaded else 0]
	open = 1.-smoothstep(end+.042,end+.246,age)+smoothstep(rearmed-.215,rearmed,age)
	# Armoured slats follow the quarter-round guide onto the top of the pod.
	for i in COUNT:
		var arc := (.5+i)*STEP+open*.875
		var angle := clampf((arc-.622)/.123,0.,PI*.5)
		var y := -.328+minf(arc,.622)+.123*sin(angle)
		var z := .189-.123*(1.-cos(angle))-maxf(0.,arc-.622-PI*.5*.123)
		panels.set_instance_transform(i,Transform3D(Basis(Vector3.RIGHT,-angle),Vector3(0,y,z)))
	# The replacement cassette seats behind the closed shutter.
	caps.visible_instance_count = CELLS if age>=rearmed-.23 else maxi(0,CELLS-rounds)

static func _make_parts() -> void:
	_metal = StandardMaterial3D.new()
	_metal.vertex_color_use_as_albedo = true
	_metal.metallic = .35
	_metal.roughness = .46
	for color in [WAIT,READY]:
		var light := StandardMaterial3D.new()
		light.albedo_color = color
		light.emission_enabled = true
		light.emission = color
		light.emission_energy_multiplier = 1.27
		_signals.append(light)
	_begin()
	_plate(Vector3(0,0,.006),Vector3(.707,.691,.137),.109,DEEP)
	_plate(Vector3(0,0,.047),Vector3(.625,.621,.089),.083,STEEL)
	_plate(Vector3(0,0,.072),Vector3(.582,.577,.063),.068,BLACK)
	for x in [-.132,0.,.132]:
		_plate(Vector3(x,0.,.107),Vector3(.009,.52,.012),.002,BRONZE)
	for i in CELLS:
		var c := _port(i)
		_tube(c,.053,.052,.101,.115,STEEL)
		_tube(c,.052,.044,.115,.118,SILVER)
		_tube(c,.044,.043,.118,.104,DEEP)
	for s in [-1.,1.]:
		_plate(Vector3(.329*s,.013,.105),Vector3(.073,.53,.153),.022,BRONZE)
		_plate(Vector3(.321*s,.315,.051),Vector3(.089,.118,.201),.027,STEEL)
		_plate(Vector3(.322*s,.314,.156),Vector3(.054,.061,.019),.022,SILVER)
	_plate(Vector3(0,-.32,.087),Vector3(.401,.052,.084),.014,AMBER)
	for s in [-1.,1.]:
		_plate(Vector3(s*.292,.34,-.4),Vector3(.04,.159,.91),.014,DEEP)
	# Instrument bezel on the roof and the visible end of the outer guide.
	_plate(Vector3(0,.386,-.876),Vector3(.49,.131,.145),.021,DEEP)
	_armour = _finish()
	_begin()
	_plate(Vector3(.332,.007,.191),Vector3(.055,.345,.028),.017,IVORY)
	_plate(Vector3(.368,.007,.122),Vector3(.02,.344,.086),.009,IVORY)
	for i in 3:
		_plate(Vector3(.137*(i-1),.456,-.876),Vector3(.112,.028,.093),.012,IVORY)
	_indicators = _finish()
	_begin()
	_tube(Vector3.ZERO,.036,.034,-.033,-.019,STEEL)
	_tube(Vector3.ZERO,.034,.021,-.019,.002,IVORY)
	_tube(Vector3.ZERO,.021,.012,.002,.014,HOT)
	_tube(Vector3.ZERO,.012,0.,.014,.016,AMBER)
	_nose = _finish()
	_begin()
	_plate(Vector3.ZERO,Vector3(.586,.135,.029),.012,DEEP)
	_plate(Vector3(0,0,.019),Vector3(.564,.114,.038),.019,BRONZE)
	_plate(Vector3(0,.032,.041),Vector3(.491,.023,.011),.006,AMBER)
	for s in [-1.,1.]:
		_plate(Vector3(s*.233,-.012,.041),Vector3(.039,.037,.012),.013,STEEL)
	_cover = _finish()

static func _begin() -> void:
	_tool = SurfaceTool.new()
	_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tool.set_material(_metal)

static func _finish() -> ArrayMesh:
	var result := _tool.commit()
	_tool = null
	return result

static func _face(a: Vector3,b: Vector3,c: Vector3) -> void:
	var normal := (b-a).cross(c-a)
	if normal.length_squared()<1.e-15: return
	_tool.set_normal(normal.normalized())
	_tool.add_vertex(a)
	_tool.add_vertex(c)
	_tool.add_vertex(b)

static func _plate(at: Vector3, size: Vector3, d: float, paint: Color) -> void:
	_tool.set_color(paint)
	var x := size.x*.5
	var y := size.y*.5
	var cap := Vector3.BACK*(size.z*.5)
	var rim := [Vector3(-x+d,-y,0),Vector3(x-d,-y,0),Vector3(x,-y+d,0),Vector3(x,y-d,0),
			Vector3(x-d,y,0),Vector3(-x+d,y,0),Vector3(-x,y-d,0),Vector3(-x,-y+d,0)]
	for i in 8:
		var a: Vector3 = at+rim[i]
		var b: Vector3 = at+rim[(i+1)%8]
		_face(at+cap,a+cap,b+cap)
		_face(at-cap,b-cap,a-cap)
		_face(a-cap,b-cap,b+cap)
		_face(a-cap,b+cap,a+cap)

static func _tube(c: Vector3, r0: float, r1: float, z0: float, z1: float, paint: Color) -> void:
	_tool.set_color(paint)
	for i in 8:
		var a := Vector3.RIGHT.rotated(Vector3.BACK,i*TAU/8.)
		var b := Vector3.RIGHT.rotated(Vector3.BACK,(i+1)*TAU/8.)
		var low := c+Vector3.BACK*z0
		var high := c+Vector3.BACK*z1
		_face(low+a*r0,low+b*r0,high+b*r1)
		_face(low+a*r0,high+b*r1,high+a*r1)

static func make_missile() -> ArrayMesh:
	if not _armour: _make_parts()
	_begin()
	var mark := Vector3.ZERO
	_tube(mark,.028,.034,-TAIL,-.119,DEEP)
	_tube(mark,.034,.034,-.119,-.093,AMBER)
	_tube(mark,.034,.032,-.093,.055,IVORY)
	_tube(mark,.032,.032,.055,.072,STEEL)
	_tube(mark,.032,.028,.072,.098,AMBER)
	_tube(mark,.028,.005,.098,.154,HOT)
	_tube(mark,.005,0.,.154,TIP,SILVER)
	for s in [-1.,1.]:
		_plate(Vector3(.036*s,0.,-.087),Vector3(.024,.009,.057),.004,DEEP)
		_plate(Vector3(0.,.036*s,-.087),Vector3(.009,.024,.057),.004,DEEP)
	return _finish()
