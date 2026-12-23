extends Node3D
## +Z faces the red visor on the scan. All external positions use +X forward.
const Model = preload("res://assets/models/widow_mine/widow_mine_rig.glb")
const Hull = preload("res://scripts/visuals/widow_mine_hull.gdshader")
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const UNIT := .417
const DEATH_TIME := 1.08
const GOLDEN := 2.399963
const TUBE := Vector3(0., .51, -.056)

static var _stone: SphereMesh
static var _plate: BoxMesh
var _frame: Node3D
var _rig: Skeleton3D
var _bones := {}
var _paint := ShaderMaterial.new()
var _rocks := MultiMesh.new()
var _lights := Trails.new()
var _hatches := MultiMesh.new()
var _phase := 0.
var _tip := Vector3.ZERO


func setup(seed_value: int = 0) -> void:
	if _frame:
		return
	_phase = fposmod(seed_value*GOLDEN, TAU)
	_frame = Model.instantiate()
	add_child(_frame)
	_rig = _frame.get_node("Skeleton3D")
	for i in _rig.get_bone_count():
		_bones[_rig.get_bone_name(i)] = i
	var shell := _rig.get_node("Carapace") as MeshInstance3D
	shell.extra_cull_margin = 3.
	var base := shell.get_active_material(0) as BaseMaterial3D
	_paint.shader = Hull
	_paint.set_shader_parameter("paint", base.albedo_texture)
	_paint.set_shader_parameter("finish", base.roughness_texture)
	_paint.set_shader_parameter("relief", base.normal_texture)
	_paint.set_shader_parameter("seed", _phase)
	shell.material_override = _paint
	if not _stone:
		_stone = SphereMesh.new()
		_stone.radial_segments = 5
		_stone.rings = 2
		var dirt := StandardMaterial3D.new()
		dirt.vertex_color_use_as_albedo = true
		dirt.roughness = .98
		_stone.material = dirt
		_plate = BoxMesh.new()
		var steel := StandardMaterial3D.new()
		steel.vertex_color_use_as_albedo = true
		steel.metallic = .55
		steel.roughness = .42
		_plate.material = steel
	_pool(_rocks, _stone, 40)
	add_child(_lights)
	_lights.setup(22)
	_pool(_hatches, _plate, 4)
	sample(0.,0.,0.,0.)


func _pool(pool: MultiMesh, mesh: Mesh, count: int) -> void:
	pool.transform_format = MultiMesh.TRANSFORM_3D
	pool.use_colors = true
	pool.mesh = mesh
	pool.instance_count = count
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = pool
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)


func muzzle() -> Vector3:
	return _tip


func _bend(joint: String, angles: Vector3, shift := Vector3.ZERO) -> void:
	var id: int = _bones[joint]
	_rig.set_bone_pose_rotation(id, Quaternion.from_euler(angles))
	_rig.set_bone_pose_position(id, _rig.get_bone_rest(id).origin + shift)


func _glow(at: Vector3, size: Vector3, color: Color, tilt := Basis.IDENTITY) -> void:
	_lights.glow(at, size * .5, color, tilt)


func _earth(deploy: float, age: float) -> void:
	# Loose earth settles at the end of the dig. Only the launch head remains.
	var rim := smoothstep(.24,.68,deploy)*(1.-smoothstep(.74,1.,deploy))*(1.-smoothstep(.33,1.,age))
	var count := 0
	if rim > .001:
		for i in 19:
			var a := _phase+TAU*i/19.+.071*sin(i*GOLDEN)
			var r := .241+.019*sin(11.*a)
			var size := Vector3(.146,.076,.128)*(.82+.32*sin(a*7.))*rim
			var at := Vector3(cos(a)*r,.002,sin(a)*r)
			_rocks.set_instance_transform(count,Transform3D(Basis(Vector3.UP,-a+.3).scaled_local(size),at))
			_rocks.set_instance_color(count,Color(.32,.24,.19)*(.88+.21*sin(5.*a)))
			count += 1
	if (age < 0. and deploy > .05 and deploy < .99) or (age >= 0. and age < .73):
		for i in 21:
			var a := _phase+i*GOLDEN
			var j := .5+.5*cos(a*8.)
			var u := (deploy-.07-.33*j)/(.54+.04*j) if age < 0. else (age-.06*j)/(.47+.18*j)
			if u <= 0. or u >= 1.:
				continue
			var r := .19+(.17+.19*j)*u
			var y := (.55+.43*j)*u*(1.-u)
			if age >= 0.:
				y *= 1.+1.1*deploy
				r *= 1.37
			var at := Vector3(r*cos(a),y,r*sin(a))
			var size := Vector3(.059,.044,.072)*sin(PI*u)*(.6+j*.46)
			var spin := Basis.from_euler(Vector3(a+8.*u,-a,3.*u))
			_rocks.set_instance_transform(count,Transform3D(spin.scaled_local(size),at))
			_rocks.set_instance_color(count,Color(.41,.32,.24)*(.7+.43*j))
			count += 1
	_rocks.visible_instance_count = count


