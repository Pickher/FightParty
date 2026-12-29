extends Node3D
## Time relative to one mortar release. Flight duration is supplied by the
## caller. No particle simulation or spawn callbacks are needed on a seek.
const Trails := preload("res://scripts/visuals/ground_trails.gd")
const Cloud := preload("res://scripts/visuals/assault/crash_cloud.gdshader")
const Scar := preload("res://scripts/visuals/assault/siege_scar.gdshader")
const GOLD := Color(1.,.38,.039)
const HOT := Color(1.,.89,.52)
const Y := Vector3.UP
const STONES := 24
const LIFE := 1.54
static var _smoke: QuadMesh
static var _stone: PrismMesh
static var _round: ArrayMesh
static var _grain: Texture2D
var _shell := MeshInstance3D.new()
var _scorch := MeshInstance3D.new()
var _paint := ShaderMaterial.new()
var _sparks := Trails.new()
var _dust := MultiMesh.new()
var _rock := MultiMesh.new()
var _count := 0
var shell_visible := false
var burst_visible := false

static func _rise(span: Vector3) -> float:
	return 1.85+.265*Vector2(span.x,span.z).length()

static func point_at(muzzle: Vector3, target: Vector3, u: float) -> Vector3:
	return muzzle.lerp(target,u)+Y*(_rise(target-muzzle)*4.*u*(1.-u))

static func _tangent(span: Vector3, u: float) -> Vector3:
	return span+Y*(_rise(span)*4.*(1.-2.*u))

static func angle_at(muzzle: Vector3, target: Vector3, u := 0.) -> float:
	var tangent := _tangent(target-muzzle,u)
	return atan2(tangent.y,Vector2(tangent.x,tangent.z).length())

# One shared mesh. Local +Z is the nose. A brass fuse, broad identification
# band and dark ogive keep the silhouette readable in a short slow-motion shot.
static func _build_round() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var alloy := StandardMaterial3D.new()
	alloy.vertex_color_use_as_albedo = true
	alloy.metallic = .42
	alloy.roughness = .34
	tool.set_material(alloy)
	var coat := Color("343c47")
	var steel := Color("8191a0")
	var band := Color("ff8515")
	var sections := [Vector2(-.27,.0),Vector2(-.27,.073),Vector2(-.246,.074),
		Vector2(-.204,.047),Vector2(-.125,.046),Vector2(-.042,.106),Vector2(.069,.106),
		Vector2(.133,.096),Vector2(.203,.073),Vector2(.261,.034),Vector2(.294,.022),Vector2(.294,0.)]
	var paint := [coat,band,steel,coat,steel,coat,band,coat,coat,band,steel]
	for i in paint.size():
		var a: Vector2 = sections[i]
		var b: Vector2 = sections[i+1]
		tool.set_color(paint[i])
		for k in 10:
			var p := Vector3.RIGHT.rotated(Vector3.BACK,k*TAU/10.)
			var q := p.rotated(Vector3.BACK,TAU/10.)
			var side := (p+q).normalized()
			tool.set_normal((side*(b.x-a.x)+Vector3.BACK*(a.y-b.y)).normalized())
			var base := Vector3.BACK*a.x
			var end := Vector3.BACK*b.x
			if a.y>0.:
				tool.add_vertex(base+p*a.y)
				tool.add_vertex(end+q*b.y)
				tool.add_vertex(base+q*a.y)
			if b.y>0.:
				tool.add_vertex(base+p*a.y)
				tool.add_vertex(end+p*b.y)
				tool.add_vertex(end+q*b.y)
	tool.index()
	return tool.commit()

