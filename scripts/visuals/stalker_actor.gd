extends Node3D
## One rigid four-leg walker. All distances below are in unit footprints.
const RIG_PATH := "res://assets/models/stalker/stalker_rig.glb"
const MODE := "particle_disruptor"
const Wreck = preload("res://scripts/visuals/stalker_wreck.gd")
const STRIDE := 0.86
const STANCE := 0.59
const FLASH_TIME := 0.13
const RECOIL_TIME := 0.24
const SHOT_DURATION := RECOIL_TIME
const WRECK_DURATION := Wreck.WRECK_DURATION
const BLINK_TIME := 0.30
const SIDES := ["P", "N"]
const LEGS := ["FP", "FN", "RP", "RN"]
# The front foot of each pair sets down just before its diagonal rear partner.
const STEPS := [0.0, 0.50, 0.55, 0.05]

class Leg:
	var hip: Node3D
	var knee: Node3D
	var toe: Node3D
	var upper: Vector3
	var lower: Vector3
	var pole: Vector3
	var neutral: Vector3
	var a: float
	var b: float

	func bind(root: Node3D, suffix: String, body_rest: Transform3D) -> bool:
		hip = root.find_child("Hip" + suffix, true, false)
		knee = root.find_child("Knee" + suffix, true, false)
		toe = root.find_child("Toe" + suffix, true, false)
		if hip == null or knee == null or toe == null:
			return false
		upper = knee.position
		lower = toe.position
		a = upper.length()
		b = lower.length()
		var chord := (upper + lower).normalized()
		pole = upper.slide(chord).normalized()
		neutral = body_rest * (hip.position + upper + lower)
		return a > 0.0 and b > 0.0 and not pole.is_zero_approx()

	# The upper leg flares away from the hull. Preserve that knee plane as
	# the toe tracks its planted spot, including during lateral turns.
	func plant(target: Vector3) -> void:
		var delta := target - hip.position
		var axis := delta.normalized()
		var reach := clampf(delta.length(), absf(a - b) + 0.0001, a + b - 0.0001)
		var along := (a * a - b * b + reach * reach) / (2.0 * reach)
		var folded := sqrt(maxf(0.0, a * a - along * along))
		var upper_goal := axis * along + pole.slide(axis).normalized() * folded
		var lower_goal := axis * reach - upper_goal
		hip.basis = Basis(Quaternion(upper.normalized(), upper_goal.normalized()))
		knee.basis = hip.basis.transposed() * Basis(Quaternion(lower.normalized(), lower_goal.normalized()))

var heading := 0.0
var walk_phase := 0.0
var wreck_age := -1.0
var wreck: Wreck
var model_root: Node3D
var body: Node3D
var muzzles: Array[Node3D] = []
var cannons: Array[Node3D] = []
var legs: Array[Leg] = []
var _plinth := Node3D.new()
var _facing := Node3D.new()
var _body_rest: Transform3D
var _diameter: float
var _floor: float
var _center: Vector3
var _weight := 0.0
var _turn_share := 0.0
var _move_axis := Vector2.RIGHT
var _aim := 0.0
var _target := Vector2.INF
var _clock := 0.0
var _shot_age := 2.0
var _shot_side := 0
var _next_side := 0
var _blink_age := BLINK_TIME
var _skins: Array[Node] = []
var _phase_material: ShaderMaterial
var _flash: MeshInstance3D
var _cannon_rest: Array[Vector3] = []
static var _pulse: ArrayMesh
static var _phase_shader: Shader

func setup(model: PackedScene, bounds: AABB, initial_heading: float) -> bool:
	if model == null:
		return false
	model_root = model.instantiate() as Node3D
	if model_root == null:
		return false
	_diameter = maxf(0.001, maxf(bounds.size.x, bounds.size.z))
	_center = bounds.get_center()
	_floor = -0.5 * bounds.size.y / _diameter
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var shear := 0.46 * smoothstep(0.86, 0.99, camera.global_basis.z.normalized().dot(Vector3.UP))
		_plinth.basis = Basis(Vector3.RIGHT, Vector3(0, 1, -shear), Vector3.BACK)
		# A tall shell projects its feet south of its volume centre. Keep the
		# planted feet and their selection footprint visually centred together.
		_plinth.position.z = _floor * shear * 0.56
	add_child(_plinth)
	_plinth.add_child(_facing)
	var centered := Node3D.new()
	_facing.add_child(centered)
	centered.scale = Vector3.ONE / _diameter
	centered.position = -_center / _diameter
	centered.add_child(model_root)
	body = model_root.find_child("Body", true, false)
	if body == null:
		return false
	_body_rest = body.transform
	for name_suffix in LEGS:
		var leg := Leg.new()
		if not leg.bind(model_root, name_suffix, _body_rest):
			return false
		legs.append(leg)
	for side in SIDES:
		var gun := model_root.find_child("Cannon"+side, true, false) as Node3D
		var muzzle := model_root.find_child("Muzzle"+side, true, false) as Node3D
		if gun == null or muzzle == null:
			return false
		cannons.append(gun)
		muzzles.append(muzzle)
		_cannon_rest.append(gun.position)
	heading = initial_heading
	_aim = heading
	_skins = model_root.find_children("*", "MeshInstance3D", true, false)
	_pose()
	return true

