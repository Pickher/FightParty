extends Node3D
## The scanned wyvern faces +Z. All world offsets are in map cells.
const MODEL := preload("res://assets/models/mutalisk/mutalisk_rig.glb")
const BREAK := preload("res://scripts/visuals/mutalisk_break.gdshader")
const AIR_HEIGHT := 1.1
const FALL_TIME := 0.70
const DEATH_TIME := 1.48
const CENTER := Vector3(0, 0.93, 0)
const SIZE := 0.46
const OUTLET := Vector3(-0.016, 0.098, 0.338) # relative to the Maw joint

var _body: Node3D
var _rig: Skeleton3D
var _surface: MeshInstance3D
var _breakup: ShaderMaterial
var _phase: float
var _rate: float
var _spin: float
var _head: int
var _jaw: int
var _tail := PackedInt32Array()
var _maw: int
var _crown: int
var _fangs := PackedInt32Array()
var _arms := PackedInt32Array()
var _wrists := PackedInt32Array()
var _lead := PackedInt32Array()
var _web := PackedInt32Array()


func setup(seed_value: int = 0) -> void:
	if _rig:
		return
	_body = MODEL.instantiate() as Node3D
	add_child(_body)
	_rig = _body.get_node("Skeleton3D")
	_surface = _rig.get_node("Carapace")
	_phase = fposmod(seed_value*2.39996, TAU)
	_rate = TAU*(2.30 + 0.11*sin(_phase))
	_spin = 1.0 if seed_value%2 == 0 else -1.0
	_head = _rig.find_bone("Head")
	_jaw = _rig.find_bone("Jaw")
	for i in 4:
		_tail.append(_rig.find_bone("Tail%d" % i))
	_maw = _rig.find_bone("Maw")
	_crown = _rig.find_bone("Crown")
	for side in ["L", "R"]:
		_fangs.append(_rig.find_bone(side+"Fang"))
		_arms.append(_rig.find_bone(side+"Arm"))
		_wrists.append(_rig.find_bone(side+"Wrist"))
		_lead.append(_rig.find_bone(side+"Lead"))
		_web.append(_rig.find_bone(side+"Web"))
	sample(0.0, 0.0, 0.0, 0.0)


func muzzle() -> Vector3:
	return _body.transform * (_rig.get_bone_global_pose(_maw) * OUTLET)


func _bend(bone: int, pitch: float, yaw: float, roll: float) -> void:
	_rig.set_bone_pose_rotation(bone, Quaternion.from_euler(Vector3(pitch, yaw, roll)))


func _fracture(age: float) -> void:
	if not _breakup:
		var source := _surface.get_active_material(0) as BaseMaterial3D
		_breakup = ShaderMaterial.new()
		_breakup.shader = BREAK
		_breakup.set_shader_parameter("paint", source.albedo_texture)
		_breakup.set_shader_parameter("finish", source.roughness_texture)
		_breakup.set_shader_parameter("relief", source.normal_texture)
		_breakup.set_shader_parameter("handedness", _spin)
		_breakup.set_shader_parameter("floor_y", CENTER.y - AIR_HEIGHT/SIZE)
		_breakup.set_shader_parameter("fall_time", FALL_TIME)
		_breakup.set_shader_parameter("fade_time", DEATH_TIME)
	_surface.extra_cull_margin = 3.0
	_surface.material_override = _breakup
	_breakup.set_shader_parameter("age", age)


