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
const TURN_STEP := 0.48
const TURN_THRESHOLD := 0.21
const TURN_DURATION := 0.23
const TURRET_RATE := 6.8
const FIRING_ARC := 0.42

class Leg:
	var hip: Node3D
	var knee: Node3D
	var toe: Node3D
	var upper: Vector3
	var lower: Vector3
	var pole: Vector3
	var socket: Vector3
	var neutral: Vector3
	var contact: Vector3 # Foot placement in the unturned ground frame.
	var step_from: Vector3
	var step_to: Vector3
	var a: float
	var b: float

	func bind(root: Node3D, suffix: String, body_rest: Transform3D) -> bool:
		hip = root.find_child("Hip" + suffix, true, false)
		knee = root.find_child("Knee" + suffix, true, false)
		toe = root.find_child("Toe" + suffix, true, false)
		if hip == null or knee == null or toe == null:
			return false
		socket = hip.position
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
	func plant(target: Vector3, carapace_inverse: Transform3D) -> void:
		var delta := target - socket
		var axis := delta.normalized()
		var reach := clampf(delta.length(), absf(a - b) + 0.0001, a + b - 0.0001)
		var along := (a * a - b * b + reach * reach) / (2.0 * reach)
		var folded := sqrt(maxf(0.0, a * a - along * along))
		var upper_goal := axis * along + pole.slide(axis).normalized() * folded
		var lower_goal := axis * reach - upper_goal
		var upper_basis := Basis(Quaternion(upper.normalized(), upper_goal.normalized()))
		hip.transform = carapace_inverse * Transform3D(upper_basis, socket)
		knee.basis = upper_basis.transposed() * Basis(Quaternion(lower.normalized(), lower_goal.normalized()))

var heading := 0.0
var walk_phase := 0.0
var stride_stop_age := INF # No stored stride until this walker has travelled.
var gun_heading: float:
	get:
		return _aim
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
var _walking := false
var _support_heading := 0.0
var _turn_from := 0.0
var _turn_to := 0.0
var _turn_elapsed := -1.0
var _lead_pair := 0
var _torso_yaw := 0.0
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
	_reset_contacts()
	_aim = heading
	_skins = model_root.find_children("*", "MeshInstance3D", true, false)
	_pose()
	return true

# A new model can replace an already visible sprite at the shared-view cap.
# Reconstruct its last baked stride and landing sample before releasing any
# outstanding shot, so neither the feet nor the gun platform reset to idle.
func restore_sprite_pose(gait: StringName, phase: float, settle_age: float, aim_heading: float) -> void:
	_aim = aim_heading if is_finite(aim_heading) else heading
	_torso_yaw = angle_difference(heading, _aim)
	if gait not in [&"move", &"settle"]:
		_pose()
		return
	walk_phase = clampi(floori(phase * 8.0), 0, 7) / 8.0
	stride_stop_age = maxf(0.0, settle_age) if gait == &"settle" else 0.0
	_walking = true
	_weight = 1.0
	_pose()
	if gait == &"settle" and settle_age >= 0.02:
		var landing := 0.045 if settle_age < 0.07 else 0.15
		_walking = false
		_weight = move_toward(_weight, 0.0, 8.0 * landing)
		_advance_support(landing, heading)
		_pose()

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
	# Ordinary translation runs the walking gait. Turning on the spot has
	# its own grounded foot placements; aiming and firing drive neither.
	var travel := absf(distance) if absf(distance) < 1.15 else 0.0
	_walking = travel > 0.00001
	if _walking:
		stride_stop_age = 0.0
		_turn_elapsed = -1.0
		var previous := heading
		heading = rotate_toward(heading, desired_heading, dt * 4.4)
		var turn := angle_difference(previous, heading)
		var turn_travel := absf(turn) * 0.43
		var total := travel + turn_travel
		_weight = move_toward(_weight, clampf(total / (dt * 0.90), 0, 1), 8.0 * dt)
		walk_phase = fposmod(walk_phase + total / STRIDE, 1.0)
		_turn_share = signf(turn) * turn_travel / total
		_move_axis = Vector2.from_angle(angle_difference(heading, desired_heading))
		_support_heading = heading
	else:
		stride_stop_age += dt
		_weight = move_toward(_weight, 0.0, 8.0 * dt)
		_advance_support(dt, desired_heading)
	if _shot_age > RECOIL_TIME:
		_target = Vector2.INF
		_aim = rotate_toward(_aim, aim_heading if is_finite(aim_heading) else heading, dt * 6.5)
	var turret_goal := angle_difference(heading, _aim)
	_torso_yaw = rotate_toward(_torso_yaw, turret_goal, dt * TURRET_RATE)
	_pose()

func _ground_point(point: Vector3, yaw: float) -> Vector3:
	return _center + (point - _center).rotated(Vector3.UP, -yaw)

func _reset_contacts() -> void:
	stride_stop_age = INF
	_support_heading = heading
	_turn_elapsed = -1.0
	_walking = false
	for leg in legs:
		leg.contact = _ground_point(leg.neutral, heading)

