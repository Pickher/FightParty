extends Node3D
## Expedition heavy infantry. The transport owns free fall. On the ground the
## same skeleton is sampled from travel distance and the last weapon event.
const Model := preload("res://assets/models/expedition_demolisher/expedition_demolisher.glb")
const Pose := preload("res://scripts/visuals/assault/demolisher_pose.gd")
const Barrel := preload("res://scripts/visuals/assault/demolisher_barrel.gd")
const Damage := preload("res://scripts/visuals/assault/demolisher_damage.gd")
const Trails := preload("res://scripts/visuals/ground_trails.gd")
const CONTACT := .80
const CELLS_TO_METRES := 1.95
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
var player: AnimationPlayer
var skeleton: Skeleton3D
var pose := Pose.new()
var _tubes: Array[Barrel] = []
var _ports := PackedInt32Array()
var _legs := PackedInt32Array()
var _hips: int
var _chest: int
var _fx := Trails.new()
var _dropping := false
var _damage: Damage

func setup() -> void:
	var model: Node3D = Model.instantiate()
	add_child(model)
	player = model.find_child("AnimationPlayer", true, false)
	skeleton = model.find_child("Skeleton3D", true, false)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_hips = skeleton.find_bone("Hips")
	_chest = skeleton.find_bone("Chest")
	for suffix in ["L","R"]:
		_ports.append(skeleton.find_bone("Upper"+suffix))
		_ports.append(skeleton.find_bone("Gauntlet"+suffix))
		for joint in ["Thigh","Shin","Boot"]:
			_legs.append(skeleton.find_bone(joint+suffix))
		var tube := Barrel.new()
		add_child(tube)
		tube.setup()
		_tubes.append(tube)
	add_child(_fx)
	_fx.setup(48)
	pose_drop(-CONTACT)

func pose_drop(t: float) -> void:
	if not _dropping:
		skeleton.reset_bone_poses()
		player.play("drop")
		_dropping = true
		_fx.hide()
		if _damage: _damage.clear()
	player.seek(clampf(t + CONTACT, 0., player.current_animation_length), true)
	# The sleeves telescope out only after touchdown, below the hatch plane.
	var extend := smoothstep(.025,.34,t)
	for i in 2:
		var barrel := _tubes[i]
		barrel.visible = extend>0.
		if not barrel.visible: continue
		var s: int = Pose.SIDES[i]
		var elbow := skeleton.get_bone_global_pose(_ports[2*i+1])
		var axes := elbow.basis*Pose.axis(s).transposed()
		var base := elbow.origin+axes*Vector3(.14*(1.-extend),.158*extend,.106*s*extend)
		barrel.transform = Transform3D(axes.scaled_local(Vector3(.21+.79*extend,.55+.45*extend,.55+.45*extend)),base)
		barrel.sample(0.,.18*extend)

func muzzle(side: int) -> Vector3:
	return pose.muzzle(side)

static func launch_point(side: int) -> Vector3:
	var release := Pose.new()
	release.sample(0.,0.,0.,side,0.,-1.,-1.,false,0.)
	return release.muzzle(side)

func sample(time: float, distance := 0., velocity := 0., side := 1, shot_age := INF,
		overload_age := -1., death_age := -1., corrode := false, turn := 0.) -> void:
	if _dropping:
		player.stop(true)
		skeleton.reset_bone_poses()
		_dropping = false
	pose.sample(time-maxf(0.,death_age),distance,velocity,side,shot_age,overload_age,death_age,corrode,turn)
	var hip_inverse := pose.hips.affine_inverse()
	var chest_inverse := pose.chest.affine_inverse()
	skeleton.set_bone_pose(_hips,pose.hips)
	skeleton.set_bone_pose(_chest,hip_inverse*pose.chest)
	var boost := Pose.pulse(overload_age,0.,.18,14.55,15.)
	for i in 2:
		skeleton.set_bone_pose(_ports[2*i],chest_inverse*pose.upper[i])
		skeleton.set_bone_pose(_ports[2*i+1],pose.upper[i].affine_inverse()*pose.gun[i])
		skeleton.set_bone_pose(_legs[3*i],hip_inverse*pose.thigh[i])
		skeleton.set_bone_pose(_legs[3*i+1],pose.thigh[i].affine_inverse()*pose.shin[i])
		skeleton.set_bone_pose(_legs[3*i+2],pose.shin[i].affine_inverse()*pose.boot[i])
		var firing: bool = Pose.SIDES[i]==side
		var heat := .105+.19*boost if death_age<0. else 0.
		if firing: heat += .84*Pose.pulse(shot_age,-.156,-.016,.065,.47)
		_tubes[i].show()
		_tubes[i].transform = pose.rail[i]
		if death_age>2.65:
			var fade := 1.-smoothstep(2.65,3.12,death_age)
			_tubes[i].visible = fade>.002
			_tubes[i].scale = Vector3.ONE*maxf(.001,fade)
		_tubes[i].sample(pose.kick if firing else 0.,heat,smoothstep(.28,1.57,death_age) if corrode else 0.)
	_fx.visible = death_age<0. and (boost>0. or (shot_age>=0. and shot_age<.25))
	if _fx.visible:
		_fx.begin()
		if boost>0.: _vents(overload_age,boost)
		if shot_age>=0. and shot_age<.25: _discharge(shot_age,side)
		_fx.finish()
	if death_age>=0.:
		if not _damage:
			_damage = Damage.new()
			add_child(_damage)
			_damage.setup(skeleton.get_node("Demolisher"))
		_damage.sample(pose,death_age,corrode)
	elif _damage: _damage.clear()

func _discharge(t: float, side: int) -> void:
	var port := muzzle(side)
	var barrel := pose.rail[int(side>0)].basis
	var hot := 1.-smoothstep(.019,.117,t)
	_fx.glow(port,Vector3.ONE*.45,Color(1.,.37,.05,hot))
	_fx.streak(port,port+barrel.x*(.26+.42*hot),.19,Color(1.,.87,.45,hot))
	for j in 9:
		var u := clampf(t/(.143+.01*j),0.,1.)
		var spread := Y.rotated(X,2.4*j)
		var v := barrel*(X*(.42+.36*sin(4.*j))+spread*.43)
		var p := port+v*(1.-pow(1.-u,2.))-Y*.21*u*u
		_fx.streak(p-v*.18,p,.024,Color(1.,.5,.085,1.-u))

func _vents(t: float, power: float) -> void:
	var start := 1.-smoothstep(.24,.62,t)
	var flare := power*(.53+.32*start+.115*sin(29.*t))
	for s in [-1.,1.]:
		var outlet := pose.chest*Vector3(-.625,.28,.31*s)
		var back := pose.chest.basis*Vector3(-1.,.19,.21*s)
		_fx.glow(outlet,Vector3.ONE*(.41+.21*start),Color(.03,.64,1.,flare))
		_fx.streak(outlet,outlet+back*(.19+.45*start),.113,Color(.49,.99,1.,flare))
		for j in 6:
			var u := fposmod(t*(2.7+.16*j)+j*.391,1.)
			var v := back*(.53+.51*start)+Z*(.13*cos(j*4.))+Y*(.21*sin(2.*j))
			var p := outlet+u*v+Y*.31*u*u
			_fx.streak(p-v*.128,p,.027,Color(.19,.84,1.,power*(1.-u)))
		var strip := pose.rail[int(s>0)]
		_fx.streak(strip*Vector3(.415,.197,0.),strip*Vector3(.738,.19,0.),.067,Color(.1,.86,1.,flare))