func sample(time: float, heading: float, distance: float, moving: float,
		attack_age: float = INF, death_age: float = INF, turn: float = 0.0, _side: int = 0) -> void:
	var dead := is_finite(death_age) and death_age >= 0.0
	visible = not dead or death_age < DEATH_TIME
	if not visible:
		return
	var age := death_age if dead else 0.0
	if dead:
		_fracture(age)
	elif _surface.material_override:
		_surface.material_override = null
		_surface.extra_cull_margin = 0.0
	# Freeze the wingbeat at impact. The rays relax as their torn membranes
	# leave the thorax. Each fragment has its own flight in the break shader.
	var stall := smoothstep(0.0, 0.115, age)
	time -= age
	var flutter := time*_rate + _phase + 0.52*distance
	var drift := 3.1*time + _phase
	var beat := flutter - 0.13*cos(flutter)
	var fly := moving*(1.0-stall)
	var bank := clampf(turn, -1.0, 1.0)*(1.0-stall)
	# Pull the barb behind the hips, whip the abdomen through and absorb
	# recoil at the thorax. Zero is the instant the projectile detaches.
	var wind := smoothstep(-0.20, -0.102, attack_age)*(1.0-smoothstep(-0.10, -0.012, attack_age))
	var lash := smoothstep(-0.102, 0.0, attack_age)*(1.0-smoothstep(0.033, 0.33, attack_age))
	var recoil := smoothstep(0.0, 0.061, attack_age)*(1.0-smoothstep(0.061, 0.29, attack_age))
	var gape := smoothstep(-0.105, -0.011, attack_age)*(1.0-smoothstep(0.052, 0.173, attack_age))
	wind *= 1.0-stall
	lash *= 1.0-stall
	recoil *= 1.0-stall
	gape *= 1.0-stall
	var pitch := 0.226*fly + 0.041*sin(beat-0.58) + 0.082*wind
	pitch = lerpf(pitch, -0.128, lash) - 0.12*recoil
	var roll := 0.48*bank + 0.044*sin(drift)
	var height := AIR_HEIGHT + 0.042*sin(drift) - 0.044*cos(beat-0.66) + 0.047*recoil
	var advance := 0.052*lash - 0.122*recoil - 0.034*wind
	pitch *= 1.0-stall
	roll *= 1.0-stall
	height = lerpf(height, AIR_HEIGHT, stall)
	advance *= 1.0-stall
	var face := Basis(Vector3.UP, PI*0.5-heading)
	var orientation := face*Basis.from_euler(Vector3(pitch, -0.06*bank, roll))
	_body.basis = orientation.scaled(Vector3.ONE*SIZE)
	_body.position = Vector3.UP*height + face*Vector3(0, 0, advance) - _body.basis*CENTER
	_bend(_head, -0.68*pitch-0.118*lash+0.35*stall, -0.21*bank+0.072*sin(drift)*(1.0-stall), -0.23*bank)
	_bend(_jaw, 0.065+0.060*sin(drift)*(1.0-stall)+0.32*lash+0.27*stall, 0.0, 0.0)
	_wings(beat, fly, bank, wind, lash, stall)
	_tail_pose(beat, drift, fly, bank, wind, lash, gape, stall)


func _wings(beat: float, fly: float, bank: float, wind: float, lash: float,
		fold: float) -> void:
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var phase := beat + s*(0.048 + 0.20*bank)
		# The upper arm reverses first. The wrist and two rays continue
		# through the old stroke, twisting the web during recovery.
		var shoulder := 0.52*cos(phase) + 0.14*wind - 0.10*lash
		var wrist := -0.79 + 0.43*cos(phase-0.78)
		var digit := -0.19 + 0.27*cos(phase-1.43)
		var sweep := 0.09 + 0.22*fly - 0.11*sin(phase) - 0.16*s*bank
		shoulder = lerpf(shoulder, 0.06, fold)
		wrist = lerpf(wrist, -1.04, fold)
		digit = lerpf(digit, -0.18, fold)
		sweep = lerpf(sweep, 0.09, fold)
		_bend(_arms[i], 0.11*sin(phase)*(1.0-fold), s*sweep, s*shoulder)
		_bend(_wrists[i], 0.15*sin(phase-0.51)*(1.0-fold), s*(0.16*fly-0.22*fold), s*wrist)
		_bend(_lead[i], 0.0, s*(0.088*sin(phase-1.4)*(1.0-fold)+0.25*fold), s*digit)
		_bend(_web[i], 0.23*sin(phase-0.93)*(1.0-fold), -s*0.08, s*digit*0.34)


func _tail_pose(beat: float, drift: float, fly: float, bank: float, wind: float,
		lash: float, gape: float, stall: float) -> void:
	var trail := fly*(1.0-lash)*(1.0-0.61*wind)
	var sway := (0.10*sin(drift-0.87)+0.23*bank)*(1.0-lash)*(1.0-stall)
	var wave := 0.051*sin(beat-1.29)*(1.0-stall)
	_bend(_tail[0], 0.52*trail+0.32*wind-0.34*lash+wave, 0.0, sway+0.13*lash)
	_bend(_tail[1], 0.14*wind-0.16*lash+0.30*trail, 0.0, sway*0.63+0.075*lash)
	_bend(_tail[2], -0.16*wind+0.10*lash+0.21*trail, -0.56*sway, 0.0)
	_bend(_tail[3], -0.21*wind+0.18*lash+0.21*trail, -0.75*sway, 0.0)
	_bend(_maw, 0.32*lash-0.14*wind+0.09*trail-wave, 0.033*lash, 0.0)
	_bend(_crown, -0.49*gape, 0.0, 0.0)
	for i in 2:
		_bend(_fangs[i], 0.27*gape, (-0.29 if i == 0 else 0.29)*gape, 0.0)
