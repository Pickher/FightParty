extends RefCounted
## One independent growth on the nest. Pose in TowerBase space, with the
## attachment point fixed even while the soft stalk stretches below the skull.
const AIR := "Spore"
const UP := Vector3.UP
const GROW_TIME := 0.82

var stem: MeshInstance3D
var head: MeshInstance3D
var payload: MeshInstance3D
var tip: Node3D
var crown: MeshInstance3D
var air: bool
var active := false
var rupture_at := 0.0
var target := Vector3.INF
var _locked := false
var _last_point := Vector3.ZERO
var _open := 0.0
var _time := 0.0
var _shot := INF
var _growth := INF
var _phase := 0.0
var _stalk: Vector3
var _socket: Vector3
var _axis: Vector3
var _front: Vector3
var _yaw := 0.0
var _rng := RandomNumberGenerator.new()
var _scan_wait := 0.0
var _scan_age := INF
var _scan_yaw := 0.0
var _scan_hold := 0.0
var _fold_from: Basis
var _head_from: Basis

func bind(base: Node3D, id: String, visual_seed: int) -> bool:
	air = id.begins_with(AIR)
	stem = base.get_node_or_null(id)
	if not stem:
		return false
	head = stem.get_node_or_null(id + ("Bulb" if air else "Head"))
	if not head:
		return false
	payload = head.get_node_or_null(id + ("Seed" if air else "Needle"))
	if not payload:
		return false
	if air:
		tip = head.get_node_or_null(id + "Vent")
		crown = head.get_node_or_null(id + "Crown")
		if not crown:
			return false
	else:
		tip = payload.get_node_or_null(id + "Tip")
	if not tip:
		return false
	_stalk = head.position
	_socket = payload.position
	_axis = tip.position.normalized()
	_front = Vector3(_axis.x, 0, _axis.z).normalized()
	_rng.seed = visual_seed
	_phase = _rng.randf_range(0.0, TAU)
	_scan_wait = _rng.randf_range(0.4, 3.6)
	rupture_at = 0.14 if stem.position.z < 0 else 0.25
	stem.visible = false
	return true

func emerge(grow: bool, delay: float) -> void:
	active = true
	_growth = -delay if grow else INF
	_pose()

func aim(point: Vector3) -> void:
	_locked = point.is_finite()
	target = point

func discharge(point: Vector3) -> Transform3D:
	# A shot event may arrive without warning. Resolve aim before taking the
	# snapshot, and never make the projectile a child of a recoiling joint.
	target = point
	_yaw = _desired_yaw()
	_open = 1.0
	_last_point = point
	_shot = INF
	_growth = INF
	_pose()
	var launch := stem.transform * head.transform * payload.transform
	_shot = 0.0
	_pose()
	return launch

func advance(delta: float) -> void:
	_time += delta
	_growth += delta
	_shot += delta
	if not _locked and _shot > (0.34 if air else 0.52):
		target = Vector3.INF
	var looking := target.is_finite()
	if looking:
		_last_point = target
		_scan_age = INF
		_scan_wait = maxf(_scan_wait, 1.2)
	else:
		_scan_age += delta
		_scan_wait -= delta
		if _scan_wait <= 0.0:
			_scan_age = 0.0
			_scan_wait = _rng.randf_range(3.9, 8.1)
			_scan_hold = _rng.randf_range(0.15, 0.76)
			_scan_yaw = _rng.randf_range(0.45, 1.12) * (-1.0 if _rng.randi() & 1 else 1.0)
	_open = move_toward(_open, 1.0 if looking else 0.0, delta * (4.4 if looking else 2.45))
	if not air:
		_yaw = rotate_toward(_yaw, _desired_yaw(), delta * (6.8 if looking else 3.1))
	_pose()

func _desired_yaw() -> float:
	if target.is_finite():
		var v := target - stem.position
		return _front.signed_angle_to(Vector3(v.x, 0, v.z).normalized(), UP)
	var glance := smoothstep(0, 0.49, _scan_age) * (1.0 - smoothstep(0.49+_scan_hold, 1.31+_scan_hold, _scan_age))
	return _scan_yaw * glance + 0.047 * sin(_phase + _time*1.62) * sin(_time*0.77)

func _pose() -> void:
	stem.visible = _growth > 0
	if not stem.visible:
		return
	var reach := smoothstep(0.0, 1.0, _open)
	var breath := sin(_phase + 2.48*_time) * (1.0 - 0.8*reach)
	var grow := smoothstep(0.0, 0.64, _growth)
	var bloom := smoothstep(0.17, 0.68, _growth)
	var spring := sin(PI*smoothstep(0.49, GROW_TIME, _growth))
	if air:
		_pose_spore(reach, breath, grow, bloom, spring)
	else:
		_pose_spine(reach, breath, grow, bloom, spring)

