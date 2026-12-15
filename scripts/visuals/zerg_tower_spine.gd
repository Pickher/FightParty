extends RefCounted
## The launch socket, sliding hook and detachable upper half of one spine.
const Shell = preload("res://scripts/visuals/zerg_tower_chitin.gdshader")
const UP := Vector3.UP

var neck: MeshInstance3D
var cyst: MeshInstance3D
var lip: MeshInstance3D
var _lip_rest: Vector3
var _front: Vector3
var _normal: Vector3
var _size: float
var _hook_skin: ShaderMaterial
var _dry_skin: ShaderMaterial
var _brood: ShaderMaterial
var _pivot: Vector3
var _sweep: float

# Snapshot the loaded or partially reloading spine at death. After the break
# the upper neck pivots about its mass, independent of the sinking tower.
var _break_at: float
var _start: Basis
var _base_joint: Transform3D
var _direction: Vector3
var _roll: float
var _release: Transform3D
var _center: Vector3
var _displacement: Vector3
var _axis: Vector3
var _flight: float
var _shadow: MeshInstance3D
var _landed := false
var _severed := false

func bind(stem: MeshInstance3D, id: String) -> MeshInstance3D:
	neck = stem.get_node_or_null(id+"Neck")
	cyst = stem.get_node_or_null(id+"Cyst")
	if not (neck and cyst):
		return null
	var head := neck.get_node_or_null(id+"Head") as MeshInstance3D
	if not head:
		return null
	lip = head.get_node_or_null(id+"Lip")
	if not lip:
		return null
	cyst.hide()
	_lip_rest = lip.position
	_front = Vector3(lip.position.x, 0, lip.position.z).normalized()
	_normal = (_front - UP*0.30).normalized()
	_size = absf(lip.position.dot(_front))/0.65
	return head

func _surface(node: MeshInstance3D) -> ShaderMaterial:
	var standard := node.mesh.surface_get_material(0) as BaseMaterial3D
	var skin := ShaderMaterial.new()
	skin.shader = Shell
	skin.set_shader_parameter("paint", standard.albedo_texture)
	skin.set_shader_parameter("relief", standard.normal_texture)
	skin.set_shader_parameter("finish", standard.roughness_texture)
	skin.set_shader_parameter("light_map", standard.emission_texture)
	return skin

func set_arc(tip: Vector3, socket: Vector3) -> void:
	# The authored centreline is a near-circular hook. Find the virtual
	# centre below its root, then wind the point just behind the mouth.
	_pivot = -UP*0.751*_size
	var gate := _lip_rest - socket - _normal * 0.087 * _size
	_sweep = (tip-_pivot).signed_angle_to(gate-_pivot, _front.cross(UP))

func feed(needle: MeshInstance3D, socket: Vector3, age: float, growth: float) -> void:
	var time := minf(age, (growth-0.35)*0.76)
	needle.visible = time > 0.051
	if time >= 0.35 or not needle.visible:
		needle.transform = Transform3D(Basis.IDENTITY, socket)
		needle.material_override = null
	else:
		if not _hook_skin:
			_hook_skin = _surface(needle)
		# A short initial extrusion, a stronger push, and a small seating recoil.
		var feed_amount := 0.24*smoothstep(0.05, 0.165, time) + 0.79*smoothstep(0.125, 0.289, time)
		feed_amount -= 0.03*smoothstep(0.289, 0.35, time)
		var turn := Basis(_front.cross(UP), _sweep*(1.0-feed_amount))
		var root := socket + _pivot - turn*_pivot
		needle.transform = Transform3D(turn, root)
		var n := turn.transposed()*_normal
		var d := (root-_lip_rest).dot(_normal) + 0.090*_size
		_hook_skin.set_shader_parameter("mouth", Vector4(n.x, n.y, n.z, d))
		needle.material_override = _hook_skin

	var close := smoothstep(0.0, 0.05, time) * (1.0 - smoothstep(0.055, 0.161, time))
	var push := smoothstep(0.107, 0.247, time) * (1.0 - smoothstep(0.247, 0.347, time))
	var radius := 1.0 - 0.24*close + 0.19*push
	lip.position = _lip_rest + _normal*_size*(0.041*push-0.019*close)
	var frame := Basis(Quaternion(UP, _normal))
	lip.basis = frame.scaled_local(Vector3(radius, 1.0+0.14*close, radius))*frame.transposed()


func prepare_break(stem: MeshInstance3D, at: float) -> void:
	_break_at = at
	_start = stem.basis
	_base_joint = neck.transform
	# Flank arms tear out sideways. The tallest arm pitches out over the front.
	var side := signf(stem.position.z)
	_direction = Vector3(1, 0, 0.08)
	if not is_zero_approx(side):
		_direction = Vector3(-0.52 if side < 0 else -0.17, 0, side)
	_direction = _direction.normalized()
	_roll = 1.0 if side <= 0 else -1.0
	_flight = 0.72 if is_zero_approx(side) else 0.59

