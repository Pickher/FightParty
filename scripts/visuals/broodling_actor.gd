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
	var pull := smoothstep(0.0,0.085,bite_age)*(1.0-smoothstep(0.085,0.145,bite_age))
	var bite := smoothstep(0.083,0.15,bite_age)*(1.0-smoothstep(0.15,0.31,bite_age))
	var recoil := smoothstep(0.0,0.045,hurt_age)*(1.0-smoothstep(0.045,0.186,hurt_age))
	var fade := 1.0-smoothstep(0.0,0.17,remaining)
	var size := maxf(0.001,1.0-fade*fade)
	var face := Basis(Vector3.UP,PI*0.5-heading)
	var reach := 0.125*bite-0.052*pull-0.086*recoil
	var rise := (CENTER_HEIGHT+0.009*absf(sin(gait))+0.042*bite+0.028*recoil)*size
	position = feet + face*Vector3(0,rise,reach)
	var pitch := -0.24*pull+0.14*bite-0.42*recoil
	basis = (face*Basis.from_euler(Vector3(pitch,0.0,0.34*recoil))).scaled(Vector3.ONE*size)
	pose(fade,gait,bite)
