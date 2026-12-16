extends Node3D
## +Z forward. One skinned instance stays with the broodling through landing.
const MODEL := preload("res://assets/models/broodling/broodling_rig.glb")
const WIDTH := 0.50
const CENTER_HEIGHT := 0.12
var _rig: Skeleton3D
var _surface: MeshInstance3D
var _thorax: int
var _head: int
var _tail := PackedInt32Array()
var _wings := PackedInt32Array()
var _hooks := PackedInt32Array()
var _jaws := PackedInt32Array()
var _arms := PackedInt32Array()
var _elbows := PackedInt32Array()
var _claws := PackedInt32Array()


func setup() -> void:
	if _rig:
		return
	var body := MODEL.instantiate() as Node3D
	add_child(body)
	_rig = body.get_node("Skeleton3D")
	_surface = _rig.get_node("Carapace")
	body.scale = Vector3.ONE * (WIDTH / _surface.mesh.get_aabb().size.x)
	body.position.y = -CENTER_HEIGHT
	_thorax = _rig.find_bone("Thorax")
	_head = _rig.find_bone("Head")
	for i in 4:
		_tail.append(_rig.find_bone("Tail%d" % i))
	for side in ["L","R"]:
		_wings.append(_rig.find_bone(side+"Wing"))
		_hooks.append(_rig.find_bone(side+"Hook"))
		_jaws.append(_rig.find_bone(side+"Jaw"))
		_arms.append(_rig.find_bone(side+"Arm"))
		_elbows.append(_rig.find_bone(side+"Elbow"))
		_claws.append(_rig.find_bone(side+"Claw"))
	pose(0.0,0.0)


func _bend(bone: int, pitch: float, yaw: float, roll: float) -> void:
	_rig.set_bone_pose_rotation(bone,Quaternion.from_euler(Vector3(pitch,yaw,roll)))


func pose(curl: float, stride: float, bite: float = 0.0) -> void:
	var fold := smoothstep(0.0,1.0,curl)
	var spread := 1.0-fold
	var strike := spread*clampf(bite,0.0,1.0)
	var walk := spread*(1.0-strike)
	_bend(_thorax,0.055*fold+0.035*walk*sin(2.0*stride),0.057*walk*sin(stride),0.038*walk*sin(stride))
	_bend(_head,0.24*fold+0.10*strike-0.058*walk*sin(2.0*stride),0.0,0.0)
	# A travelling wave follows the forelimbs. The barbed tail arches
	# over the thorax as the broodling tucks itself into the launch pose.
	for i in 4:
		var wave := stride-0.7*i
		_bend(_tail[i],(0.33+0.077*i)*fold+0.07*walk*sin(1.9*wave)+0.076*strike,
				0.126*spread*sin(wave)-0.06*fold,0.0)
	for side in 2:
		var s := -1.0 if side==0 else 1.0
		var phase := stride+PI*side
		var step := sin(phase)*walk
		var lift := maxf(0.0,cos(phase))*walk
		# The lateral hooks sweep aft in flight and flare at contact.
		_bend(_wings[side],0.09*fold,s*(0.80*fold-0.29*strike+0.05*step),
				s*(0.43*fold+0.095*step-0.21*strike))
		_bend(_hooks[side],0.23*fold+0.24*strike,s*(0.37*fold-0.31*strike),0.0)
		_bend(_jaws[side],-0.25*fold,s*(0.125-0.23*fold-0.34*strike),0.0)
		# Asymmetric scanned forearms, each with a separate elbow and talon.
		_bend(_arms[side],(0.055 if side==0 else 0.005)-0.184*lift-0.117*step+0.28*fold-0.34*strike,
				s*(0.13*step-0.24*fold+0.18*strike),s*0.13*lift)
		_bend(_elbows[side],0.26*step-0.05*lift+0.59*fold+0.16*strike,
				s*(-0.13*step+0.19*fold-0.34*strike),0.0)
		_bend(_claws[side],0.18-0.29*step+0.71*fold+0.48*strike,s*(-0.32*fold-0.22*strike),0.0)


