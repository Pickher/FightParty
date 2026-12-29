extends Node3D
## One wrist launcher. Local +X follows the bore; the elbow is the origin.
## The cuff stays on the forearm while the muzzle and its hot liner slide.
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const MOUTH := 1.02
const STROKE := .145
const GOLD := Color("d2ac77")
const EDGE := Color("f2d8a8")
const BRONZE := Color("8c603c")
const STEEL := Color("525663")
const RIM := Color("a0a6af")
const DARK := Color("282b34")
const BORE := Color("0b0f17")
const CYAN := Color("6ff6ff")

static var _cuff: ArrayMesh
static var _brake: ArrayMesh
static var _liner: ArrayMesh
static var _metal: StandardMaterial3D
var _soot: StandardMaterial3D
var _housing := MeshInstance3D.new()
var _slide := MeshInstance3D.new()
var _heat := StandardMaterial3D.new()

static func _start() -> SurfaceTool:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(_metal)
	return tool

static func _face(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		normal: Vector3, color: Color) -> void:
	tool.set_color(color)
	tool.set_normal(normal)
	for v in [a,b,c,a,c,d]: tool.add_vertex(v)

# Section points are (distance from elbow, radius). Return along the inside
# of the sleeve to leave a genuine dark recess behind the muzzle lip.
static func _turn(tool: SurfaceTool, profile: Array[Vector2], paint: Array[Color], sides: int) -> void:
	for i in sides:
		var radial := Y.rotated(X,i*TAU/sides)
		var p := radial.rotated(X,-PI/sides)
		var q := radial.rotated(X,PI/sides)
		for j in paint.size():
			var a := profile[j]
			var b := profile[j+1]
			var normal := (radial*(b.x-a.x)+X*(a.y-b.y)*cos(PI/sides)).normalized()
			_face(tool,X*a.x+p*a.y,X*b.x+p*b.y,X*b.x+q*b.y,X*a.x+q*a.y,normal,paint[j])

# Inset lights repeat the blue slots in the glove, with a dark milled border.
static func _stripe(tool: SurfaceTool, angle: float, x: float, length: float,
		width: float, height: float, color: Color) -> void:
	var normal := Y.rotated(X,angle)
	var p := normal*height+X*x
	var side := Z.rotated(X,angle)*width*.5
	_face(tool,p-side,p+X*length-side,p+X*length+side,p+side,normal,color)

static func _build() -> void:
	_metal = StandardMaterial3D.new()
	_metal.vertex_color_use_as_albedo = true
	_metal.vertex_color_is_srgb = true
	_metal.metallic = .30
	_metal.roughness = .47
	var tool := _start()
	_turn(tool,[
		Vector2(.39,.145),Vector2(.39,.164),Vector2(.432,.202),Vector2(.478,.202),
		Vector2(.494,.194),Vector2(.503,.194),Vector2(.521,.215),Vector2(.692,.215),
		Vector2(.728,.192),Vector2(.76,.192),Vector2(.77,.201),Vector2(.8,.201),
		Vector2(.82,.182),Vector2(.82,.161),Vector2(.807,.155),Vector2(.39,.145)
	],[DARK,STEEL,GOLD,BRONZE,DARK,EDGE,GOLD,BRONZE,STEEL,RIM,STEEL,GOLD,STEEL,DARK,BORE],8)
	for i in [-2,0,2]:
		var angle: float = i*PI*.25
		_stripe(tool,angle,.534,.145,.076,.2,DARK)
		_stripe(tool,angle,.548,.117,.046,.202,CYAN)
		_stripe(tool,angle,.554,.101,.017,.203,Color("ccffff"))
	for i in [-1,1]:
		for j in 3:
			_stripe(tool,i*PI*.25,.543+.046*j,.028,.087,.2,BRONZE)
			_stripe(tool,i*PI*.25,.546+.046*j,.019,.077,.202,DARK)
	tool.index()
	_cuff = tool.commit()

	tool = _start()
	_turn(tool,[
		Vector2(.738,.127),Vector2(.842,.127),Vector2(.854,.143),Vector2(.887,.143),
		Vector2(.896,.126),Vector2(.966,.126),Vector2(.973,.147),Vector2(.994,.147),
		Vector2(1.008,.141),Vector2(MOUTH,.132),Vector2(MOUTH,.116),
		Vector2(1.006,.11),Vector2(.974,.11),Vector2(.96,.105),Vector2(.776,.105)
	],[STEEL,RIM,DARK,STEEL,BORE,STEEL,GOLD,BRONZE,RIM,STEEL,DARK,BORE,STEEL,BORE],12)
	# The black breech stays just ahead of the glove at full compression.
	tool.set_color(BORE)
	tool.set_normal(X)
	for i in 12:
		var center := X*.91
		tool.add_vertex(center)
		tool.add_vertex(center+Y.rotated(X,(i+.5)*TAU/12.)*.105)
		tool.add_vertex(center+Y.rotated(X,(i-.5)*TAU/12.)*.105)
	# Six raised bridges leave deep, forward-canted ports in the muzzle brake.
	for i in 6:
		var angle := i*TAU/6.
		var normal := Y.rotated(X,angle)
		var p := Y.rotated(X,angle-.228)
		var q := Y.rotated(X,angle+.228)
		var a := X*.879+p*.147
		var b := X*.98+p*.147
		var c := X*.973+q*.147
		var d := X*.87+q*.147
		_face(tool,a,b,c,d,normal,STEEL)
		_face(tool,a,a-.028*p,b-.028*p,b,p.cross(X),DARK)
		_face(tool,d,c,c-.028*q,d-.028*q,X.cross(q),DARK)
	tool.index()
	_brake = tool.commit()

	tool = _start()
	_turn(tool,[Vector2(.971,.109),Vector2(.971,.099),Vector2(.94,.099)],
		[Color("ffae4f"),Color("ff6018")],12)
	tool.index()
	_liner = tool.commit()

func setup() -> void:
	if not _cuff: _build()
	_housing.mesh = _cuff
	add_child(_housing)
	_slide.mesh = _brake
	add_child(_slide)
	var glow := MeshInstance3D.new()
	glow.mesh = _liner
	_heat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_heat.vertex_color_use_as_albedo = true
	_heat.vertex_color_is_srgb = true
	glow.material_override = _heat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_slide.add_child(glow)
	sample(0.,0.)

func sample(kick: float, heat: float, soot := 0.) -> void:
	if soot>0.:
		if not _soot: _soot = _metal.duplicate()
		_soot.albedo_color = Color.WHITE.lerp(Color(.135,.12,.11),soot)
		_soot.roughness = lerpf(.47,.97,soot)
		_housing.material_override = _soot
		_slide.material_override = _soot
	elif _soot:
		_housing.material_override = null
		_slide.material_override = null
	_slide.position.x = -STROKE*clampf(kick,0.,1.)
	var brightness := .025+1.5*clampf(heat,0.,1.)
	_heat.albedo_color = Color(brightness,brightness,brightness)
