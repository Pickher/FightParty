extends RefCounted
## The folding trike uses one indexed, vertex-painted surface per movable
## part. Profiles below are in millimetres. Mesh output is centred in metres.
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const TOP := Basis(X,-Z,Y)
const FRONT := Basis(-Z,Y,X)
const REAR := Basis(Z,Y,-X)
const LEFT := Basis(-X,Y,-Z)
const COAL := Color("222529")
const EDGE := Color("383d43")
const IRON := Color("525a62")
const STEEL := Color("889296")
const SILVER := Color("bbc7c7")
const OXIDE := Color("a74513")
const PAINT := Color("ec771b")
const AMBER := Color("ffa135")
const GLASS := Color("0b6774")
const LIGHT := Color("37efff")
const WHITE := Color("beffff")
const HIDE := Color("b67e50")
static var _cache := {}
static var _finish: StandardMaterial3D
var _tool := SurfaceTool.new()

static func shape(key: String) -> ArrayMesh:
	if not _cache.has(key):
		if not _finish:
			_finish = StandardMaterial3D.new()
			_finish.vertex_color_use_as_albedo = true
			_finish.vertex_color_is_srgb = true
			_finish.metallic = .21
			_finish.roughness = .55
		var press := new()
		_cache[key] = press._build(key)
	return _cache[key]

func _build(key: String) -> ArrayMesh:
	_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tool.set_material(_finish)
	match key:
		"seat": _seat()
		"back": _back()
		"step": _step()
		"sill": _sill()
		"hood": _hood()
		"dock": _dock()
		"switch": _console()
		"piston": _piston()
		"rod": _rod()
		"port": _port()
		"grip": _grip()
		_:
			push_error("Unknown siege panel "+key)
			return ArrayMesh.new()
	_tool.index()
	return _tool.commit()