func _batch(batch: MultiMesh, mesh: Mesh, count: int, data: bool) -> void:
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = data
	batch.use_colors = not data
	batch.mesh = mesh
	batch.instance_count = count
	batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func setup() -> void:
	if not _stone:
		_stone = PrismMesh.new()
		_stone.size = Vector3.ONE
		_stone.left_to_right = .32
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = .94
		_stone.material = mat
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = .061
		noise.fractal_octaves = 4
		var image := noise.get_image(192,192)
		image.generate_mipmaps()
		_grain = ImageTexture.create_from_image(image)
		var shader := ShaderMaterial.new()
		shader.shader = Cloud
		shader.render_priority = -1
		shader.set_shader_parameter("turbulence",_grain)
		_smoke = QuadMesh.new()
		_smoke.size = Vector2(2.,2.)
		_smoke.material = shader
	_shell.mesh = round_mesh()
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shell)
	var ground := PlaneMesh.new()
	ground.size = Vector2(4.64,4.64)
	_scorch.mesh = ground
	_paint.shader = Scar
	_paint.render_priority = -2
	_paint.set_shader_parameter("turbulence",_grain)
	_scorch.material_override = _paint
	_scorch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_scorch)
	add_child(_sparks)
	_sparks.setup(72)
	_batch(_dust,_smoke,68,true)
	_batch(_rock,_stone,STONES,false)
	for i in STONES:
		_rock.set_instance_color(i,Color("50352a").lerp(Color("b38964"),.46+.41*cos(i*8.9)))
	hide()

func _puff(at: Vector3, size: float, phase: float, age: float, heat: float, opacity: float) -> void:
	if age<0. or age>=1. or opacity<.003: return
	_dust.set_instance_transform(_count,Transform3D(Basis.from_scale(Vector3.ONE*size),at))
	_dust.set_instance_custom_data(_count,Color(phase,age,heat,opacity))
	_count += 1

func _vent(t: float, p: Vector3, dir: Vector3) -> void:
	var axis := Basis(Quaternion(Vector3.BACK,dir))
	if t<.104:
		var k := 1.-smoothstep(.013,.104,t)
		var length := .45+.91*k
		_sparks.glow(p+dir*.21,Vector3.ONE*.74,Color(GOLD,.84*k))
		_sparks.streak(p,p+dir*length,.271,Color(GOLD,k))
		_sparks.streak(p,p+dir*.77*length,.163,Color(HOT,k))
		for i in 7:
			var a := i*TAU/7.
			var jet := axis*Vector3(cos(a),sin(a),.64+.42*sin(3.*a))
			_sparks.streak(p+dir*.025,p+jet*(.19+.34*k),.103,Color(1.,.68,.15,k))
	for i in 10:
		var u := (t-.009*(i%4))/(.415+.023*i)
		if u<0. or u>=1.: continue
		var a := i*2.39996
		var flow := axis*Vector3(cos(a)*.34,sin(a)*.34,.53+.4*cos(4.3*a))
		var at := p+dir*.12+flow*(1.-pow(1.-u,4.))+Y*(.74*u*u)
		_puff(at,.165+.367*sqrt(u),a,u,1.-smoothstep(.0,.198,u),.58*(1.-smoothstep(.047,1.,u)))

func _flight(muzzle: Vector3, target: Vector3, u: float) -> void:
	var pos := point_at(muzzle,target,u)
	var span := target-muzzle
	var tangent := _tangent(span,u)
	var dir := tangent.normalized()
	_shell.transform = Transform3D(Basis(Quaternion(Vector3.BACK,dir)),pos)
	var du := minf(.13,1.52/maxf(1.,tangent.length()))
	var a := pos-dir*.25
	if u>du*.21:
		var b := point_at(muzzle,target,maxf(.0,u-du))
		_sparks.streak(a,b,.106,Color(GOLD,.88))
		_sparks.streak(a,a.lerp(b,.69),.047,Color(HOT,.92))
	_sparks.glow(a,Vector3.ONE*.193,GOLD)
	_sparks.glow(a,Vector3.ONE*.118,HOT)

