extends Node3D
## Distance-driven gallop, paired flight membranes, scythe strikes and bites.
## Sampled directly so replays and paused previews work in either direction.
const Model = preload("res://assets/models/zergling/zergling_rig.glb")
const Remains = preload("res://scripts/visuals/zergling_remains.gd")
const DEATH_TIME := 1.16
const BURN_TIME := 1.61
const SCALE := .75 / 1.904
const STRIDE := .68
const DUTY := .275
const FEET := [Vector3(-.190,.000,.201), Vector3(.145,.039,.221),
	Vector3(-.196,.118,-.274), Vector3(.139,.133,-.008)]
const OFFSETS := [.0, .115, .53, .656]

var rig: Skeleton3D
var _pose: Node3D
var _remains: Remains
var _joints := {}
var _hips: Array[int] = []
var _knees: Array[int] = []
var _hooves: Array[int] = []
var _base: Vector3
var _phase: float
var _fall: float

func setup(seed_value: int = 0) -> void:
	if rig:
		return
	_phase = fposmod(float(seed_value)*2.399963, TAU)
	_fall = -1.0 if (seed_value & 1) else 1.0
	_pose = Model.instantiate()
	add_child(_pose)
	rig = _pose.get_node("Skeleton3D")
	rig.get_node("Carapace").extra_cull_margin = .65
	for i in rig.get_bone_count():
		_joints[rig.get_bone_name(i)] = i
	_base = rig.get_bone_rest(_joints.Thorax).origin
	for limb in ["LFore", "RFore", "LHind", "RHind"]:
		_hips.append(_joints[limb+"Hip"])
		_knees.append(_joints[limb+"Knee"])
	_hooves.assign([_joints.LHindHoof, _joints.RHindHoof])
	sample(0, 0, 0, 0)

func _bend(bone: int, pitch: float, yaw: float, roll: float) -> void:
	rig.set_bone_pose_rotation(bone, Quaternion.from_euler(Vector3(pitch, yaw, roll)))

static func _pulse(age: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start, peak, age) * (1.0 - smoothstep(peak, end, age))

# During stance the hoof travels back at ground speed. Two-link IK keeps
# the knee on its own side of the leg while the thorax rises and twists.
func _foot(i: int, inverse: Transform3D, phase: float, run: float,
		pounce: float, turn: float, curl: float, twitch: float) -> void:
	var hip := _hips[i]
	var knee := _knees[i]
	var socket := _base + rig.get_bone_rest(hip).origin
	var thigh := rig.get_bone_rest(knee).origin
	var hoof: Vector3 = FEET[i]
	var calf := hoof - socket - thigh
	var d := 1.0 if i < 2 else -1.0
	var side := signf(hoof.x)
	var step := fposmod(phase + float(OFFSETS[i]), 1.0)
	var recovery := clampf((step - DUTY)/(1.0 - DUTY), 0, 1)
	var lift := pow(sin(PI*recovery), 2.0) * run
	var reach := DUTY*.5 - step + smoothstep(0, 1, recovery)
	var contact := Vector3(side*(.214+.058*lift), .004+.134*lift, d*.252)
	if i >= 2:
		contact.x += side * (.023+.036*lift)
		contact.z += .057
		contact.y += (.106 if i == 2 else .087) - .037*lift
	contact.z += reach * (STRIDE / SCALE) * run - side*.061*turn
	contact.z += pounce * (.28 if i < 2 else .056)
	contact.y += pounce * (.084 if i < 2 else .021)
	var local := inverse * contact + _base
	local = local.lerp(Vector3(side*.091, .188+.044*twitch, .06-d*.068), curl)
	var axis := local - socket
	var length := clampf(axis.length(), absf(thigh.length()-calf.length())+.0001,
		thigh.length()+calf.length()-.0001)
	axis = axis.normalized()
	var pole := Vector3(side*.26, .32, d)
	var radial := (pole-axis*pole.dot(axis)).normalized()
	var along := (thigh.length_squared()-calf.length_squared()+length*length)/(2.0*length)
	var bend := sqrt(maxf(0.0, thigh.length_squared()-along*along))
	var pivot := axis*along + radial*bend
	var q := Quaternion(thigh.normalized(), pivot.normalized())
	var r := Quaternion(calf.normalized(), (axis*length-pivot).normalized())
	rig.set_bone_pose_rotation(hip, q)
	rig.set_bone_pose_rotation(knee, q.inverse()*r)
	if i >= 2:
		# Keep the broad sole level during stance, flex it through recovery.
		var flex := -1.09*lift*cos(PI*recovery)
		var sole := inverse.basis.get_rotation_quaternion()*Quaternion(Vector3.RIGHT, flex)
		var tuck := Quaternion(Vector3.RIGHT, -.82+.31*twitch)
		rig.set_bone_pose_rotation(_hooves[i-2], r.inverse()*sole.slerp(tuck, curl))

