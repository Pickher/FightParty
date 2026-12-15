extends Node3D
## One local unit is one body diameter. +X at heading zero, +Y up.
## The owner supplies motion, the two strike times, and actual projectile hits.
const Rig = preload("res://scripts/visuals/brood_lord_rig.gd")
const Larva = preload("res://scripts/visuals/broodling_actor.gd")
const Burst = preload("res://scripts/visuals/brood_burst.gd")
const MODEL_PATH := "res://assets/models/brood_lord/brood_lord.glb"
const DIAMETER := 2.5
const FALL_TIME := 0.92
const DEATH_TIME := FALL_TIME + 1.31
const CHARGE := 0.24
const HEIGHT := 0.625

var heading := 0.0
var height := HEIGHT
var wreck_age := -1.0
var rig := Rig.new()
var _pose := Node3D.new()
var _clutches: Array[Larva] = []
var _ages := [INF, INF]
var _time := 0.0
var _phase := 0.0
var _thrust := 0.0
var _bank := 0.0
var _yaw := 0.0
var _drift := Vector3.ZERO
var _start := Transform3D.IDENTITY
var _crash: Burst

func setup(model: PackedScene, _bounds: AABB, facing: float, seed_value: int = 0) -> bool:
	if not model or _pose.get_parent():
		return false
	add_child(_pose)
	_pose.add_child(rig)
	if not rig.bind(model):
		return false
	rig.position = -Rig.CENTER / Rig.WIDTH
	rig.scale = Vector3.ONE / Rig.WIDTH
	for side in 2:
		var larva := Larva.new()
		_pose.add_child(larva)
		larva.setup()
		larva.pose(1.0, 0.0)
		_clutches.append(larva)
	heading = facing
	_phase = fposmod(seed_value*2.399963,TAU)
	_time = _phase/2.32
	_animate()
	return true

# Negative ages are anticipation only. Never launch on a local timer.
func prepare(side: int, remaining: float) -> void:
	if wreck_age < 0.0 and side in [0,1] and remaining > 0.0:
		_ages[side] = -remaining

func cancel_preparation() -> void:
	for i in 2:
		if _ages[i] < 0.0:
			_ages[i] = INF

func fire_at(_mode: String, _offset: Vector2, age: float, side: int) -> void:
	if wreck_age < 0.0 and side in [0,1]:
		_ages[side] = maxf(age,0.0)
		_animate()

func advance(dt: float, desired: float, distance: float, aim: float = NAN) -> void:
	if dt <= 0.0 or not visible:
		return
	if wreck_age >= 0.0:
		_fall(dt)
		return
	var acceleration := 1.0 - exp(-dt*6.2)
	_thrust = lerpf(_thrust, clampf(absf(distance)/dt,0.0,1.0), acceleration)
	var delta := angle_difference(heading, desired)
	var turn := clampf(delta*6.8,-3.7,3.7)
	heading = rotate_toward(heading,desired,absf(turn)*dt)
	_bank = lerpf(_bank,turn/3.7,1.0-exp(-dt*5.0))
	var look := clampf(angle_difference(aim, heading),-0.44,0.44) if is_finite(aim) else 0.0
	_yaw = lerpf(_yaw,look,1.0-exp(-dt*7.0))
	_time += dt
	_phase += dt*(2.48+2.16*_thrust)
	for i in 2:
		_ages[i] = minf(-0.00001,_ages[i]+dt) if _ages[i]<0.0 else _ages[i]+dt
	_animate()

func _bend(id: int, pitch: float, yaw: float, roll: float) -> void:
	rig.set_bone_pose_rotation(id, Quaternion.from_euler(Vector3(pitch,yaw,roll)))

