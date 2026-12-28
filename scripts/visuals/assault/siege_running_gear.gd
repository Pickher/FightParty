extends Node3D
## The chassis uses metres, +X forward, +Z to starboard. The wheel hubs,
## fork assemblies and hydraulic links have separate axes, one surface each.
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const TRACK := .708
const TYRE := Color("23252a")
const TREAD := Color("393c43")
const SEAM := Color("15191e")
const STEEL := Color("4b5059")
const RIM := Color("9aa2aa")
const OCHRE := Color("ac4e14")
const PAINT := Color("f68824")
const LIP := Color("ffb955")
const ICE := Color("4deafb")
const SEGMENTS := 24
static var _wheel: ArrayMesh
static var _fork: ArrayMesh
static var _guard: ArrayMesh
static var _ram: ArrayMesh
static var _finish: StandardMaterial3D
var _rollers: Array[MeshInstance3D] = []
var _guards: Array[MeshInstance3D] = []
var _links: Array[MeshInstance3D] = []

static func _begin() -> SurfaceTool:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(_finish)
	return tool

static func _end(tool: SurfaceTool) -> ArrayMesh:
	tool.index()
	return tool.commit()

# A revolution around Z. Each section is an axial position and a radius.
# Partial revolutions form the rolled lips and visor on each mudguard.
static func _revolve(tool: SurfaceTool, frame: Transform3D, profile: Array[Vector2],
		paint: Array[Color], n: int, first := 0., arc := TAU, hub := false) -> void:
	var axis := frame.basis.z
	for j in n:
		var p := frame.basis*X.rotated(Z,first+j*arc/n)
		var q := frame.basis*X.rotated(Z,first+(j+1)*arc/n)
		var radial := (p+q).normalized()
		for i in paint.size():
			var a := profile[i]
			var b := profile[i+1]
			var start := frame.origin+axis*a.x
			var end := frame.origin+axis*b.x
			var color := paint[i]
			if hub and color==PAINT and j%4==0: color = STEEL
			tool.set_color(color)
			tool.set_normal((radial*(b.x-a.x)+axis*(a.y-b.y)).normalized())
			if a.y>0.:
				tool.add_vertex(start+p*a.y)
				tool.add_vertex(end+q*b.y)
				tool.add_vertex(start+q*a.y)
			if b.y>0.:
				tool.add_vertex(start+p*a.y)
				tool.add_vertex(end+p*b.y)
				tool.add_vertex(end+q*b.y)

static func _axial(delta: Vector3) -> Basis:
	var dir := delta.normalized()
	var right := (Y if absf(dir.y)<.97 else X).cross(dir).normalized()
	return Basis(right,dir.cross(right),dir)

static func _piston(tool: SurfaceTool, start: Vector3, end: Vector3, r: float, coat: Color) -> void:
	var length := start.distance_to(end)
	_revolve(tool,Transform3D(_axial(end-start),start),[
		Vector2(0.,0.),Vector2(0.,r*.9),Vector2(.06*length,r),Vector2(.44*length,r),
		Vector2(.51*length,.87*r),Vector2(.54*length,.62*r),Vector2(.83*length,.62*r),
		Vector2(.86*length,.78*r),Vector2(length,.78*r),Vector2(length,0.)
	],[SEAM,RIM,coat,STEEL,SEAM,RIM,SEAM,STEEL,TYRE],8)

static func _roller() -> ArrayMesh:
	# Rear dimensions. The front uses a slightly smaller radius and width.
	var tool := _begin()
	_revolve(tool,Transform3D.IDENTITY,[
		Vector2(-.126,0.),Vector2(-.126,.116),Vector2(-.116,.156),Vector2(-.119,.214),
		Vector2(-.1275,.234),Vector2(-.1275,.29),Vector2(-.112,.332),Vector2(-.092,.354),
		Vector2(.092,.354),Vector2(.112,.332),Vector2(.1275,.29),Vector2(.1275,.234),
		Vector2(.119,.214),Vector2(.116,.156),Vector2(.126,.116),Vector2(.126,0.)
	],[STEEL,OCHRE,PAINT,RIM,TYRE,TREAD,TYRE,TYRE,TYRE,TREAD,TYRE,RIM,PAINT,OCHRE,STEEL],
		SEGMENTS,0.,TAU,true)
	# Slightly inset alternating shoulders on the off-road tread.
	for j in SEGMENTS:
		var sign_side := 1. if j%2==0 else -1.
		var left := -.086+.012*sign_side
		var right := .086+.012*sign_side
		var a := TAU*j/SEGMENTS
		_revolve(tool,Transform3D.IDENTITY,[
			Vector2(-.113,.33),Vector2(left,.373),Vector2(right,.373),Vector2(.113,.33)
		],[STEEL if j%3==0 else TYRE,TREAD,STEEL if j%3==0 else TYRE],1,a,TAU*.72/SEGMENTS)
		# Close each lug at both ends with a dark cut face.
		for k in 2:
			var dir := X.rotated(Z,a+TAU*.72*k/SEGMENTS)
			var normal := Z.cross(dir)*(2.*k-1.)
			var corners := [dir*.33-Z*.113,dir*.373+Z*left,dir*.373+Z*right,dir*.33+Z*.113]
			tool.set_color(TYRE)
			tool.set_normal(normal)
			for v in [0,1,2,0,2,3]: tool.add_vertex(corners[v if k else 3-v])
	return _end(tool)

