extends RefCounted
## Shared by the study and the live medic. Motion along the ground is
## supplied by the pull service. The local rig faces +Z toward the caster.
const Motion := preload("res://scripts/visuals/capture_motion.gd")
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const PLATE := Vector3(0.,.219,.255)
var bones: Skeleton3D
var _ids := {}
var _offset := {}

func _init(skeleton: Skeleton3D) -> void:
	bones = skeleton
	for i in bones.get_bone_count():
		var key := bones.get_bone_name(i)
		_ids[key] = i
		_offset[key] = bones.get_bone_rest(i).origin

func _plate() -> Transform3D:
	return bones.global_transform*bones.get_bone_global_pose(_ids.Chest)

func contact() -> Vector3:
	return _plate()*PLATE

func normal() -> Vector3:
	return _plate().basis.z.normalized()

func _turn(joint: String, parent: Basis, basis: Basis) -> void:
	bones.set_bone_pose_rotation(_ids[joint],(parent.transposed()*basis).get_rotation_quaternion())

# Solve against ankle targets in the pelvis frame. A raised sole lags the
# lift, then the forward heel catches and the trailing knee folds under.
func _leg(side: String, sign_x: float, hip: Transform3D, air: float, trail: float,
		plant: float, hang: float, step: float) -> void:
	var lead := side=="R"
	var tilt := (.69 if lead else 1.09)*trail+(-.09 if lead else 1.39)*plant+.16*step
	var yaw := sign_x*(.10+.16*hang+.12*trail)
	var foot := Basis(Y,yaw)*Basis(X,tilt)
	var height := .199*cos(tilt)+maxf(.249*sin(tilt),-.113*sin(tilt))
	var at := Vector3(.047+sign_x*(.20+.085*trail+.072*hang+.026*plant),
			height+(0. if lead else .005*plant)+air+.12*step+(.103 if lead else .233)*trail,
			-.035-sign_x*.04-(.43 if lead else .60)*trail-sign_x*.211*hang
			+(.154 if lead else -.082)*plant)
	var upper: Vector3 = _offset["Shin"+side]
	var lower: Vector3 = _offset["Boot"+side]
	var span: Vector3 = at-hip*(_offset["Thigh"+side] as Vector3)
	var axis := span.normalized()
	var along := (span.length_squared()+upper.length_squared()-lower.length_squared())/(2.*span.length())
	var aim := Z+X*(.31+1.06*plant)*sign_x
	if not lead: aim = aim.lerp(Vector3.DOWN+.46*Z+.064*X,plant)
	var pole := aim.slide(axis).normalized()
	var knee := axis*along+pole*sqrt(maxf(0.,upper.length_squared()-along*along))
	var thigh := Basis(Quaternion(upper.normalized(),knee.normalized()))
	var shin := Basis(Quaternion(lower.normalized(),(span-knee).normalized()))
	_turn("Thigh"+side,hip.basis,thigh)
	_turn("Shin"+side,thigh,shin)
	_turn("Boot"+side,shin,foot)

func sample(age: float, pull_duration: float, stun_seconds: float) -> void:
	# Lift and release scale with pull duration. Compression, rebound and
	# the stumble use seconds from impact so the kneel retains its weight.
	var u := age/pull_duration
	var t := age-pull_duration
	var lift := 1.19*Motion.lift(u)
	var snap := smoothstep(0.,.14,u)*(1.-smoothstep(.14,.40,u))
	var tow := smoothstep(.06,.48,u)*(1.-smoothstep(Motion.LET_GO,.92,u))
	var release := smoothstep(Motion.LET_GO,.91,u)
	var tuck := release*(1.-smoothstep(.21,.66,t))
	var hit := smoothstep(0.,.083,t)*(1.-smoothstep(.083,.246,t))
	var bounce := smoothstep(.19,.27,t)*(1.-smoothstep(.27,.41,t))
	var recovery := smoothstep(stun_seconds,stun_seconds+.38,age)
	var stagger := smoothstep(.71,.99,u)
	var hang := stagger*(1.-recovery)
	var breath := sin(age*2.5)*(1.-smoothstep(0.,.18,u)+recovery)
	var wobble := hang*sin(t*8.1)*exp(-maxf(t,0.)*2.2)
	var shift := Vector3(.052*wobble-.023*hit,
			lift+.006*breath-.032*snap-.071*tow-.11*hang-.336*tuck-.120*hit-.014*bounce,
			.066*snap+.048*tow+.071*tuck+.053*hit)
	var hip := Transform3D(Basis(Y,.22*tow-.16*hang)*Basis(X,.99*tuck+.16*hit),_offset.Hips+shift)
	bones.set_bone_pose(_ids.Hips,hip)
	var chest := Basis(Z,.18*tow-.14*hang+.13*wobble-.109*tuck)*Basis(Y,.10*snap-.29*tow+.31*tuck)
	chest *= Basis(X,.015*breath-.284*snap+.16*tow+.44*hang+.93*tuck+.17*hit+.063*bounce)
	_turn("Chest",hip.basis,chest)
	var head := Basis(Y,.114*breath-.25*hang+.24*tow)
	head *= Basis(X,-.32*snap-.19*tow+.43*hang+.56*tuck+.57*hit+.18*bounce)
	_turn("Head",chest,head)
	for side in ["R","L"]:
		var lead: bool = side=="R"
		var sign_x := -1. if lead else 1.
		# The left knee comes up first. Take a short balancing step with
		# the right foot, then hold the staggered stance through the stun.
		var lag := .056 if lead else 0.
		var trail := smoothstep(.13,.59,u-lag)*(1.-smoothstep(.61,.99,u))
		var rise := smoothstep(.47,.65,t) if lead else smoothstep(.24,.46,t)
		var plant := release*(1.-rise)
		var step := (2. if lead else 4.)*rise*(1.-rise)
		var regain := smoothstep(0.,.19,age-stun_seconds-(.19 if lead else 0.))
		step += 1.9*regain*(1.-regain)
		_leg(side,sign_x,hip,lift,trail,plant,stagger*(1.-regain),step)
		# The free arm reaches down while the emitter swings wide of the fall.
		var whip := smoothstep(.11,.56,u-lag)*(1.-smoothstep(Motion.LET_GO,.86,u-lag))
		var reach := smoothstep(.57,.88,u)*(1.-smoothstep(.88,1.05,u))
		var swing := (.89 if lead else 1.19)*whip-(.49 if lead else .42)*reach
		var open := (.31 if lead else .11)*step+.63*tow+.086*sign_x*snap+(.95 if lead else -.154)*tuck
		var upper := Basis(Z,sign_x*(.02+open))
		upper *= Basis(X,-.09+.021*breath+swing+(.48 if lead else .44)*tuck+.29*hit)
		var fore := Basis(Y,-.12*sign_x)*Basis(Z,sign_x*((.1 if lead else .025)+(.59 if lead else -.085)*tuck))
		fore *= Basis(X,-.36+.28*hang+.71*swing-.14*wobble-(.48 if lead else .03)*tuck-(.68-.103*hit)*hit)
		_turn("Upper"+side,chest,upper)
		_turn("Fore"+side,upper,fore)
		_turn("Hand"+side,fore,fore*Basis(X,.065+.23*whip+.15*hang+(.74 if lead else -.51)*tuck))
