extends RefCounted
## Pose a fallen assault trooper from the last frame of death. The tongue
## anchors the belt. Limbs rotate about their own joints, never stretch.
var bones: Skeleton3D
var rest := {}
var joints := {}

func _init(skeleton: Skeleton3D) -> void:
	bones = skeleton
	for i in bones.get_bone_count():
		var joint := bones.get_bone_name(i)
		joints[joint] = i
		rest[joint] = bones.get_bone_global_pose(i)

# Apply an absolute rotation about the current pivot. Using the death frame
# for orientation keeps direct seeks independent of the last sampled pose.
func _rotate(joint: String, turn: Basis) -> void:
	var i: int = joints[joint]
	var pose := bones.get_bone_global_pose(i)
	pose.basis = turn*rest[joint].basis
	bones.set_bone_global_pose(i,pose)

func _swing(joint: String, child: String, direction: Vector3, weight: float) -> Basis:
	var axis: Vector3 = rest[child].origin-rest[joint].origin
	var turn := Quaternion(axis.normalized(),direction.normalized())
	return Basis(Quaternion.IDENTITY.slerp(turn,weight))

# The lip takes the weight as the shoulders pass through the rear gate.
func cradle(height: float, tuck: float) -> void:
	suspend(height*(1.-tuck),0.,0.,0.,tuck)

# Clearance limits how much slack can fall below the waist. Trail and sway
# are in the passenger's frame, along the flight path and across it.
# Lag delays the wrists past the elbows and the boots past the knees.
func suspend(clearance: float, trail: float, sway: float, lag := 0., tuck := 0.) -> void:
	# Linear travel at the floor, faster rotation as each segment falls
	# through an arc. Stagger the distal joints so the tips leave last.
	var torso := smoothstep(0.,.255,clearance)
	var arm := _fall(clearance,.50,.54)
	var wrist := _fall(clearance,.53,.40)
	var knee := _fall(clearance,.418,.83)
	var ankle := _fall(clearance,.51,.63)
	var arch := Basis(Vector3.BACK,(.29+.16*sway)*torso)
	_rotate("Chest",arch)
	_rotate("Head",arch*Basis(Vector3.BACK,.39*torso)*Basis(Vector3.RIGHT,(.16+trail*.45)*arm))
	for side in ["L","R"]:
		var left: bool = side=="L"
		var sign_z := -1. if left else 1.
		var fold := Basis(Vector3.UP,(-.56 if left else .67)*tuck)
		var elbow := Vector3((.16 if left else -.10)+sway,-1.,.26*sign_z+trail*.68)
		var hand := Vector3((.38 if left else .15)+1.34*sway,-1.,.06*sign_z+trail*(1.+sign_z*.16)+lag)
		var upper := _swing("Upper"+side,"Fore"+side,elbow,arm)
		var lower := _swing("Fore"+side,"Hand"+side,hand,wrist)
		_rotate("Upper"+side,fold*upper)
		_rotate("Fore"+side,fold*lower)
		_rotate("Hand"+side,fold*Basis(Vector3.BACK,-.24*wrist)*lower)

		# Hip extension is small. Most of the fall comes from folding the
		# knees, with the feet continuing past the shins as the load rocks.
		var thigh := Vector3(1.,(-.36 if left else -.24)+.26*sway,.19*sign_z+trail*.43)
		var shin := Vector3((.10 if left else .36)+sway,-1.,.12*sign_z+trail*(.87-sign_z*.22)+.64*lag)
		var calf := _swing("Shin"+side,"Boot"+side,shin,ankle)
		_rotate("Thigh"+side,_swing("Thigh"+side,"Shin"+side,thigh,knee))
		_rotate("Shin"+side,calf)
		_rotate("Boot"+side,Basis(Vector3.BACK,(-.72+.41*sway)*ankle)*calf)

func _fall(height: float, length: float, initial: float) -> float:
	var x := clampf(height/length,0.,1.)
	var arc := x*lerpf(initial,1.,x)
	return lerpf(arc,1.,smoothstep(.78,1.,x))
