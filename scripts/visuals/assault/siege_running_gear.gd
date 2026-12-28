extends Node3D
## Two folding push wheels, in the unscaled +Z frame of the mortar.
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const RADIUS := .207
const TRACK := .391
const RUBBER := Color("282a2d")
const TREAD := Color("383b41")
const STEEL := Color("59626b")
const RIM := Color("90999c")
const PAINT := Color("ec771b")
const DARK := Color("373b40")
static var _wheel: ArrayMesh
static var _strut: ArrayMesh
var _rollers: Array[MeshInstance3D] = []
var _links: Array[MeshInstance3D] = []

# Revolve a profile of (axial position, radius) pairs around +X.
static func _lathe(section: Array[Vector2], paint: Array[Color], sides: int) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.roughness = .72
	finish.metallic = .14
	tool.set_material(finish)
	for i in paint.size():
		var a := section[i]
		var b := section[i+1]
		var start := X*a.x
		var end := X*b.x
		for j in sides:
			var p := Y.rotated(X,j*TAU/sides)
			var q := Y.rotated(X,(j+1)*TAU/sides)
			var color := paint[i]
			# Three cutouts on the orange hub and staggered tyre flats
			# make the roll readable at game camera distance.
			if color==PAINT and sides==18 and j%6<2: color = DARK
			if color==TREAD and j%2==0: color = RUBBER
			tool.set_color(color)
			var side := (p+q).normalized()
			tool.set_normal((side*(b.x-a.x)+X*(a.y-b.y)).normalized())
			if a.y>0.:
				tool.add_vertex(start+p*a.y)
				tool.add_vertex(end+q*b.y)
				tool.add_vertex(start+q*a.y)
			if b.y>0.:
				tool.add_vertex(start+p*a.y)
				tool.add_vertex(end+p*b.y)
				tool.add_vertex(end+q*b.y)
	tool.index()
	return tool.commit()

func setup() -> void:
	if not _wheel:
		_wheel = _lathe([
			Vector2(-.056,0.),Vector2(-.056,.077),Vector2(-.04,.144),
			Vector2(-.048,.18),Vector2(-.034,RADIUS),Vector2(.034,RADIUS),
			Vector2(.048,.18),Vector2(.048,.139),Vector2(.051,.134),
			Vector2(.051,.116),Vector2(.039,.105),Vector2(.039,.057),
			Vector2(.063,.049),Vector2(.063,.033),Vector2(.068,.028),Vector2(.068,0.)
		],[DARK,STEEL,RUBBER,TREAD,TREAD,TREAD,RUBBER,STEEL,RIM,DARK,PAINT,STEEL,DARK,RIM,DARK],18)
		_strut = _lathe([
			Vector2(0.,0.),Vector2(0.,.057),Vector2(.12,.067),
			Vector2(.32,.067),Vector2(.38,.048),Vector2(.54,.048),
			Vector2(.57,.033),Vector2(.79,.033),Vector2(.81,.041),
			Vector2(1.,.041),Vector2(1.,0.)
		],[DARK,STEEL,PAINT,DARK,STEEL,DARK,RIM,DARK,STEEL,DARK],8)
	for i in 2:
		var wheel := MeshInstance3D.new()
		wheel.mesh = _wheel
		_rollers.append(wheel)
		add_child(wheel)
		var link := MeshInstance3D.new()
		link.mesh = _strut
		_links.append(link)
		add_child(link)
	sample(0.,0.,0.,0.)

func sample(travel: float, turn: float, fold: float, offset: float) -> void:
	visible = fold<.999
	if not visible: return
	# Take the load off the axle first. Stack the discs at two heights
	# before drawing them into the base, so the tyres never cross.
	var lift := smoothstep(0.,.49,fold)
	var tilt := smoothstep(.18,.68,fold)
	var slide := smoothstep(.51,1.,fold)
	for i in 2:
		var side := 2.*i-1.
		var hub := Vector3(side*TRACK*(1.-slide),lerpf(RADIUS,.427+.073*side+offset,lift),-.038*(1.-slide))
		var spin := (travel-side*turn*TRACK)/RADIUS
		var axes := Basis(Z,-side*PI*.5*tilt)*Basis(X,spin)
		if i==0: axes *= Basis(Y,PI)
		_rollers[i].transform = Transform3D(axes,hub)
		var pivot := Vector3(.129*side,.441+offset,-.048)
		var span := hub-pivot
		var tangent := Z.cross(span).normalized()
		var joint := Basis(span,tangent,span.cross(tangent).normalized())
		_links[i].transform = Transform3D(joint,pivot)