func advance(dt: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	if dt <= 0.0:
		return
	if wreck != null:
		wreck_age += dt
		wreck.seek(wreck_age)
		return
	_clock += dt
	_shot_age += dt
	_blink_age = minf(BLINK_TIME, _blink_age + dt)
	var previous := heading
	heading = rotate_toward(heading, desired_heading, dt * 4.4)
	var turn := angle_difference(previous, heading)
	# A blink is an instantaneous relocation; only ordinary displacement drives feet.
	var travel := absf(distance) if absf(distance) < 1.15 else 0.0
	var turn_travel := absf(turn) * 0.43
	var total := travel + turn_travel
	var speed := clampf(total / (dt * 0.90), 0, 1)
	_weight = move_toward(_weight, speed, 8.0 * dt)
	if total > 0.00001:
		walk_phase = fposmod(walk_phase + total / STRIDE, 1.0)
		_turn_share = signf(turn) * turn_travel / total
		_move_axis = Vector2.from_angle(angle_difference(heading, desired_heading))
	elif _weight > 0.0:
		walk_phase = fposmod(walk_phase + 0.85 * dt * _weight, 1.0)
	if _shot_age > RECOIL_TIME:
		_target = Vector2.INF
		_aim = rotate_toward(_aim, aim_heading if is_finite(aim_heading) else heading, dt * 6.5)
	_pose()

func _pose() -> void:
	_facing.rotation.y = -heading
	var wave := sin(walk_phase * TAU)
	var arriving := (1.0 - smoothstep(0.03, 0.27, _blink_age))
	var bob := (0.042 + 0.016 * cos(2 * TAU * walk_phase)) * _weight
	var roll := -0.040 * wave * _weight
	var pitch := -0.045 * _weight - 0.07 * arriving
	body.transform = _body_rest
	body.position += Vector3(0, -bob - 0.055 * arriving + 0.006 * sin(_clock * 2.1) * (1.0 - _weight), 0.020 * wave * _weight) * _diameter
	body.basis = Basis(Vector3.RIGHT, roll) * Basis(Vector3.BACK, pitch) * _body_rest.basis
	var inverse := body.transform.affine_inverse()
	for i in legs.size():
		var leg := legs[i]
		var cycle := fposmod(walk_phase + STEPS[i], 1.0)
		var along := STANCE * 0.5 - cycle
		var lift := 0.0
		if cycle >= STANCE:
			var swing := (cycle - STANCE) / (1.0 - STANCE)
			along = STANCE * (smoothstep(0.0, 1.0, swing) - 0.5)
			lift = 0.145 * pow(maxf(0.0, sin(PI * swing)), 1.32)
		along *= STRIDE * _weight
		var base := Vector2(leg.neutral.x - _center.x, leg.neutral.z - _center.z)
		var pivot := base.rotated(along * _turn_share / 0.43) - base
		var step := _move_axis * along * (1.0 - absf(_turn_share)) * _diameter + pivot
		var toe_goal := leg.neutral + Vector3(step.x, lift * _weight * _diameter, step.y)
		leg.plant(inverse * toe_goal)
	_pose_guns()
	_phase_flash()

func _pose_guns() -> void:
	var target := _target if _target.is_finite() else Vector2.from_angle(_aim) * 100.0
	var pulse := 1.0 - smoothstep(0.01, RECOIL_TIME, _shot_age)
	var from_actor: Transform3D = body.global_transform.affine_inverse() * global_transform
	for i in cannons.size():
		var gun := cannons[i]
		var pos := _cannon_rest[i]
		# A heading reported by the battle layer lives in the projected battlefield.
		# Transform a point on that plane to the actual gun mount before toeing in.
		var mount_in_actor := to_local(body.to_global(pos))
		var local_goal := from_actor * Vector3(target.x, mount_in_actor.y, target.y)
		var bearing := local_goal - pos
		var yaw := clampf(atan2(bearing.z, bearing.x), -1.17, 1.17)
		var recoil := pulse if _shot_side == i else 0.0
		gun.basis = Basis(Vector3.UP, -yaw)
		gun.position = pos - gun.basis.x * 0.068 * _diameter * recoil
	if _flash != null:
		_flash.visible = _shot_age < FLASH_TIME
		if _flash.visible:
			var life := _shot_age / FLASH_TIME
			_flash.transform = Transform3D(Basis.IDENTITY.scaled(Vector3(1.0 - 0.64 * life, 1.0 - life, 1.0 - life)) * _diameter, Vector3.ZERO)

func muzzle_screen_offset(_mode: String, side: int = 0) -> Vector2:
	var location := to_local(muzzles[clampi(side, 0, 1)].global_position)
	return Vector2(location.x, location.z)

func muzzle_direction_world(_mode: String, side: int = 0) -> Vector3:
	return muzzles[clampi(side, 0, 1)].global_basis.x.normalized()

func fire_at(mode: String, target_offset: Vector2, elapsed: float = 0.0, side: int = -1) -> void:
	if wreck != null or mode != MODE:
		return
	_shot_side = side % 2 if side >= 0 else _next_side
	_next_side = 1 - _shot_side
	_shot_age = maxf(0.0, elapsed)
	_target = target_offset
	if not target_offset.is_zero_approx():
		_aim = target_offset.angle()
		# Keep a broadside shot within the traverse of the fixed bow housings.
		var yaw := angle_difference(heading, _aim)
		if absf(yaw) > 0.96:
			heading = _aim - signf(yaw) * 0.96
	if _shot_age < FLASH_TIME:
		if _flash == null:
			_flash = MeshInstance3D.new()
			_flash.name = "DisruptorDischarge"
			_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_flash.mesh = _muzzle_pulse()
			muzzles[_shot_side].add_child(_flash)
		elif _flash.get_parent() != muzzles[_shot_side]:
			_flash.reparent(muzzles[_shot_side], false)
	_pose()

# The inner blue-white particle core opens into six short violet fins at the muzzle.
static func _muzzle_pulse() -> ArrayMesh:
	if _pulse == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		st.set_material(mat)
		for i in 6:
			var spoke := i * TAU / 6.0
			var rim := Vector3(0.025, 0.046 * cos(spoke), 0.046 * sin(spoke))
			var next := Vector3(0.025, 0.046 * cos(spoke + TAU/6), 0.046 * sin(spoke + TAU/6))
			for point in [Vector3.ZERO, rim, next, rim, Vector3(0.16,0,0), next]:
				st.set_color(Color("bd93ff") if point == rim or point == next else Color("edffff"))
				st.add_vertex(point)
		_pulse = st.commit()
	return _pulse

func blink(elapsed: float = 0.0) -> void:
	if wreck != null:
		return
	_blink_age = clampf(elapsed, 0.0, BLINK_TIME)
	_weight = 0.0
	_turn_share = 0.0
	_pose()

func _phase_flash() -> void:
	if _blink_age >= BLINK_TIME:
		if _phase_material != null:
			for skin in _skins:
				skin.material_overlay = null
			_phase_material = null
		return
	if _phase_material == null:
		if _phase_shader == null:
			_phase_shader = Shader.new()
			_phase_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, shadows_disabled, depth_draw_never;
uniform float phase;
void fragment(){
	float rim = pow(1.0 - abs(dot(normalize(NORMAL),normalize(VIEW))), 1.6);
	ALBEDO = mix(vec3(0.32,0.20,0.98),vec3(0.58,0.93,1.0),rim);
	ALPHA = (1.0-phase)*(1.0-phase)*(0.40+0.60*rim);
}"""
		_phase_material = ShaderMaterial.new()
		_phase_material.shader = _phase_shader
		for skin in _skins:
			skin.material_overlay = _phase_material
	_phase_material.set_shader_parameter("phase", _blink_age / BLINK_TIME)

func destroy() -> void:
	if wreck != null:
		return
	_blink_age = BLINK_TIME
	_phase_flash()
	if _flash != null:
		_flash.hide()
	var roles := {}
	for skin in _skins:
		var node := skin.get_parent_node_3d() as Node3D
		roles[skin] = String(node.name)
		if node == body:
			roles[skin] = "Trunk"
		elif node in cannons:
			roles[skin] = "Emitter" + String(node.name).right(1)
	wreck = Wreck.new()
	_plinth.add_child(wreck)
	var core := model_root.find_child("Core", true, false) as Node3D
	wreck.core_position = wreck.to_local(core.global_position) if core else Vector3.ZERO
	wreck_age = 0.0
	wreck.begin(model_root, roles, _floor)

func is_finished() -> bool:
	return wreck_age >= Wreck.WRECK_DURATION
