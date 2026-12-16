extends Node3D
## A detached visual. Takes the actual insect at removal, including its
## last pose. The entire animation uses an explicit clock, even the fire.
const Insect = preload("res://scripts/visuals/broodling_actor.gd")
const Shell = preload("res://scripts/visuals/broodling_remains.gdshader")
const Fire = preload("res://scripts/visuals/broodling_fire.gdshader")
enum { BURST, BURN, WITHER }
const DURATIONS := [1.0, 1.46, 0.97]
const GOLD := 2.399963
static var _bead: SphereMesh
static var _plume: QuadMesh
var kind: int
var _body: Insect
var _coat := ShaderMaterial.new()
var _phase: float
var _rest: Transform3D
var _rotations: Array[Quaternion] = []
var _drops: MultiMesh
var _flames: MultiMesh

func duration() -> float:
	return DURATIONS[kind]

func setup(larva: Insect, feet: Vector3, heading: float, cause: int, seed_value: int) -> void:
	kind = cause
	position = feet
	rotation.y = PI*0.5-heading
	_phase = fposmod(seed_value*GOLD,TAU)
	_body = larva
	# The flight and the ground layer both use cell coordinates.
	_rest = transform.affine_inverse()*larva.transform
	_rest.origin = _rest.origin.limit_length(.22)
	larva.reparent(self,false)
	larva.show()
	var surface := larva._surface
	var paint := surface.get_active_material(0) as BaseMaterial3D
	_coat.shader = Shell
	_coat.set_shader_parameter("kind",kind)
	_coat.set_shader_parameter("phase",_phase)
	_coat.set_shader_parameter("shell",paint.albedo_texture)
	surface.material_override = _coat
	if kind == BURST:
		surface.extra_cull_margin = 1.7
	else:
		for i in larva._rig.get_bone_count():
			_rotations.append(larva._rig.get_bone_pose_rotation(i))
	if kind != WITHER:
		_drops = _batch(_particle(),36 if kind == BURST else 18)
	if kind == BURN:
		if not _plume:
			_plume = QuadMesh.new()
			_plume.material = ShaderMaterial.new()
			_plume.material.shader = Fire
		_flames = _batch(_plume,16)
	sample(0.0)

static func _particle() -> SphereMesh:
	if not _bead:
		_bead = SphereMesh.new()
		_bead.radius = 1.0
		_bead.height = 2.0
		_bead.radial_segments = 6
		_bead.rings = 3
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = .32
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bead.material = mat
	return _bead

func _batch(mesh: Mesh, count: int) -> MultiMesh:
	var bank := MultiMesh.new()
	bank.transform_format = MultiMesh.TRANSFORM_3D
	bank.use_colors = true
	bank.mesh = mesh
	bank.instance_count = count
	bank.custom_aabb = AABB(Vector3(-1,-.2,-1),Vector3(2,1.4,2))
	var node := MultiMeshInstance3D.new()
	node.multimesh = bank
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return bank

func sample(age: float) -> void:
	visible = age >= 0.0 and age < duration()
	if not visible:
		return
	_coat.set_shader_parameter("age",age)
	if kind == BURST:
		_body.transform = _rest.interpolate_with(Transform3D(Basis.IDENTITY,Vector3.UP*Insect.CENTER_HEIGHT),smoothstep(0.0,.16,age))
		_spray(age)
		return
	_body.collapse(age, kind == BURN)
	var blend := smoothstep(0.0,.108,age)
	if blend < 1.0:
		for i in _rotations.size():
			var local := _body._rig.get_bone_pose_rotation(i)
			_body._rig.set_bone_pose_rotation(i,_rotations[i].slerp(local,blend))
	var size: Vector3
	if kind == BURN:
		var wilt := smoothstep(.13,.61,age)
		size = Vector3(1.-.16*wilt,1.-.42*wilt,1.-.2*wilt)
		_burn(age)
	else:
		# A last contraction pulls the limbs in before the husk dries flat.
		var fold := smoothstep(.08,.61,age)
		var breath := .08*sin(25.*age)*smoothstep(0.,.067,age)*(1.-smoothstep(.09,.35,age))
		size = Vector3(1.-.31*fold,1.-.77*fold+breath,1.-.49*fold)
		size *= maxf(.001,1.-smoothstep(.55,.965,age))
	var sag := Basis(Vector3.BACK,.22*smoothstep(.13,.42,age))
	var target := Transform3D(sag.scaled(size),Vector3.UP*Insect.CENTER_HEIGHT*size.y)
	_body.transform = _rest.interpolate_with(target,blend)