static func _mudguard(front: bool) -> ArrayMesh:
	var tool := _begin()
	var first := .85 if front else .61
	var arc := 1.51 if front else 1.83
	var frame := Transform3D.IDENTITY
	# Continuous pressed steel underside, inset orange shell and edge trim.
	_revolve(tool,frame,[
		Vector2(-.158,.39),Vector2(-.158,.42),Vector2(-.129,.447),
		Vector2(.129,.447),Vector2(.158,.42),Vector2(.158,.39),Vector2(-.158,.39)
	],[OCHRE,PAINT,STEEL,PAINT,OCHRE,TYRE],9,first,arc)
	_revolve(tool,frame,[
		Vector2(-.112,.441),Vector2(-.097,.458),Vector2(.097,.458),Vector2(.112,.441)
	],[LIP,PAINT,LIP],8,first+.095,arc-.19)
	for k in 2:
		var side := 2.*k-1.
		var edge := X.rotated(Z,first+k*arc)
		_piston(tool,edge*.404-Z*.158,edge*.404+Z*.158,.022,STEEL)
		# Static axle caps and leading arms. Roll only the tyre, never the fork.
		var hinge := Z*side*.156
		var top := hinge+Vector3(-.215,.355,0.)
		_piston(tool,hinge,top,.046,PAINT if front else STEEL)
		_piston(tool,hinge,hinge+Vector3(.116,.398,0.),.025,STEEL)
		var cap := Transform3D(Basis(Y,PI if k==0 else 0.),side*Z*.122)
		_revolve(tool,cap,[
			Vector2(0.,0.),Vector2(0.,.104),Vector2(.044,.104),Vector2(.056,.083),
			Vector2(.061,.073),Vector2(.061,.05),Vector2(.069,.04),Vector2(.069,0.)
		],[SEAM,TYRE,RIM,STEEL,PAINT,OCHRE,ICE if front else STEEL],10)
	if front:
		# A swept headlight visor with a recessed cyan lens, and a rigid
		# crown across the twin fork tubes for the steering ram to attach to.
		_piston(tool,Vector3(-.25,.364,-.159),Vector3(-.25,.364,.159),.057,STEEL)
		var head := Transform3D(Basis(Y,PI*.5),Vector3(.193,.39,0.))
		_revolve(tool,head,[
			Vector2(-.076,0.),Vector2(-.076,.081),Vector2(.03,.103),Vector2(.082,.084),
			Vector2(.082,.067),Vector2(.074,.056),Vector2(.092,.049),Vector2(.092,0.)
		],[STEEL,PAINT,LIP,STEEL,SEAM,ICE,Color("cbffff")],8,PI*.125)
	return _end(tool)

func _attach(mesh: ArrayMesh) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	add_child(part)
	return part

func setup() -> void:
	if not _wheel:
		_finish = StandardMaterial3D.new()
		_finish.vertex_color_use_as_albedo = true
		_finish.vertex_color_is_srgb = true
		_finish.roughness = .6
		_finish.metallic = .18
		_wheel = _roller()
		_fork = _mudguard(true)
		_guard = _mudguard(false)
		var tool := _begin()
		_piston(tool,Vector3.ZERO,Z,.069,PAINT)
		_piston(tool,X*.061,X*.061+Z*.92,.031,STEEL)
		_ram = _end(tool)
	for i in 3:
		_rollers.append(_attach(_wheel))
		_guards.append(_attach(_fork if i==0 else _guard))
		_links.append(_attach(_ram))
	sample(0.,0.,0.,0.)

func sample(travel: float, turn: float, spread: float, offset: float, steer := 0.) -> void:
	var chassis := smoothstep(.42,.635,spread)
	for i in 3:
		var front := i==0
		var side := -1. if i==1 else 1.
		var radius := .345 if front else .373
		var track := 0. if front else side*TRACK
		var pivot := Vector3(.66,.57,0.).lerp(Vector3(.10,.54,0.),chassis) if front else (
			Vector3(-.58,.56,side*.25).lerp(Vector3(-.1,.55,side*.17),chassis))
		pivot.y += offset
		# The feet take the weight at 55%. Keep the contact patches
		# down through that point, then hinge the fork under the carriage.
		var retreat := chassis*(.158 if front else -.129)
		var roll := -(travel+turn*track-retreat)/radius
		var hub := Vector3((1.115 if front else -.812)-retreat,radius,track)
		var axes := Basis.IDENTITY
		var dims := Vector3.ONE
		var stow: float
		var end: Vector3
		if front:
			var tip := smoothstep(.553,.687,spread)
			stow = smoothstep(.605,.739,spread)
			hub.y += tip*(.085+offset)
			hub = hub.lerp(Vector3(.015,.321+offset,0.),stow)
			axes = Basis(Y,steer*(1.-chassis))*Basis(X,PI*.5*tip)
			dims = Vector3(.345/.373,.345/.373,.24/.255).lerp(Vector3(.55,.55,.62),stow)
			end = hub+axes*(dims*Vector3(-.25,.364,0.))
		else:
			var delay := .012*(i-1)
			var lift := smoothstep(.55+delay,.668+delay,spread)
			var tuck := smoothstep(.588+delay,.748+delay,spread)
			stow = smoothstep(.628+delay,.748+delay,spread)
			hub.x = lerpf(hub.x,-.046,tuck)
			hub.y = lerpf(radius,.54+offset,lift)+.084*sin(lift*PI)
			hub.z = side*lerpf(TRACK,.31,stow)
			axes = Basis(X,-side*.62*sin(tuck*PI))*Basis(Z,.39*tuck)
			dims = Vector3.ONE.lerp(Vector3(.67,.67,.73),stow)
			end = hub-axes.z*(.104*side*dims.z)
		_rollers[i].transform = Transform3D((axes*Basis(Z,roll)).scaled_local(dims),hub)
		_guards[i].transform = Transform3D(axes.scaled_local(dims),hub)
		var span := end-pivot
		var link := _axial(span)
		link.z = span
		_links[i].transform = Transform3D(link,pivot)
