extends Node3D
## One short, low-arc concussive round. The native shot owns flight time and
## impact. All poses, including the wake, can be sampled after a camera cut.
const Trails := preload("res://scripts/visuals/ground_trails.gd")
const Smoke := preload("res://scripts/visuals/assault/breaker_smoke.gdshader")
const LIFE := .38
const ORANGE := Color(1.,.33,.035)
const HOT := Color(1.,.91,.62)
const UP := Vector3.UP
const NOSE := Vector3.BACK
const WAKE := 6
const PUFFS := 5
static var _grenade: ArrayMesh
static var _plume: QuadMesh
var _shell := MeshInstance3D.new()
var _trails := Trails.new()
var _smoke := MultiMesh.new()
var _used := 0
var shell_visible := false
var burst_visible := false

# Broad copper driving bands, dark recessed skirt, short fuse.
static func _build_shell() -> ArrayMesh:
	var body := Color("262530")
	var copper := Color("bd6838")
	var band := Color("ff971a")
	var profile := [Vector2(-.19,0.),Vector2(-.19,.101),Vector2(-.156,.108),
			Vector2(-.132,.089),Vector2(-.105,.108),Vector2(.04,.108),
			Vector2(.09,.108),Vector2(.16,.073),Vector2(.18,.04),Vector2(.18,0.)]
	var paint := [body,copper,body,copper,body,band,body,copper,band]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = .48
	mat.roughness = .33
	tool.set_material(mat)
	for i in paint.size():
		tool.set_color(paint[i])
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[i+1]
		for k in 8:
			var p := Vector3.RIGHT.rotated(NOSE,k*TAU/8.)
			var q := p.rotated(NOSE,TAU/8.)
			var radial := (p+q).normalized()
			tool.set_normal((radial*(b.x-a.x)+NOSE*(a.y-b.y)).normalized())
			var back := NOSE*a.x
			var front := NOSE*b.x
			if a.y>0.:
				tool.add_vertex(back+p*a.y)
				tool.add_vertex(front+q*b.y)
				tool.add_vertex(back+q*a.y)
			if b.y>0.:
				tool.add_vertex(back+p*a.y)
				tool.add_vertex(front+p*b.y)
				tool.add_vertex(front+q*b.y)
	tool.index()
	return tool.commit()

func setup() -> void:
	if not _grenade:
		_grenade = _build_shell()
		var noise := FastNoiseLite.new()
		noise.frequency = .16
		var image := noise.get_image(96,96)
		image.generate_mipmaps()
		var mat := ShaderMaterial.new()
		mat.shader = Smoke
		mat.render_priority = -1
		mat.set_shader_parameter("noise_map",ImageTexture.create_from_image(image))
		_plume = QuadMesh.new()
		_plume.size = Vector2(2.,2.)
		_plume.material = mat
	_shell.mesh = _grenade
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shell)
	add_child(_trails)
	_trails.setup(40)
	var clouds := MultiMeshInstance3D.new()
	_smoke.transform_format = MultiMesh.TRANSFORM_3D
	_smoke.use_custom_data = true
	_smoke.mesh = _plume
	_smoke.instance_count = WAKE+PUFFS
	_smoke.visible_instance_count = 0
	clouds.multimesh = _smoke
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(clouds)
	hide()

func _puff(pos: Vector3, width: float, phase: float, u: float, opacity: float) -> void:
	_smoke.set_instance_transform(_used,Transform3D(Basis.from_scale(Vector3.ONE*width),pos))
	_smoke.set_instance_custom_data(_used,Color(phase,u,1.-u,opacity))
	_used += 1

static func point_at(start: Vector3, target: Vector3, u: float) -> Vector3:
	var ground := Vector2(target.x-start.x,target.z-start.z).length()
	return start.lerp(target,u)+UP*(.21*ground*u*(1.-u))