func _detonate(t: float, p: Vector3, air: bool) -> void:
	var flash := 1.-smoothstep(.032,.204,t)
	var size := .92+1.07*smoothstep(.0,.109,t)
	var core := p+Y*(.19+.46*smoothstep(0.,.17,t))
	_sparks.glow(core,Vector3.ONE*size,Color(1.,.18,.015,flash))
	_sparks.glow(core,Vector3.ONE*size*.63,Color(HOT,flash))
	_sparks.glow(p+Y*.045,Vector3(2.67,.29,2.67),Color(1.,.4,.04,flash))
	# Fire and thick smoke rise in several overlapping lobes. A low bank
	# of cooler dust runs out over the ground ahead of the fireball.
	for i in 18:
		var a := i*2.39996
		var u := (t-.012*(i%6))/(1.03+.22*sin(3.8*a))
		if u<0. or u>=1.: continue
		var flow := 1.-pow(1.-u,5.)
		var dir := Vector3(cos(a),0.,sin(a))
		var at := p+dir*(.66+.33*cos(5.3*a))*flow
		at += Y*(.11+flow*(.86+.62*sin(7.*a))+1.34*u*u)+Vector3.RIGHT*(.39*u)
		var heat := 1.05-smoothstep(.048,.315+.094*cos(a*3.26),u)
		_puff(at,.26+.53*flow+.34*u,a,u,heat,.95*(1.-smoothstep(.32,1.,u)))
	for i in (0 if air else 29):
		var a := i*2.39996
		var u := (t-.015*(i%5))/(.62+.22*sin(a*3.15))
		if u<0. or u>=1.: continue
		var reach := (.12+2.61*(1.-pow(1.-u,4.)))*(.88+.24*cos(3.21*a))
		var spot := p+Vector3(cos(a)*reach,.072+.34*u+.15*sin(PI*u),sin(a)*reach)
		_puff(spot,.263+.45*sqrt(u)+.131*cos(a*3.8),a,u,-1.,.78*(1.-smoothstep(.17,1.,u)))
	for i in 26:
		var age := t-.006*(i%5)
		var life := .213+.044*(i%6)
		if age<0. or age>=life: continue
		var a := i*2.39996
		var velocity := Vector3(cos(a),.66+.51*sin(3.7*a),sin(a))*(11.8+4.4*sin(5.4*a))
		var drag := exp(-4.5*age)
		var head := p+velocity*((1.-drag)/4.5)+Y*(.09-4.905*age*age)
		if head.y<p.y: continue
		var tail := head-(velocity*drag-Y*9.81*age)*minf(.052,age)
		var burn := 1.-smoothstep(.25,1.,age/life)
		_sparks.streak(tail,head,.032+.042*burn,Color(GOLD,burn))
		_sparks.glow(head,Vector3.ONE*.084,Color(1.,.82,.42,burn))

func _ejecta(t: float, p: Vector3) -> void:
	# Each splinter returns to ground level, bounces once and comes to rest.
	_rock.visible_instance_count = STONES
	for i in STONES:
		var age := maxf(0.,t-.009*(i%4))
		var a := i*2.39996
		var flight := .38+.093*(i%8)
		var first := minf(age,flight)
		var bounce := clampf(age-flight,.0,.21*flight)
		var height := 4.905*(first*(flight-first)+bounce*(.21*flight-bounce))
		var run := (2.7+1.23*cos(a*3.84))*(first+bounce*.59)
		var extent := .112+.053*sin(7.4*a)
		extent *= smoothstep(0.,.027,age)*(1.-smoothstep(1.04,LIFE,t))
		var center := p+Vector3(cos(a)*run,height+.48*extent,sin(a)*run)
		var tilt := 16.*(first+.56*bounce)
		var axes := Basis(Y,a)*Basis(Vector3.RIGHT,tilt)*Basis(Vector3.BACK,tilt*.65)
		_rock.set_instance_transform(i,Transform3D(axes.scaled_local(Vector3(1.37,.85,1.)*extent),center))

func sample(age: float, muzzle: Vector3, target: Vector3, duration: float, hit := true, air := false) -> void:
	var impact := age-duration
	shell_visible = age>=0. and impact<0.
	burst_visible = hit and age>=0. and impact>=0. and impact<LIFE
	var vent := age>=0. and age<.657
	visible = shell_visible or burst_visible or vent
	_shell.visible = shell_visible
	_scorch.visible = burst_visible and not air
	_rock.visible_instance_count = 0
	_count = 0
	_sparks.begin()
	if vent: _vent(age,muzzle,_tangent(target-muzzle,0.).normalized())
	if shell_visible: _flight(muzzle,target,age/duration)
	if burst_visible:
		_scorch.position = target+Y*.018
		_paint.set_shader_parameter("age",impact)
		_detonate(impact,target,air)
		if not air: _ejecta(impact,target)
	_sparks.finish()
	_dust.visible_instance_count = _count

static func round_mesh() -> ArrayMesh:
	if not _round: _round = _build_round()
	return _round
