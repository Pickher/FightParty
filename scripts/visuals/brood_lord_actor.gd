extends Node3D
## One local unit is one body diameter. +X at heading zero, +Y up.
## The owner supplies motion, the two strike times, and actual projectile hits.
const Rig = preload("res://scripts/visuals/brood_lord_rig.gd")
const Larva = preload("res://scripts/visuals/broodling_actor.gd")
const Flight = preload("res://scripts/visuals/brood_lord_flight.gd")
const Burst = preload("res://scripts/visuals/brood_burst.gd")
const MODEL_PATH := "res://assets/models/brood_lord/brood_lord.glb"
const DIAMETER := 2.5
const FALL_TIME := 0.92
const DEATH_TIME := FALL_TIME + 1.31
const CHARGE := 0.24
const HEIGHT := 0.625
const RELOAD_TIME := 1.40
const EMERGE := 0.36
const CLEAR_SHELL := 0.82

var heading := 0.0
var height := HEIGHT
var wreck_age := -1.0
var rig := Rig.new()
var _pose := Node3D.new()
var _clutches: Array[Larva] = []
# Independent visual clocks. Aiming or losing a target never adds or spends a larva.
var _ages := [INF, INF]
var _lead := [INF, INF]
var _released := [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _fall_from: Array[Transform3D] = []
var _time := 0.0
var _phase := 0.0
var _thrust := 0.0
var _bank := 0.0
var _yaw := 0.0
var _drift := Vector3.ZERO
var _start := Transform3D.IDENTITY
var _crash: Burst

func setup(model: PackedScene, _bounds: AABB, facing: float, seed_value: int = 0, initially_full: bool = true) -> bool:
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
		add_child(larva)
		larva.setup()
		_clutches.append(larva)
		if not initially_full:
			_ages[side] = 0.15 if side == 0 else 0.0
	heading = facing
	_phase = fposmod(seed_value*2.399963,TAU)
	_time = _phase/2.32
	_animate()
	return true

func _ready_to_release(side: int) -> bool:
	return wreck_age < 0.0 and side in [0,1] and _ages[side] >= RELOAD_TIME

func reserve_count() -> int:
	return int(_ready_to_release(0)) + int(_ready_to_release(1))

func prepare(side: int, remaining: float) -> void:
	if _ready_to_release(side) and remaining > 0.0:
		_lead[side] = remaining

func cancel_preparation() -> void:
	_lead.fill(INF)

# Detach the actual resting insect before the parent recoils. The flight's
# spare mesh becomes the next hatchling, hidden inside the emptied chamber.
func fire_at(_mode: String, _offset: Vector2, age: float, side: int, flight: Flight = null) -> bool:
	if not _ready_to_release(side):
		return false
	var stored := _clutches[side]
	_released[side] = stored.transform.orthonormalized()
	if flight:
		var replacement := flight.take_reserve(stored)
		add_child(replacement)
		replacement.setup()
		_clutches[side] = replacement
	_lead[side] = INF
	_ages[side] = maxf(age,0.0)
	_animate()
	return true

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
		_ages[i] += dt
		_lead[i] = maxf(0.0,_lead[i]-dt)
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
		wind[i] = 1.0 - smoothstep(0.0,CHARGE,_lead[i])
		if t < 0.09:
			wind[i] = 1.0 - smoothstep(0.0,0.09,t)
		kick[i] = smoothstep(0.0,0.065,t)*(1.0-smoothstep(0.065,0.31,t))
	var load := maxf(wind.x,wind.y)
	var push := maxf(kick.x,kick.y)
	height = HEIGHT + 0.034*beat + 0.014*breath + 0.022*load - 0.041*push
	var lean := 0.142*_thrust + 0.052*cos(_phase) - 0.113*load + 0.139*push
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
		_bend(b, 0.056*cos(swing), s*(0.042+0.098*_thrust+0.169*flare),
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
		# The pulse now travels from the large anterior sac back to the
		# smaller dorsal pore after firing. No glow wave for an idle full side.
		if t < CLEAR_SHELL:
			wave[i] = lerpf(0.59,0.07,smoothstep(0.07,CLEAR_SHELL,t))
		var brood := smoothstep(0.06,EMERGE,t)*(1.0-smoothstep(0.59,CLEAR_SHELL,t))
		pressure[i] = 0.24+0.10*sin(2.32*_time+s*0.59)+0.83*brood
		for k in 4:
			var scale_y := 1.0 + 0.095*sin(2.96*_time-0.61*k+s*0.49)
			scale_y += 0.62*maxf(0.0,1.0-absf(wave[i]-Rig.SACS[k].z)*6.2)
			rig.set_bone_pose_scale(b+Rig.CLUTCH+k, Vector3(1,scale_y,1))
		_place_reserve(i, s, t)
	rig.shell.set_shader_parameter("wave",wave)
	rig.shell.set_shader_parameter("pressure",pressure)

func _place_reserve(side: int, s: float, t: float) -> void:
	var larva := _clutches[side]
	larva.visible = t >= EMERGE
	if not larva.visible:
		return
	var drift := _time*3.81+s*1.92
	var coil := 1.0-smoothstep(0.0,0.16,_lead[side])
	# Float beside the tail with a little lag when the parent banks. Do
	# not inherit the thorax pitch or its recoil on the opposite strike.
	var facing := Basis(Vector3.UP, PI*0.5-heading+0.123*_bank)
	var dock := Vector3(s*(0.336+0.028*sin(drift)+0.065*coil),
		0.073+0.034*sin(drift+1.1)+0.036*coil,
		-0.459-0.053*_thrust+0.028*cos(drift*0.82)-0.064*coil)
	var aim := facing * Basis.from_euler(Vector3(0.074*cos(drift)-0.16*coil,
		-0.14*s+0.078*sin(drift),0.12*sin(drift*0.72)-0.16*_bank))
	var rest := Vector3.UP * (HEIGHT + 0.024*sin(_phase-0.55)) + facing*dock
	var emergence := smoothstep(EMERGE,CLEAR_SHELL,t)
	var travel := smoothstep(CLEAR_SHELL-0.14,RELOAD_TIME,t)
	var point := rest
	if t < RELOAD_TIME:
		var pore := Rig.LEFT + side*Rig.PER_SIDE + Rig.CLUTCH + 1
		var socket := rig.transform * rig.get_bone_global_pose(pore).origin
		# The curled body first clears the shell, then drifts aft on a
		# rising curve. Unfold its legs as it settles into the empty slot.
		var hatch := _pose.transform * (socket + Vector3(s*0.049*emergence,
			-0.065+0.217*emergence,-0.075*emergence))
		var rise := facing*Vector3(0.151*s,0.12,-0.164)
		var brake := facing*Vector3(0.055*s,0.095,0.072)
		point = hatch.bezier_interpolate(hatch+rise,rest+brake,rest,travel)
		aim = aim * Basis(Vector3.RIGHT,-0.63*(1.0-travel)) * Basis(Vector3.BACK,s*0.46*sin(PI*travel))
	larva.transform = Transform3D(aim.scaled(Vector3.ONE*maxf(0.01,emergence)/DIAMETER), point)
	var fold := lerpf(1.0,0.27+0.069*cos(drift),travel)
	larva.pose(lerpf(fold,1.0,coil), drift*0.78)

func launch_pose(side: int) -> Transform3D:
	if _ready_to_release(side):
		return _clutches[side].transform.orthonormalized()
	return _released[side]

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
		_fall_from.append(bud.transform)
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
	# Stored young fall with the parent. Detached projectiles live elsewhere.
	for i in 2:
		var larva := _clutches[i]
		if not larva.visible:
			continue
		var origin := _fall_from[i]
		var sink := smoothstep(0.21,1.0,f*f)
		var p := origin.origin + _drift*0.67
		p.y = lerpf(p.y,0.067,sink)
		var scale_left := 1.0 - smoothstep(0.71,1.0,f)
		larva.visible = f < 1.0
		larva.transform = Transform3D(origin.basis*Basis(Vector3.RIGHT,4.1*f*f),p).scaled_local(Vector3.ONE*maxf(.001,scale_left))
	_crash.position = _drift
	_crash.sample(break_time)
	if is_finished():
		hide()

func is_finished() -> bool:
	return wreck_age >= DEATH_TIME