func _flight(start: Vector3, target: Vector3, u: float) -> void:
	var pos := point_at(start,target,u)
	var span := target-start
	var tangent := span+UP*(.21*Vector2(span.x,span.z).length()*(1.-2.*u))
	var dir := tangent.normalized() if tangent.length_squared()>.000001 else NOSE
	_shell.transform = Transform3D(Basis(Quaternion(NOSE,dir))*Basis(NOSE,span.length()*u*3.),pos)
	_trails.glow(pos+dir*.183,Vector3.ONE*.092,HOT)
	var tail := pos-dir*.17
	var length := minf(1.06,pos.distance_to(start)-.17)
	if length<=0.: return
	_trails.glow(tail,Vector3.ONE*.19,ORANGE)
	_trails.streak(tail,tail-dir*length,.115,ORANGE)
	_trails.streak(tail,tail-dir*length*.62,.054,HOT)

# Keep each puff at its emission point. The last few disperse after impact.
func _wake(age: float, start: Vector3, target: Vector3, duration: float) -> void:
	const GAP := .012
	var newest := floori(age/GAP)
	for i in WAKE:
		var n := newest-i
		if n<1: break
		var emitted := n*GAP
		if emitted>=duration: continue
		var u := (age-emitted)/(WAKE*GAP)
		var pos := point_at(start,target,emitted/duration)
		pos += Vector3(.037*sin(n*4.),.093,.042*cos(n*3.))*u
		_puff(pos,.063+.131*u,n*2.4,u,.37*(1.-u))

func _impact(t: float, target: Vector3, slow: bool) -> void:
	var u := clampf(t/.26,0.,1.)
	var spread := 1.-pow(1.-u,3.)
	var p := target+UP*(.08+.16*spread)
	var flash := 1.-smoothstep(.028,.153,t)
	_trails.glow(p,Vector3.ONE*(.52+.26*spread),Color(ORANGE,flash))
	_trails.glow(p,Vector3.ONE*(.34+.12*spread),Color(HOT,flash))
	for i in PUFFS:
		var a := i*2.4
		var age := t/LIFE
		var offset := Vector3(.25*cos(a),.18+.13*sin(2.*a),.25*sin(a))
		_puff(p+offset*spread+UP*.31*age,.137+.234*spread,a,age,.54*(1.-smoothstep(.09,1.,age)))
	if u>=1.: return
	var fade := 1.-smoothstep(.12,.98,u)
	for i in 7:
		var a := i*2.4
		var ray := Vector3(cos(a),.23+.52*absf(sin(2.*a)),sin(a))
		var tip := p+ray*(.08+(.52+.19*sin(4.*a))*spread)-UP*.29*u*u
		_trails.streak(tip-ray*.21*(1.-u),tip,.049,Color(1.,.63,.16,fade))

	# Broken pressure front. No persistent circle or ground decal.
	var center := Vector3(target.x,.064,target.z)
	var radius := .165+.90*spread
	for i in 6:
		var a := TAU*i/6.+.18*u
		var edge := Vector3.RIGHT.rotated(UP,a)*radius
		var step := Basis(UP,.225+.036*sin(i*4.))
		for k in 3:
			var next := step*edge
			_trails.streak(center+edge,center+next,.068-.022*u,Color(1.,.65,.21,.84*fade))
			edge = next
		if slow and i%2==0:
			var pivot := center+edge
			for k in 3:
				var next := pivot-edge*.21+UP*(.14+.078*sin(62.*t+i+k))
				next += UP.cross(edge)*(.13 if k%2==0 else -.17)
				_trails.streak(pivot,next,.055,Color(.22,.86,1.,fade))
				pivot = next

func sample(age: float, start: Vector3, target: Vector3, duration: float, hit := true, slow := false) -> void:
	var t := age-duration
	shell_visible = age>=0. and t<0.
	burst_visible = hit and age>=0. and t>=0. and t<LIFE
	visible = shell_visible or burst_visible
	_shell.visible = shell_visible
	_used = 0
	_trails.begin()
	if shell_visible: _flight(start,target,age/duration)
	if visible and t<.072: _wake(age,start,target,duration)
	if burst_visible: _impact(t,target,slow)
	_smoke.visible_instance_count = _used
	_trails.finish()