func _animate() -> void:
	var breath := sin(2.32*_time)
	var beat := sin(_phase)
	var wind := Vector2.ZERO
	var kick := Vector2.ZERO
	for i in 2:
		var t: float = _ages[i]
		wind[i] = smoothstep(-CHARGE,0.0,t) * (1.0-smoothstep(-0.045,0.063,t))
		kick[i] = smoothstep(-0.046,0.038,t)*(1.0-smoothstep(0.038,0.26,t))
	var load := maxf(wind.x,wind.y)
	var push := maxf(kick.x,kick.y)
	height = HEIGHT + 0.034*beat + 0.014*breath + 0.022*load - 0.041*push
	var lean := 0.142*_thrust + 0.052*cos(_phase) - 0.19*load + 0.214*push
	var roll := 0.388*_bank + 0.034*sin(1.57*_time) + 0.129*(kick.x-kick.y)
	_pose.rotation = Vector3(lean, PI*0.5-heading, roll)
	_pose.position = Vector3.UP*height + Vector3(cos(heading),0,sin(heading))*(0.038*push-0.034*load)
	rig.set_bone_pose_scale(0, Vector3(1.0+0.014*breath,1.0+0.05*breath+0.084*load,1.0))
	# A change in bearing reaches the tail after the thorax banks.
	for j in 4:
		var phase := _phase - 0.77*j
		_bend(1+j, 0.147*sin(phase)+0.046*_thrust+0.104*push,
			0.144*sin(phase*0.71)+0.236*_bank, -0.102*_bank+0.038*cos(phase))
	_bend(Rig.HEAD, -0.044*breath-0.11*load+0.178*push, _yaw, -0.14*_bank)
	var wave := Vector2(-1,-1)
	var pressure := Vector2.ZERO
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var b := Rig.LEFT + i*Rig.PER_SIDE
		var swing := _phase+s*0.18
		var lift := 0.124+0.115*_thrust
		var flare := wind[i]-kick[i]
		_bend(b, 0.056*cos(swing), s*(0.042+0.098*_thrust+0.145*flare),
			s*(lift*sin(swing)+0.103*flare) - 0.145*_bank)
		_bend(b+1, -0.134*sin(swing-0.8),s*(0.109*flare+0.083*cos(swing-0.55)),
			s*(lift*1.18*sin(swing-0.86)+0.115*flare))
		_bend(b+2, -0.214*sin(swing-1.51)+0.176*kick[i],s*(0.091*beat-0.126*kick[i]),0.0)
		_bend(b+3, -0.102*sin(swing-0.63),s*(0.085*flare+0.027*beat),s*0.068*cos(swing))
		_bend(b+4, -0.138*sin(swing-1.09)+0.33*kick[i],-s*0.112*kick[i],0.0)
		var open := 0.158+0.105*breath+0.39*load+0.25*push
		_bend(b+5, -0.22*open,s*open,0.0)
		_bend(b+6, 0.86*open,0.45*s*open,0.0)
		var t: float = _ages[i]
		var buildup := smoothstep(-CHARGE,0.02,t)
		if t < 0.08:
			wave[i] = lerpf(-0.05,0.66,buildup)
		var full := 1.0 - smoothstep(-0.018,0.054,t)*(1.0-smoothstep(0.16,1.24,t))
		pressure[i] = (0.28+0.13*sin(2.32*_time+s*0.59))*full + wind[i]
		for k in 4:
			var scale_y := 1.0 + 0.095*sin(2.96*_time-0.61*k+s*0.49)
			scale_y += 0.45*maxf(0.0,1.0-absf(wave[i]-Rig.SACS[k].z)*6.2)
			scale_y *= lerpf(0.19,1.0,full) if k == 3 else 1.0
			rig.set_bone_pose_scale(b+Rig.CLUTCH+k, Vector3(1,scale_y,1))
		var bud := _clutches[i]
		bud.visible = t < 0 and t > -0.15
		if bud.visible:
			var growth := smoothstep(-0.15,-0.012,t)
			bud.position = _port(i,growth)
			bud.scale = Vector3.ONE*maxf(0.001,growth)/DIAMETER
	rig.shell.set_shader_parameter("wave",wave)
	rig.shell.set_shader_parameter("pressure",pressure)

func _port(side: int, rise: float) -> Vector3:
	var i := Rig.LEFT + Rig.PER_SIDE*side + Rig.CLUTCH+3
	var socket := rig.get_bone_global_pose(i).origin
	return rig.transform*socket + Vector3(0,0.113,0.095)*rise

func launch_pose(side: int) -> Transform3D:
	return _pose.transform*Transform3D(Basis.IDENTITY,_port(side,1.0))

func muzzle_screen_offset(_mode: String, side: int) -> Vector2:
	var p := launch_pose(side).origin
	return Vector2(p.x,p.z)

func muzzle_direction_world(_mode: String, side: int) -> Vector3:
	return (launch_pose(side).basis * Vector3.BACK).normalized()

func destroy() -> void:
	if wreck_age >= 0.0:
		return
	_start = _pose.transform
	wreck_age = 0.0
	_crash = Burst.new()
	add_child(_crash)
	_crash.scale = Vector3.ONE/DIAMETER
	_crash.setup(true, int(_phase*100))
	for bud in _clutches:
		bud.hide()
	rig.shell.set_shader_parameter("wave",Vector2(-1,-1))

func _fall(dt: float) -> void:
	wreck_age += dt
	var t := wreck_age
	var f := minf(t/FALL_TIME,1.0)
	var break_time := t-FALL_TIME
	var drop := smoothstep(0.13,1.0,f*f)
	var spasm := sin(PI*f)
	var buck := sin(PI*smoothstep(0,0.32,f))
	height = lerpf(_start.origin.y,0.094,drop)+0.081*buck
	_drift = Vector3(cos(heading),0,sin(heading))*(0.42*f-0.11*f*f)
	_drift += Vector3(-sin(heading),0,cos(heading))*(0.156*f*f)
	_pose.position = _drift + Vector3.UP*height
	var neutral := Basis(Vector3.UP,PI*0.5-heading-0.57*f*f)
	var yaw := _start.basis.slerp(neutral,smoothstep(0,1,f))
	_pose.basis = yaw * Basis.from_euler(Vector3(-0.38*buck+0.68*spasm,0,0.91*spasm))
	var shock := 1.0-smoothstep(0.0,0.17,break_time)
	rig.shell.set_shader_parameter("trauma", maxf(buck,0.71*pow(f,4.0))*shock)
	rig.shell.set_shader_parameter("fracture",break_time)
	# Keep the last failing wingbeat and the curled abdomen at contact.
	if break_time < dt:
		for i in 2:
			var b := Rig.LEFT+i*Rig.PER_SIDE
			var s := -1.0 if i==0 else 1.0
			_bend(b, -0.18*spasm, s*0.26*spasm, s*(0.56*buck-0.41*spasm))
			_bend(b+1, -0.27*spasm, s*0.13*spasm, s*0.32*sin(f*TAU)*spasm)
			_bend(b+5, -0.17,s*0.64,0)
		for j in 4:
			_bend(j+1,0.32*sin(5.2*f-0.9*j)*spasm+0.048*f,0.32*spasm,0)
	_crash.position = _drift
	_crash.sample(break_time)
	if is_finished():
		hide()

func is_finished() -> bool:
	return wreck_age >= DEATH_TIME