func break_away(t: float, stem: MeshInstance3D, head: MeshInstance3D, needle: MeshInstance3D,
		actor: Node3D, effects: Node3D) -> void:
	if not _severed:
		if not stem.visible:
			return
		# Inflate the cyst inside the seam. The socket gives way before the
		# release, leaving the plates and the needle attached to the upper part.
		var pressure := smoothstep(_break_at-0.29, _break_at, t)
		var strain := smoothstep(_break_at-0.15, _break_at, t)
		var tremor := sin(minf(_break_at, t)*67.0)*0.039*pressure
		var girth := 1.0 + pressure*0.062
		stem.basis = _start.scaled_local(Vector3(girth, 1.0-0.116*pressure, girth))
		cyst.visible = pressure > 0.06
		if cyst.visible:
			if not _brood:
				_brood = _surface(cyst)
				cyst.material_override = _brood
			_brood.set_shader_parameter("pressure", 1.5*strain*strain)
		cyst.position = _base_joint.origin + (_front*0.089 + UP*0.052)*pressure*_size
		cyst.scale = Vector3(0.98, 0.98, 1.0) * (1.0+2.14*pressure+tremor)
		neck.position = _base_joint.origin + UP*(0.12*strain*_size)
		neck.basis = Basis(_front.cross(UP), 0.21*strain+tremor)
		if t < _break_at:
			return
		cyst.hide()
		_severed = true
		_release = stem.transform * neck.transform
		neck.reparent(actor, false)
		_shadow = _contact_shadow(actor)
		_center = head.transform * ((_front*0.167 + UP*0.14)*_size)
		_axis = (_release.basis * _front).normalized()
		# The upper segment lands on its cheek, with the ivory hook on its side.
		var roll := _turn(1.0) * _release.basis
		var landing_y := - (roll*(head.position-_center)).y + 0.371*_size
		_displacement = _direction * (1.06 + 0.43*_size)
		_displacement.y = landing_y - (_release*_center).y
		effects.burst_neck(stem.transform*cyst.position, (_direction+UP*0.55).normalized(), _size)
	var age := t - _break_at
	var stump := smoothstep(0.0, 0.62, age)
	stem.basis = _start.scaled_local(Vector3(1.0, 0.88, 1.0) * (1.0-0.985*stump))
	stem.visible = stump < 1.0
	var u := clampf(age/_flight, 0.0, 1.0)
	var contact := age-_flight
	var skip := sin(PI*clampf(contact/0.188, 0.0, 1.0))
	var skid := 1.0 - pow(1.0-clampf(contact/0.24, 0.0, 1.0), 2)
	var center := _release * _center + _displacement*u
	center += UP * (4*u*(1.0-u)*(0.53+0.53*_size) + 0.119*skip*_size)
	center += _direction*skid*0.18
	var spin := _turn(u + skip*0.10) * _release.basis
	neck.transform = Transform3D(spin, center - spin*_center)
	if not _landed and age >= _flight:
		_landed = true
		effects.land_neck(_release * _center + _displacement, _size)
	var decay := smoothstep(0.94, 1.59, age)
	var proximity := 1.0-smoothstep(0.24*_size, 1.55, center.y)
	_shadow.position = Vector3(center.x, 0.012, center.z)
	_shadow.rotation.y = atan2(-spin.x.z, spin.x.x)
	_shadow.scale = Vector3(1.95, 1, 1.06) * (_size*(1.22-0.24*proximity))
	(_shadow.material_override as StandardMaterial3D).albedo_color.a = proximity*(1.0-decay)
	_shadow.visible = decay < 1.0
	if decay > 0.0:
		_weather(head, needle, decay)
	neck.visible = decay < 1.0

func _turn(u: float) -> Basis:
	var roll := Basis(_axis, _roll * 1.55 * u)
	var yaw := Basis(UP, -_roll * 1.17 * u)
	return yaw * roll

func _weather(head: MeshInstance3D, needle: MeshInstance3D, decay: float) -> void:
	if not _dry_skin:
		_dry_skin = _surface(neck)
		for piece in [neck, head, lip]:
			piece.material_override = _dry_skin
		if not needle.material_override:
			needle.material_override = _dry_skin
	_dry_skin.set_shader_parameter("decay", decay)
	# If death interrupted feeding, preserve the partially exposed hook.
	if needle.material_override == _hook_skin:
		_hook_skin.set_shader_parameter("decay", decay)

# The project uses an unshadowed overhead view. A soft contact mark keeps a
# thrown piece readable as it rises, lands and skids along the ground.
static var _mark: PlaneMesh

static func _contact_shadow(actor: Node3D) -> MeshInstance3D:
	if not _mark:
		var tex := GradientTexture2D.new()
		tex.width = 64
		tex.height = 64
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.gradient = Gradient.new()
		tex.gradient.offsets = PackedFloat32Array([0.0, 0.46, 1.0])
		tex.gradient.colors = PackedColorArray([Color("10081aee"), Color("14081aad"), Color("13091600")])
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = tex
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.render_priority = -6
		_mark = PlaneMesh.new()
		_mark.size = Vector2.ONE
		_mark.material = mat
	var shadow := MeshInstance3D.new()
	shadow.mesh = _mark
	shadow.material_override = _mark.material.duplicate()
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	actor.add_child(shadow)
	return shadow