func _launcher(tube: Transform3D, opened: float, flare: float, age: float) -> void:
	_tip = tube * (TUBE+Vector3.UP*.05)
	_hatches.visible_instance_count = 0 if age >= .04 else 4
	if age < .04:
		for i in 2:
			var side := float(2*i-1)
			var hinge := Transform3D(Basis(Vector3.BACK,-side*opened*1.29),
					TUBE + Vector3(side*(.128+opened*.024),.012,0.))
			# Split cap opens around two hinges on the outer rim of the silo.
			var leaf := tube*hinge*Transform3D(Basis.IDENTITY,Vector3(-side*.06,0.,0.))
			_hatches.set_instance_transform(2*i, leaf.scaled_local(Vector3(.116,.038,.221)))
			_hatches.set_instance_color(2*i,Color(.35,.39,.44))
			var stripe := leaf*Transform3D(Basis.IDENTITY,Vector3(-side*.039,.021,0.))
			_hatches.set_instance_transform(2*i+1,stripe.scaled_local(Vector3(.02,.012,.20)))
			_hatches.set_instance_color(2*i+1,Color(.96,.58,.072))
		if opened > 0.:
			_glow(_tip,Vector3.ONE*.185,Color(1.,.037,.006,opened))
			_glow(_tip,Vector3.ONE*.065,Color(1.,.56,.41,opened))
	if flare > 0.:
		_glow(_tip+Vector3.UP*.055, Vector3(.44,.62,.44)*flare,Color(1.,.26,.03))
		_glow(_tip+Vector3.UP*.113, Vector3(.19,.45,.19)*flare,Color(1.,.95,.61))


func _blast(age: float, underground: float) -> void:
	var c := Vector3.UP*lerpf(.315,.064,underground)
	var bloom := smoothstep(0.,.057,age)*(1.-smoothstep(.081,.39,age))
	_glow(c,Vector3(.99,.87+.33*underground,.99)*bloom,Color(1.,.25,.02))
	_glow(c,Vector3(.54,.56,.54)*bloom,Color(1.,.96,.68))
	for i in 18:
		var a := _phase+i*GOLDEN
		var u := age/(.48+.18*sin(7.*a))
		if u >= 1.:
			continue
		var dir := Vector3(cos(a),.72+.64*sin(4.*a)+underground,sin(a)).normalized()
		var at := c+dir*(.53+.22*sin(9.*a))*(1.-exp(-5.*u))-Vector3.UP*u*u*.47
		if at.y > 0.:
			_glow(at,Vector3(.03,.2,.03)*(1.-u),Color(1.,.48,.05),Basis(Quaternion(Vector3.UP,dir)))


func sample(time: float, heading: float, distance: float, moving: float,
		attack_age: float = INF, death_age: float = INF, turn: float = 0.,
		deployed: float = 0.) -> void:
	var age := death_age if is_finite(death_age) and death_age >= 0. else -1.
	visible = age < DEATH_TIME
	if not visible:
		return
	var dig := clampf(deployed,0.,1.)
	var sinking := smoothstep(.16,.926,dig)
	var tuck := smoothstep(.08,.75,dig)
	var gait := clampf(moving,0.,1.)*(1.-tuck)
	var phase := distance*(TAU/.49)+_phase
	var sweep := sin((time-maxf(age,0.))*3.9+_phase)
	var shake := sin(dig*PI)*sin(dig*TAU*4.)
	var open := 0.
	var flare := 0.
	if is_finite(attack_age) and age < 0.:
		open = smoothstep(-.2,-.025,attack_age)*(1.-smoothstep(.14,.43,attack_age))
		flare = smoothstep(-.006,.0,attack_age)*(1.-smoothstep(.032,.168,attack_age))
	var y := .816 + .033*absf(sin(phase))*gait + .018*sweep*(1.-tuck)
	y += .047*shake - 1.081*sinking - .048*flare
	_frame.transform = Transform3D(Basis(Vector3.UP,PI*.5-heading+.052*shake).scaled(Vector3.ONE*UNIT),Vector3.UP*y*UNIT)
	var roll := -.065*clampf(turn,-1.,1.)*(1.-tuck)+.034*cos(phase)*gait
	_bend("Hull",Vector3(.021*sweep*(1.-tuck)+.033*shake,0.,roll))
	_bend("Tube",Vector3.ZERO,Vector3.UP*(.082*sinking+.119*open-.061*flare))
	for side in [-1.,1.]:
		var suffix := "L" if side < 0. else "R"
		_bend("Fin"+suffix,Vector3(-.95*tuck+.45*open,0.,-side*(.039*sweep+.12*open)))
		for row in [-1.,1.]:
			var key := ("F" if row > 0. else "B")+suffix
			var cycle: float = side*row
			var lift := maxf(0.,sin(phase)*cycle)*gait
			var stride := -cos(phase)*cycle*gait
			var joint := Vector3(-row*(.21*lift+.39*tuck), -.27*stride*side, side*(.21*lift+.39*tuck))
			var travel := Vector3(-.147*side*tuck,.043*lift-.117*tuck,.152*stride-.138*row*tuck)
			_bend("Hip"+key,joint,travel)
			_bend("Claw"+key,Vector3(.19*row*lift+.23*row*tuck,0.,-side*(.14*lift+.23*tuck)))
	var tube_id: int = _bones["Tube"]
	var socket := _frame.transform*_rig.get_bone_global_pose(tube_id)
	socket = socket.translated_local(-_rig.get_bone_rest(tube_id).origin)
	_lights.begin()
	_launcher(socket,open,flare,age)
	if age >= 0.:
		_blast(age,dig)
	_lights.finish()
	_earth(dig,age)
	_paint.set_shader_parameter("soil",-y)
	_paint.set_shader_parameter("buried",dig)
	_paint.set_shader_parameter("age",age)
	_paint.set_shader_parameter("ignition",flare)