func _pose_spine(reach: float, breath: float, grow: float, bloom: float, spring: float) -> void:
	var kick := smoothstep(0.0, 0.043, _shot) * (1.0 - smoothstep(0.043, 0.19, _shot))
	var forward := _front.rotated(UP, _yaw)
	var axis := forward.cross(UP)
	var lift := 1.0 + reach*0.143 + 0.018*breath - kick*0.084 + 0.064*spring
	var lean := reach*0.218 - 0.119*kick + 0.028*breath - 0.26*(1.0-grow)
	var thick := lerpf(0.12, 1.0, sqrt(grow)) * (1.0 - reach*0.034 + kick*0.048)
	var stalk_turn := _yaw * lerpf(0.61, 1.0, reach)
	stem.basis = (Basis(axis, -lean) * Basis(UP, stalk_turn)).scaled_local(
			Vector3(thick, lift * maxf(grow, 0.018), thick))
	# Solve around the socket instead of the neck pivot. The hook already
	# curves down at rest, so align its actual root-to-tip chord.
	var yaw := Basis(UP, _yaw)
	var tilt := 0.046*breath + 0.09*sin(_time*1.7 + _phase)*absf(_yaw)
	if reach > 0.0:
		var pivot := stem.position + stem.basis*_stalk
		var elevation := asin(_axis.y)
		var pitch := 0.0
		for step in 3:
			var root := pivot + Basis(axis, pitch) * (yaw * _socket)
			var aim_line := _last_point - root
			pitch = atan2(aim_line.y, maxf(0.05, aim_line.dot(forward))) - elevation
		tilt = lerpf(tilt, clampf(pitch, -0.53, 1.04), reach)
	var pose := Basis(axis, tilt + 0.141*kick - (1.0-bloom)*0.48) * yaw
	var size := maxf(0.01, bloom + 0.07*spring)
	head.basis = stem.basis.inverse() * pose.scaled(Vector3.ONE*size)
	var bud := smoothstep(0.38, GROW_TIME, _growth) * smoothstep(0.114, 0.338, _shot)
	payload.visible = bud > 0.01
	payload.position = _socket - _axis * (1.0-bud)*0.056
	payload.scale = Vector3.ONE * maxf(0.01, bud)

func _pose_spore(reach: float, breath: float, grow: float, bloom: float, spring: float) -> void:
	var puff := smoothstep(0, 0.04, _shot) * (1.0 - smoothstep(0.04, 0.175, _shot))
	var charge := smoothstep(0.09, 0.22, _shot) * reach
	var out := signf(stem.position.z)
	var extension := Vector3(-0.026, 0.228, 0.18*out)*reach
	var joint := _stalk + extension + UP*(0.021*breath - 0.1*puff + 0.06*spring)
	var angle := Quaternion(_axis, joint.normalized())
	var wide := maxf(0.08, sqrt(grow))
	var stem_length := maxf(0.02, grow*joint.length()/_stalk.length())
	# Stretch only down the diagonal of the stalk and leave the bulb rounded.
	stem.basis = Basis(angle) * _axis_scale(_axis, wide, stem_length)
	var direction := _axis.rotated(Vector3.RIGHT, out*breath*0.043)
	if reach > 0.0:
		var to_target := (_last_point - stem.position - joint).normalized()
		var horizontal := Vector3(to_target.x, 0, to_target.z).normalized()
		# The vent points into the rising tangent of the spore arc. Bias it
		# outwards to clear the central spine, including when both lobes fire.
		var arc := (horizontal + UP * clampf(0.65 + to_target.y, 0.46, 1.7) + Vector3.BACK*0.16*out).normalized()
		direction = direction.slerp(arc, reach)
	var swell := 1.0 + breath*0.045 + charge*0.068 - puff*0.132 + spring*0.1
	var length := 1.0 + reach*0.105 - puff*0.1
	var pose := Basis(Quaternion(_axis, direction)) * _axis_scale(_axis, swell, length)
	head.basis = stem.basis.inverse() * pose.scaled(Vector3.ONE * maxf(0.01, bloom))
	crown.basis = _axis_scale(_axis, 1.0 + 0.084*reach + 0.176*puff, 1.0-0.17*puff)
	var bud := smoothstep(0.41, GROW_TIME, _growth) * smoothstep(0.052, 0.222, _shot)
	payload.visible = bud > 0.01
	payload.position = _socket + _axis * (0.128*charge - 0.084*(1.0-bud))
	payload.scale = Vector3.ONE * maxf(0.01, bud*(1.0 + charge*0.296))

static func _axis_scale(axis: Vector3, radius: float, length: float) -> Basis:
	var frame := Basis(Quaternion(UP, axis))
	return frame.scaled_local(Vector3(radius, length, radius)) * frame.transposed()

func capture_death() -> void:
	_fold_from = stem.basis
	_head_from = head.basis

func collapse(t: float) -> void:
	if not stem.visible:
		return
	if air:
		var at := t - rupture_at
		var inflation := smoothstep(-rupture_at, 0.0, at)
		var burst := smoothstep(0.0, 0.13, at)
		var shrink := smoothstep(0.0, 0.38, at)
		head.basis = _head_from.scaled_local(Vector3.ONE * (1.0 + inflation*0.21) * (1.0 - burst*0.99))
		stem.basis = _fold_from.scaled_local(Vector3.ONE*(1.0-shrink*0.99))
		if at > 0.38:
			stem.visible = false
	else:
		var delay := 0.18 if absf(stem.position.z) < 0.1 else (0.02 if stem.position.z < 0 else 0.105)
		var bend := smoothstep(delay, delay + 0.64, t)
		var drop := smoothstep(delay, delay + 0.42, t)
		var fade := smoothstep(0.75, 1.26, t)
		var forward := _front.rotated(UP, _yaw)
		var hinge := UP.cross(forward)
		stem.basis = (Basis(hinge, 1.13*bend) * _fold_from).scaled_local(
				Vector3(1.0, 1.0-0.35*bend, 1.0)*(1.0-0.99*fade))
		head.basis = _head_from * Basis(UP.cross(_front), 0.72*drop - 0.62*bend)
		if t >= 1.26:
			stem.visible = false