func _face(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var normal := (b-a).cross(c-a)
	if normal.length_squared()<.000001: return
	_tool.set_normal(normal.normalized())
	_tool.set_color(color)
	_tool.add_vertex(a*.001)
	_tool.add_vertex(c*.001)
	_tool.add_vertex(b*.001)

func _band(a: PackedVector3Array, b: PackedVector3Array, color: Color) -> void:
	for i in a.size():
		_face(a[i-1],a[i],b[i],color)
		_face(a[i-1],b[i],b[i-1],color)

func _cap(points: PackedVector3Array, color: Color, reverse := false) -> void:
	for i in range(2,points.size()):
		if reverse: _face(points[0],points[i],points[i-1],color)
		else: _face(points[0],points[i-1],points[i],color)

# A convex outline runs counter-clockwise when viewed from the painted side.
func _plate(axis: Basis, xy: Array, start: float, end: float, color: Color, bevel := 0.) -> void:
	var base := PackedVector3Array()
	var shoulder := PackedVector3Array()
	var center := Vector3.ZERO
	for i in range(0,xy.size(),2):
		var p: Vector3 = axis.x*xy[i]+axis.y*xy[i+1]
		center += p
		base.append(p+axis.z*start)
		shoulder.append(p+axis.z*(end-bevel))
	_cap(base,color,true)
	_band(base,shoulder,color)
	if bevel>0.:
		center = center/base.size()+axis.z*end
		var rim := PackedVector3Array()
		for p in shoulder:
			rim.append((p+axis.z*bevel).lerp(center,.095))
		_band(shoulder,rim,color.lightened(.13))
		_cap(rim,color)
	else:
		_cap(shoulder,color)

func _trim(axis: Basis, x: float, y: float, w: float, h: float, start: float,
		end: float, color: Color, cut := 0., bevel := 0.) -> void:
	var a := x-w*.5
	var b := x+w*.5
	var c := y-h*.5
	var d := y+h*.5
	if cut>0.:
		_plate(axis,[a+cut,c,b-cut,c,b,c+cut,b,d-cut,b-cut,d,a+cut,d,a,d-cut,a,c+cut],start,end,color,bevel)
	else:
		_plate(axis,[a,c,b,c,b,d,a,d],start,end,color,bevel)

func _bolt(axis: Basis, x: float, y: float, depth: float, r := 8.) -> void:
	var p := axis*Vector3(x,y,depth)
	for i in 6:
		var a := p+axis.x.rotated(axis.z,i*TAU/6.)*r
		var b := p+axis.x.rotated(axis.z,(i+1)*TAU/6.)*r
		_face(p+axis.z*2.,a,b,STEEL if i<3 else IRON)

func _seat() -> void:
	_plate(TOP,[-230,-142,-171,-211,54,-211,230,-127,230,127,54,211,-171,211,-230,142],-69,26,COAL,12)
	# Three curved leather pads with a shadow seam between each pair.
	_trim(TOP,-151,0,138,398,14,69,HIDE,42,23)
	_trim(TOP,-18,0,115,388,12,57,HIDE,27,19)
	_plate(TOP,[49,-183,191,-128,218,-101,218,101,191,128,49,183],14,61,HIDE,16)
	for s in [-1.,1.]:
		var axis := Basis(s*X,Y,s*Z)
		_trim(axis,-116*s,-21,139,69,184,237.5,PAINT,18,11)
		_trim(axis,10*s,-21,94,69,190,237.5,PAINT,14,10)
		_bolt(axis,-146*s,-21,237.5)
		_bolt(axis,12*s,-21,237.5)

func _back() -> void:
	_trim(REAR,0,0,410,364,-31,21,COAL,51,7)
	_trim(FRONT,0,17,386,302,20,52.5,HIDE,42,17)
	_plate(REAR,[-192,-60,-92,-158,92,-158,192,-60,192,105,137,163,-137,163,-192,105],8,45.5,PAINT,14)
	_trim(REAR,0,44,325,91,40,49,COAL,25,3)
	_trim(REAR,0,44,273,37,48,51,GLASS,13)
	_trim(REAR,0,44,241,19,50,52.5,LIGHT,7)
	_trim(REAR,0,-80,149,22,44,48,OXIDE,7)
	for s in [-1.,1.]: _bolt(REAR,103*s,-49,45.5,11)

func _step() -> void:
	_trim(TOP,0,0,356,177,-36,24,EDGE,33,8)
	for s in [-1.,1.]:
		_trim(TOP,0,s*72,276,33,12,36,PAINT,9,4)
	for i in range(-3,4):
		_trim(TOP,i*41,0,16,96,22,33,IRON,0,4)

func _sill() -> void:
	_plate(Basis.IDENTITY,[-460,-13,-349,-128,306,-128,460,17,328,128,-324,128],-57.5,23,COAL,12)
	_plate(Basis.IDENTITY,[-445,-14,-342,-116,-125,-116,-41,113,-320,113],7,49.5,PAINT,14)
	_plate(Basis.IDENTITY,[-107,-116,295,-116,442,17,321,113,-23,113],7,49.5,PAINT,14)
	for i in 3:
		var x := -338+70*i
		_plate(Basis.IDENTITY,[x,-63,x+42,-63,x+88,58,x+46,58],46,51,COAL)
		_plate(Basis.IDENTITY,[x+2,-63,x+13,-63,x+59,58,x+48,58],50,53,IRON)
	_plate(Basis.IDENTITY,[-45,-19,272,-19,361,51,-19,51],46,53,EDGE,3)
	_plate(Basis.IDENTITY,[-14,-4,253,-4,313,36,2,36],52,55,GLASS)
	_plate(Basis.IDENTITY,[2,4,247,4,285,27,12,27],54,57.5,LIGHT)
	_plate(Basis.IDENTITY,[36,-82,261,-82,301,-54,24,-54],48,51,OXIDE)
	_bolt(Basis.IDENTITY,345,-8,47,10)
	_bolt(Basis.IDENTITY,-376,-11,49.5,10)

func _hood() -> void:
	_plate(FRONT,[-219,-56,-133,-139,133,-139,219,-56,219,97,145,153.5,-145,153.5,-219,97],-190,111,EDGE,87)
	_plate(FRONT,[-215,31,-178,-39,178,-39,215,31,160,136,-160,136],-147,147,PAINT,46)
	_plate(FRONT,[-183,59,-113,-22,113,-22,183,59,167,91,-167,91],123,159,COAL,11)
	for s in [-1.,1.]:
		var lamp := [17,3,105,3,159,69,40,69]
		var lens := [28,10,98,10,139,60,47,60]
		var strip := [50,49,108,49,121,56,53,56]
		# Mirror the outline without reversing its winding.
		for xy in [lamp,lens,strip]:
			if s<0.:
				for i in range(0,xy.size(),2): xy[i] = -xy[i]
				xy.assign([xy[6],xy[7],xy[4],xy[5],xy[2],xy[3],xy[0],xy[1]])
		_plate(FRONT,lamp,153,164,GLASS)
		_plate(FRONT,lens,163,168,LIGHT)
		_plate(FRONT,strip,167,170,WHITE)
		_bolt(FRONT,126*s,96,146)
	_trim(FRONT,0,-106,395,111,-139,184,COAL,39,27)
	_trim(FRONT,0,-104,277,38,181,190,STEEL,14,4)
	_trim(TOP,-41,0,233,87,151,161.5,PAINT,22,6)

func _dock() -> void:
	_trim(TOP,-3,0,149,325,-56.5,24,EDGE,31,11)
	_trim(TOP,0,0,114,307,6,56.5,IRON,24,12)
	for s in [-1.,1.]:
		_trim(FRONT,111*s,-17,39,45,65,72.5,PAINT,8)
	_trim(FRONT,0,-16,145,33,70,75,COAL,8)
	for i in range(-1,2):
		_trim(FRONT,i*39,-16,31,13,74,77.5,LIGHT)

func _console() -> void:
	_trim(LEFT,0,0,260,137,-39.5,14,IRON,22,11)
	_trim(LEFT,0,0,238,117,7,26,COAL,18,6)
	_trim(LEFT,-41,0,109,72,22,34,GLASS,11,4)
	for i in 3:
		_trim(LEFT,-82+i*5,18-i*18,14+10*i,8,33,35,LIGHT)
	for i in 2:
		_trim(LEFT,43+i*42,-13,32,50,23,39.5,PAINT,6,5)
		_trim(LEFT,43+i*42,26,24,8,24,30,AMBER)

# Axial stations are [offset, radius] pairs. The shared trunnion cap uses
# three cyan sectors, separated by dark keys on its outer face.
func _turn(axis: Basis, profile: Array, paint: Array[Color], sides := 8) -> void:
	for i in paint.size():
		var start: Vector3 = axis.z*profile[i*2]
		var end: Vector3 = axis.z*profile[i*2+2]
		var r: float = profile[i*2+1]
		var s: float = profile[i*2+3]
		for j in sides:
			var a := axis.x.rotated(axis.z,j*TAU/sides)
			var b := axis.x.rotated(axis.z,(j+1)*TAU/sides)
			var tint := paint[i]
			if tint==LIGHT and j%8<2: tint = EDGE
			if r>0.: _face(start+a*r,start+b*r,end+b*s,tint)
			if s>0.: _face(start+a*r,end+b*s,end+a*s,tint)

func _rod() -> void:
	_turn(FRONT,[-500,0,-500,37,-470,50,-407,50,-387,42,-114,42,-85,50,-30,50,
			-30,29,366,29,366,43,407,43,431,38,500,38,500,0],
			[COAL,IRON,EDGE,STEEL,IRON,STEEL,EDGE,COAL,STEEL,COAL,OXIDE,IRON,EDGE,COAL])

func _piston() -> void:
	_turn(FRONT,[-500,0,-500,60,-465,77,-406,77,-376,67,31,67,60,77,103,77,
			137,63,137,44,173,44,173,31,390,31,390,56,431,56,500,45,500,0],
			[IRON,STEEL,EDGE,OXIDE,PAINT,OXIDE,EDGE,STEEL,COAL,EDGE,IRON,SILVER,EDGE,IRON,EDGE,COAL])

func _port() -> void:
	_turn(Basis.IDENTITY,[-77.5,0,-77.5,118,-51,154,5,154,28,143,51,119,51,103,
			52,98,53,81,52,74,65,57,77.5,48,77.5,0],
			[COAL,IRON,EDGE,OXIDE,PAINT,PAINT,EDGE,LIGHT,EDGE,IRON,STEEL,COAL],24)
	for i in 3:
		var angle := TAU*i/3.+PI/12.
		_bolt(Basis.IDENTITY,111*cos(angle),111*sin(angle),51,7)

func _grip() -> void:
	_turn(TOP,[-161,0,-161,41,-144,55,-93,55,-73,36,71,36,82,49,113,49,
			128,37,128,29,132,27,132,0],
			[EDGE,OXIDE,PAINT,IRON,COAL,IRON,PAINT,AMBER,EDGE,LIGHT,GLASS],12)