# Both wings fold nearly vertical in the source. Sweep outward and roll the
# leading edges over on the power stroke, letting the tips and lower pair trail.
func _wings(time: float, run: float, breath: float, bank: float, spread: float,
		fold: float, drop: float) -> void:
	var beat := time*TAU*5.15 + _phase
	var flap := sin(beat)*run
	var trail := sin(beat-.9)*run
	var pitch := .046*breath + .43*flap - .135*run + .12*spread - .114*fold - .39*drop
	var open := .057 + .793*run - .322*flap + .34*spread - .048*fold
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		_bend(_joints.LWing if i == 0 else _joints.RWing,
			pitch+s*.106*bank, -s*open, -s*(.84*run-.4*trail+.24*spread))
		_bend(_joints.LTip if i == 0 else _joints.RTip,
			.215*(trail-flap), s*.105*trail, s*.176*trail)
		_bend(_joints.LFan if i == 0 else _joints.RFan,
			.031*breath+.423*trail+.143*spread, -s*(.358*run-.19*trail+.17*spread), -s*.56*run)

## Heading 0 points to map +X. Age 0 is contact. 0/1 rake, 2 snap, 3 bite and wrench.
func sample(time: float, heading: float, distance: float, moving: float,
		attack_age: float = INF, death_age: float = INF, turn: float = 0.0, side: int = 0,
		burn: bool = false) -> void:
	_pose.visible = death_age == INF or death_age < (BURN_TIME if burn else DEATH_TIME)
	var dead := is_finite(death_age) and death_age >= 0.0
	if _pose.visible and dead:
		if not _remains:
			_remains = Remains.new()
			add_child(_remains)
			_remains.setup(rig.get_node("Carapace"), _phase)
		_remains.sample(death_age, burn, heading)
	elif _remains:
		_remains.restore()
	if not _pose.visible:
		return
	var age := death_age if dead and burn else -1.0
	var shot := INF if dead else attack_age
	var lead := -1.0 if side == 0 else 1.0
	var bite := side >= 2
	var claw := INF if bite else shot
	var mouth := shot if bite else INF
	var coil := _pulse(claw, -.15, -.076, -.003)
	var pounce := _pulse(shot, -.079, -.007, .185)
	var chop := _pulse(claw, -.064, .02, .233)
	var strike := _pulse(claw, -.062, .0, .105)
	# Widen the foreclaws to expose the jaws. The straight bite lunges
	# low, the rip holds the jaw closed through a lateral head toss.
	var open := _pulse(mouth, -.15, -.063, .0)
	var snap_bite := _pulse(mouth, -.081, .0, .143)
	var brace := _pulse(mouth, -.15, -.018, .219)
	var yank := _pulse(mouth, .0, .089, .27) if side == 3 else .0
	var hook := _pulse(mouth, -.15, -.061, .0) if side == 3 else .0
	var kick := _pulse(age, .0, .097, .275)
	var drop := smoothstep(.073, .327, age)
	var twitch := _pulse(age, .17, .304, .628)
	var fade := smoothstep(.98, BURN_TIME, age)
	var alive := 0.0 if dead and not burn else 1.0 - smoothstep(.0, .124, age)
	var run := clampf(moving, 0, 1)*alive
	var phase := fposmod(distance/STRIDE + _phase/TAU, 1.0)
	var gallop := sin(phase*TAU)*run
	var rise := -cos((phase-.084)*TAU*2.0)*run
	var breath := sin(time*4.1+_phase)*alive
	var watch := sin(time*2.36+_phase)*(1.0-run)*alive
	var bank := turn*alive
	var pitch := .025*breath + .127*gallop - .14*coil + .135*strike
	pitch += -.39*kick + .18*drop - .152*open + .225*snap_bite - .297*yank
	var twist := .05*gallop + lead*(.22*coil-.265*chop) - .11*bank
	twist += .286*hook - .493*yank
	var roll := .043*watch + .108*gallop - .18*bank + lead*(.166*coil-.14*chop)
	roll += .335*hook - .502*yank
	roll += _fall*(.434*kick + 1.69*drop + .058*twitch*sin(age*31.))
	var root := _base + Vector3(.024*gallop, -.044+.012*breath+.054*rise, -.024*gallop)
	root.y += -.047*coil + .106*pounce - .052*strike + .155*kick - .195*drop
	root.z += -.133*coil + .284*pounce - .137*kick - .192*drop
	root.x -= _fall*.168*drop
	root.y += .016*open + .059*snap_bite + .126*yank
	root.z += -.125*open + .211*snap_bite + .118*yank
	root.x += .125*hook - .147*yank
	var torso := Transform3D(Basis.from_euler(Vector3(pitch, twist, roll)), root)
	_pose.rotation.y = PI*.5-heading
	_pose.scale = Vector3.ONE * (SCALE * (1.0-.99*fade))
	rig.set_bone_pose_position(_joints.Thorax, root)
	rig.set_bone_pose_rotation(_joints.Thorax, torso.basis.get_rotation_quaternion())
	var inverse := torso.inverse()
	for i in 4:
		var curl := smoothstep(.024+.022*i, .298+.036*i, age)
		_foot(i, inverse, phase, run, pounce+.49*snap_bite, bank, curl, twitch*sin(42.*age+i*2.42))
	_bend(_joints.Skull, -.065*breath-.065*gallop-.128*coil+.153*chop+.38*drop-.247*open+.267*snap_bite-.312*yank,
		.184*watch*(1.0-brace)-.13*bank+.109*lead*chop+.245*hook-.385*yank,
		-.065*gallop+.276*hook-.52*yank)
	var jaw := .104+.078*breath+.178*run+.497*coil-.082*strike+.48*kick
	_bend(_joints.Jaw, jaw*(1.0-brace)+.994*open, 0, 0)
	var throat := rig.get_bone_rest(_joints.Gullet).origin
	rig.set_bone_pose_position(_joints.Gullet, throat + Vector3(0,-.069,-.153)*open)
	_wings(time, run, breath, bank, coil+brace, chop+yank, drop)
	_bend(_joints.Tail, .089*breath-.138*gallop-.13*coil+.186*chop+.39*kick,
		.26+.148*watch+.176*gallop+.27*bank+lead*.279*chop-(.18+.63*_fall)*drop, 0)
	_bend(_joints.Barb, .089*watch-.149*rise-.56*drop,
		.183*sin(time*3.84+_phase)*alive+.234*gallop+.26*bank-.916*_fall*drop, 0)
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var active := s == lead
		var low := drop if s != _fall else .0
		var wind := coil if active else .21*coil
		var slash := chop if active else -.27*chop
		var snap := strike if active else -.22*strike
		var sweep := s*.165*gallop + .052*breath + s*.044*watch
		# Level the scan's high left blade and low right blade before the
		# backswing. Pull the off hand out of the leading claw's path.
		_bend(_joints.LScythe if i == 0 else _joints.RScythe,
			-s*.215+sweep-.28*run-.64*wind+.73*slash-.59*kick+.318*drop-.553*brace+.153*yank,
			s*(.062+.128*run+.413*wind-.271*slash+.32*kick+.36*drop-.641*low+.672*brace),
			-s*(.043*breath+.31*wind+.164*run+.31*drop-.61*low+.356*brace))
		_bend(_joints.LHook if i == 0 else _joints.RHook,
			-s*.101-.126*rise-.31*wind+.412*snap+.44*drop+.20*twitch*sin(age*38.+s),
			s*(.064*watch-.173*slash-.49*drop+.49*low), 0)