func _spray(age: float) -> void:
	var count := 0
	for i in _drops.instance_count:
		var k := i%3
		var a := _phase+floori(i/3.)*GOLD+.034*k
		var t := age-.024-.009*k-.014*cos(21.*a)
		var width := (.016+.008*sin(4.7*a))*(1.-.22*k)*(1.-smoothstep(.37+.24*sin(9.*a),.97,t))
		if t <= 0.0 or width < .0004:
			continue
		var dir := Vector3(cos(a),0,sin(a))
		var speed := (.94+.76*sin(5.*a))*(1.-.23*k)
		var flight := (speed+sqrt(speed*speed+1.96))/9.8
		var u := minf(t,flight)
		var horizontal := (1.53+.5*cos(19.*a))*(1.-.21*k)
		var pos := dir*(.045+u*horizontal)+Vector3.UP*(.104+speed*u-4.9*u*u)
		var color := Color("600927").lerp(Color("e73243"),.48+.4*cos(7.*a))
		var axes: Basis
		if t < flight:
			var velocity := dir*horizontal+Vector3.UP*(speed-9.8*t)
			axes = Basis(Quaternion(Vector3.UP,velocity.normalized())).scaled_local(Vector3(1.,2.5+.56*k,1.))
		else:
			axes = Basis(Vector3.UP,-a).scaled_local(Vector3(2.5,.21,1.49))
			color = color.darkened(.53)
		_drops.set_instance_transform(count,Transform3D(axes.scaled(Vector3.ONE*width),pos))
		_drops.set_instance_color(count,color)
		count += 1
	_drops.visible_instance_count = count

func _burn(age: float) -> void:
	var count := 0
	for i in _flames.instance_count:
		var smoke := i >= 9
		var a := _phase+i*GOLD
		var t := age-(.17+.049*(i-9) if smoke else .055*(1.-sin(a)))
		var u := t/(.73+.15*cos(9.*a) if smoke else .44+.094*sin(9.*a))
		if u <= 0.0 or u >= 1.0:
			continue
		var size: Vector2
		var pos := Vector3(.134*cos(a),.085,.154*sin(a))
		var opacity: float
		if smoke:
			pos += Vector3(.11*u,.077+.32*u,u*.1)
			size = Vector2.ONE*(.14+.36*u)
			opacity = .68*smoothstep(0.,.21,u)*(1.-smoothstep(.19,1.,u))
		else:
			var pulse := .71+.26*sin(i+37.*t)
			size = Vector2(.178+.054*sin(3.*a),.347*pulse)*(1.-.61*u)
			pos.y += .31*size.y
			opacity = .79*smoothstep(0.,.13,u)*(1.-smoothstep(.32,1.,u))
		_flames.set_instance_transform(count,Transform3D(Basis.from_scale(Vector3(size.x,size.y,1.)),pos))
		_flames.set_instance_color(count,Color(t,1. if smoke else 0.,0.,opacity))
		count += 1
	_flames.visible_instance_count = count
	count = 0
	for i in _drops.instance_count:
		var a := _phase+i*GOLD
		var t := age-.016*i
		var u := t/(.49+.21*sin(17.*a))
		if u <= 0.0 or u >= 1.0:
			continue
		var extent := .006*(1.-smoothstep(.31,1.,u))
		var pos := Vector3(.16*cos(a),.09,.14*sin(a))*(1.+u*.9)
		pos += Vector3(.09*t,t*(.53+.26*cos(12.*a)),.035*sin(19.*t+a))
		_drops.set_instance_transform(count,Transform3D(Basis.from_scale(Vector3(1.,2.3,1.)*extent),pos))
		_drops.set_instance_color(count,Color("ff6516").lerp(Color("fff592"),.5+.5*sin(19.*t+a)))
		count += 1
	_drops.visible_instance_count = count