func _advance_support(dt: float, desired: float) -> void:
	if _turn_elapsed < 0.0:
		# On stopping, finish any airborne foot. A grounded foot keeps the
		# spot it reached while walking, even during a target change.
		var landing := false
		for leg in legs:
			if leg.contact.y > leg.neutral.y + 0.00001:
				leg.contact.y = move_toward(leg.contact.y, leg.neutral.y, dt * 1.6 * _diameter)
				landing = true
		if landing:
			return
		var change := angle_difference(_support_heading, desired)
		if absf(change) < TURN_THRESHOLD:
			heading = rotate_toward(heading, desired, dt * 4.4)
			return
		_lead_pair = 1 if change < 0.0 else 0
		_turn_from = heading
		_turn_to = _support_heading + clampf(change, -TURN_STEP, TURN_STEP)
		_turn_elapsed = 0.0
		for leg in legs:
			leg.step_from = leg.contact
			leg.step_to = _ground_point(leg.neutral, _turn_to)
	_turn_elapsed += dt
	var progress := clampf(_turn_elapsed / TURN_DURATION, 0.0, 1.0)
	heading = lerp_angle(_turn_from, _turn_to, smoothstep(0.0, 1.0, progress))
	for i in legs.size():
		var leg := legs[i]
		var pair := 0 if i == 0 or i == 3 else 1
		var swing := clampf(2.0 * progress - float(pair ^ _lead_pair), 0.0, 1.0)
		leg.contact = leg.step_from.lerp(leg.step_to, smoothstep(0.0, 1.0, swing))
		leg.contact.y += _diameter * 0.083 * sin(PI * swing)
	if progress >= 1.0:
		stride_stop_age = INF
		_support_heading = _turn_to
		_turn_elapsed = -1.0

func _pose() -> void:
	_facing.rotation.y = -heading
	var wave := sin(walk_phase * TAU)
	var arriving := (1.0 - smoothstep(0.03, 0.27, _blink_age))
	var bob := (0.042 + 0.016 * cos(2 * TAU * walk_phase)) * _weight
	var roll := -0.040 * wave * _weight
	var pitch := -0.045 * _weight - 0.07 * arriving
	body.transform = _body_rest
	body.position += Vector3(0, -bob - 0.055 * arriving, 0.020 * wave * _weight) * _diameter
	body.basis = Basis(Vector3.RIGHT, roll) * Basis(Vector3.BACK, pitch) * _body_rest.basis
	# A long stride can finish wider than the neutral footprint. Keep enough
	# knee bend to support those exact footholds when the gait's bob settles.
	if not _walking and is_finite(stride_stop_age):
		var drop := 0.0
		for leg in legs:
			var socket := body.transform * leg.socket
			var offset := socket - _ground_point(leg.contact, -heading)
			var span := leg.a + leg.b - 0.0005
			var height := sqrt(maxf(0.0, span * span - offset.x * offset.x - offset.z * offset.z))
			drop = maxf(drop, offset.y - height)
		body.position.y -= drop
	var inverse := body.transform.affine_inverse()
	# The uploaded rig parents both the guns and all four hips to Body.
	# The carapace tracks the target above the grounded running gear.
	var breath := 0.006 * sin(_clock * 2.1) * (1.0 - _weight) * _diameter
	var carapace := Transform3D(Basis(Vector3.UP, -_torso_yaw), Vector3.UP * breath)
	body.transform *= carapace
	var carapace_inverse := carapace.affine_inverse()
	for i in legs.size():
		var leg := legs[i]
		if not _walking:
			leg.plant(inverse * _ground_point(leg.contact, -heading), carapace_inverse)
			continue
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
		leg.contact = _ground_point(toe_goal, heading)
		leg.plant(inverse * toe_goal, carapace_inverse)
	_pose_guns()
	_phase_flash()

func _pose_guns() -> void:
	var target := _target if _target.is_finite() else Vector2.from_angle(_aim) * 100.0
	var pulse := 1.0 - smoothstep(0.01, RECOIL_TIME, _shot_age)
	var mount_to_actor := global_transform.affine_inverse() * body.global_transform
	var x_axis := mount_to_actor.basis.x
	var z_axis := mount_to_actor.basis.z
	var gun_plane := Transform2D(Vector2(x_axis.x, x_axis.z), Vector2(z_axis.x, z_axis.z), Vector2.ZERO).affine_inverse()
	for i in cannons.size():
		var gun := cannons[i]
		var pos := _cannon_rest[i]
		# A heading reported by the battle layer lives in the projected battlefield.
		# Transform a point on that plane to the actual gun mount before toeing in.
		var mount_in_actor := mount_to_actor * pos
		var bearing := gun_plane * (target - Vector2(mount_in_actor.x, mount_in_actor.z))
		var yaw := bearing.angle()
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
	var turn_mount := false
	if not target_offset.is_zero_approx():
		_aim = target_offset.angle()
		var bearing := angle_difference(heading + _torso_yaw, _aim)
		# A newly acquired target may have no visible tracking frames. Move
		# the armed carapace just far enough to clear its own shell on release.
		if absf(bearing) > FIRING_ARC:
			_torso_yaw += bearing - signf(bearing) * FIRING_ARC
			turn_mount = true
	if _shot_age < FLASH_TIME:
		if _flash == null:
			_flash = MeshInstance3D.new()
			_flash.name = "DisruptorDischarge"
			_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_flash.mesh = _muzzle_pulse()
			muzzles[_shot_side].add_child(_flash)
		elif _flash.get_parent() != muzzles[_shot_side]:
			_flash.reparent(muzzles[_shot_side], false)
	if turn_mount:
		_pose()
	else:
		_pose_guns()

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
	_reset_contacts()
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