# Ground motion is driven by this summon’s own pose and events. All positions
# are in map cells. Neither the parent nor the original impact target is needed.
func ground_pose(feet: Vector3, heading: float, distance: float, bite_age: float,
		hurt_age: float, remaining: float) -> void:
	visible = remaining > 0.0
	if not visible:
		return
	var gait := distance*TAU/0.62
	# A short jaw snap. Windup uses negative ages and contact is exactly zero.
	var open := smoothstep(-0.15,-0.072,bite_age)*(1.0-smoothstep(-0.050,0.0,bite_age))
	var grip := smoothstep(-0.046,0.0,bite_age)*(1.0-smoothstep(0.046,0.165,bite_age))
	var reach := smoothstep(-0.086,0.006,bite_age)*(1.0-smoothstep(0.028,0.205,bite_age))
	var recoil := smoothstep(0.0,0.045,hurt_age)*(1.0-smoothstep(0.045,0.186,hurt_age))
	var brace := clampf(open+reach,0.0,1.0)
	var face := Basis(Vector3.UP,PI*0.5-heading)
	var forward := 0.051*reach-0.014*open-0.067*recoil
	var rise := CENTER_HEIGHT+0.007*absf(sin(gait))*(1.0-brace)+0.009*open+0.024*recoil
	position = feet + face*Vector3(0,rise,forward)
	var pitch := -0.072*open+0.052*reach-0.35*recoil
	basis = face*Basis.from_euler(Vector3(pitch,0.0,0.28*recoil))
	pose(0.0,gait,0.14*grip)
	if brace > 0.0:
		# Keep both feet braced. Head and opposing mandibles lead the attack.
		_bend(_head,-0.19*open+0.10*grip-0.058*(1.0-brace)*sin(2.0*gait),0.0,0.0)
		for side in 2:
			var s := -1.0 if side == 0 else 1.0
			_bend(_jaws[side],-0.08*open+0.055*grip,s*(0.125+0.44*open-0.48*grip),0.0)
			# Draw the long front hooks away from the face as the jaws
			# open. They close around the point of contact without a swipe.
			var palm := _rig.get_bone_pose_rotation(_elbows[side])
			var pinch := s*(0.43*open-0.34*grip)
			_rig.set_bone_pose_rotation(_elbows[side],palm*Quaternion(Vector3.UP,pinch))
			var wrist := _rig.get_bone_pose_rotation(_claws[side])
			_rig.set_bone_pose_rotation(_claws[side],wrist*Quaternion(Vector3.UP,-s*0.49*grip))


# Curl the two elbow chains independently and let the tail lag behind the head.
func collapse(age: float, charred: bool) -> void:
	var drop := smoothstep(0.04,0.34,age)
	var convulsion := sin(age*46.0)*smoothstep(0.0,0.07,age)*(1.0-smoothstep(0.10,0.38,age))
	var tension := 0.24 if charred else 0.095
	_bend(_thorax, -convulsion*tension, 0.08*drop, convulsion*tension*0.8)
	_bend(_head,0.52*drop-0.18*convulsion,-0.13*drop,0.0)
	for i in 4:
		var lag := i*0.036
		var tuck := smoothstep(0.06+lag,0.46+lag,age)
		_bend(_tail[i],tuck*(0.34 if charred else 0.17)+0.06*convulsion,
				tuck*(0.20 if charred else 0.55),0.0)
	for side in 2:
		var s := -1.0 if side==0 else 1.0
		var close := smoothstep(0.026+0.043*side,0.42,age)
		_bend(_jaws[side],0.08*drop,s*(0.125-0.48*drop),0.0)
		_bend(_wings[side],0.13*close,s*0.71*close,-s*0.26*close)
		_bend(_hooks[side],0.21*close,s*0.54*close,0.0)
		_bend(_arms[side],0.29*close-0.13*convulsion,-s*0.37*close,s*0.11*close)
		_bend(_elbows[side],0.53*close,s*0.19*close,0.0)
		_bend(_claws[side],0.18+0.93*close,-s*0.48*close,0.0)
