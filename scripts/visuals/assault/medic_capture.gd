extends RefCounted
## Shared by the study and the live medic. Motion along the ground is
## supplied by the pull service. The local rig faces +Z toward the caster.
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

# Two-link solve in the plane of the toes. Keep the boot sole on the
# floor when the heel lifts, then roll through the heel on the catch.
func _leg(side: String, sign_x: float, hip: Transform3D, drag: float, plant: float,
		hang: float, lift: float) -> void:
	var lead := side=="R"
	var tilt := (.38 if lead else .69)*drag-.235*plant+.16*lift
	var foot := Basis(Y,sign_x*(.10+.16*hang))*Basis(X,tilt)
	var height := .199*cos(tilt)+maxf(.249*sin(tilt),-.113*sin(tilt))
	var at := Vector3(.047+sign_x*(.20+.033*drag+.072*hang),height+.12*lift,
			-.035-sign_x*.04-(.34 if lead else .463)*drag-sign_x*.211*hang)
	var upper: Vector3 = _offset["Shin"+side]
	var lower: Vector3 = _offset["Boot"+side]
	var span: Vector3 = at-hip*(_offset["Thigh"+side] as Vector3)
	var axis := span.normalized()
	var along := (span.length_squared()+upper.length_squared()-lower.length_squared())/(2.*span.length())
	var pole := (foot.z+X*.24*sign_x).slide(axis).normalized()
	var knee := axis*along+pole*sqrt(maxf(0.,upper.length_squared()-along*along))
	var thigh := Basis(Quaternion(upper.normalized(),knee.normalized()))
	var shin := Basis(Quaternion(lower.normalized(),(span-knee).normalized()))
	_turn("Thigh"+side,hip.basis,thigh)
	_turn("Shin"+side,thigh,shin)
	_turn("Boot"+side,shin,foot)

func sample(age: float, pull_duration: float, stun_seconds: float) -> void:
	var u := age/pull_duration
	var t := age-pull_duration
	var snap := smoothstep(0.,.12,u)*(1.-smoothstep(.12,.40,u))
	var drag := smoothstep(.06,.50,u)*(1.-smoothstep(-.08,.18,t))
	var scrape := drag*sin(24.*age)
	var whip := smoothstep(.13,.55,u)*(1.-smoothstep(-.04,.24,t))
	var stop := smoothstep(-.055,.14,t)*(1.-smoothstep(.14,.44,t))
	var recovery := smoothstep(stun_seconds,stun_seconds+.38,age)
	var stagger := smoothstep(-.09,.17,t)
	var hang := stagger*(1.-recovery)
	var breath := sin(age*2.5)*(1.-smoothstep(0.,.18,u)+recovery)
	var wobble := hang*sin(t*6.1)*exp(-maxf(t,0.)*1.85)
	var shift := Vector3(.022*wobble-.04*stop,.006*breath-.033*snap-.117*drag-.11*hang-.139*stop+.007*scrape,
			.081*snap+.049*drag+.073*stop)
	var hip := Transform3D(Basis(Y,.105*drag-.16*hang),_offset.Hips+shift)
	bones.set_bone_pose(_ids.Hips,hip)
	var chest := Basis(Z,.077*drag-.123*hang+.145*wobble)*Basis(Y,.11*snap-.13*drag)
	chest *= Basis(X,.015*breath-.25*snap+.125*drag+.44*hang+.34*stop)
	_turn("Chest",hip.basis,chest)
	var head := Basis(Y,.114*breath-.24*hang)*Basis(X,-.32*snap-.22*whip+.43*hang+.29*stop-.053*scrape)
	_turn("Head",chest,head)
	for side in ["R","L"]:
		var lead: bool = side=="R"
		var sign_x := -1. if lead else 1.
		var catch := smoothstep(-.12,.02,t)*(1.-smoothstep(.02,.15,t)) if lead else 0.
		var step := smoothstep(-.17,-.04,t)*(1.-smoothstep(-.04,.09,t)) if lead else 0.
		# Regain footing one boot at a time once the stun wears off.
		var regain := smoothstep(0.,.19,age-stun_seconds-(.19 if lead else 0.))
		step += 1.9*regain*(1.-regain)
		_leg(side,sign_x,hip,drag,catch,stagger*(1.-regain),step)
		# The heavy emitter takes longer to swing forward than the free hand.
		var follow := smoothstep(.18,.63,u)*(1.-smoothstep(.01,.29,t)) if lead else whip
		var swing := (.74 if lead else 1.03)*follow-(.48 if lead else .83)*stop+.071*sign_x*scrape
		var open := (.23*drag+.20*stop+sign_x*.13*snap)
		var upper := Basis(Z,sign_x*(-.17+open))*Basis(X,-.09+.021*breath+swing)
		var fore := Basis(Y,-.12*sign_x)*Basis(Z,-.18*sign_x)
		fore *= Basis(X,-.36+.28*hang+.71*swing-.14*wobble)
		_turn("Upper"+side,chest,upper)
		_turn("Fore"+side,upper,fore)
		_turn("Hand"+side,fore,fore*Basis(X,.065+.23*whip+.15*hang))
