extends Node3D
## Sample the GLB clips at exact atlas times. +X is forward, +Y is up.
const Model := preload("res://assets/models/expedition_assault/expedition_assault.glb")
const Sparks := preload("res://scripts/visuals/ground_trails.gd")
const Wounds := preload("res://scripts/visuals/assault/wounds.gd")
var wounds: Wounds
var player: AnimationPlayer
var skeleton: Skeleton3D
var muzzle: Node3D
var sparks := Sparks.new()
var flash := OmniLight3D.new()

func setup() -> void:
	var model: Node3D = Model.instantiate()
	add_child(model)
	player = model.find_child("AnimationPlayer", true, false)
	skeleton = model.find_child("Skeleton3D", true, false)
	muzzle = model.find_child("Muzzle", true, false)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	muzzle.add_child(sparks)
	sparks.setup(16)
	sparks.custom_aabb = AABB(Vector3(-.2,-.3,-.3),Vector3(1.,.6,.6))
	muzzle.add_child(flash)
	flash.position.x = .073
	flash.light_color = Color("ff8b32")
	flash.omni_range = 1.15
	pose("idle", 0.)

func pose(state: String, u: float, heading := 0.) -> void:
	rotation.y = -heading
	if player.assigned_animation != state:
		player.play(state)
	player.seek(clampf(u, 0., 1.) * player.current_animation_length, true)
	if not wounds and state in ["death","burn","corrode"]:
		wounds = Wounds.new()
		add_child(wounds)
		wounds.setup(skeleton)
	if wounds: wounds.display(state,u)
	sparks.begin()
	flash.visible = state == "fire"
	if flash.visible:
		_burst(u, pow(.5+.5*cos(3.*TAU*u),2.))
	sparks.finish()

func _burst(u: float, kick: float) -> void:
	var length := .251 + .243*kick + .041*cos(TAU*u*5.+.61)
	var amber := Color(1.,.38,.043,.95)
	var core := Color(1.,.94,.54,1.)
	sparks.glow(Vector3(.093,0.,0.), Vector3(.28,.18,.18)*(.72+.28*kick),amber)
	sparks.streak(Vector3.ZERO,Vector3.RIGHT*length,.085,amber)
	sparks.streak(Vector3.ZERO,Vector3.RIGHT*length*.73,.065,core)
	for i in range(5):
		var angle := TAU*(i/5.+u)
		var edge := Vector3(.66,cos(angle),sin(angle))*(.115+.096*kick+.043*sin(angle*3.))
		sparks.streak(Vector3(.03,0.,0.),edge,.035,amber)
		sparks.streak(Vector3(.023,0.,0.),edge*.67,.028,core)
	flash.light_energy = .50+1.27*kick


## All three travel clips share a foot phase. Blend the same contact across
## threshold, incline and flat deck without sliding a planted boot.
func blend_stride(first: String, second: String, weight: float, t: float, heading: float) -> void:
	if weight <= .001 or first==second:
		pose(first,t,heading)
		return
	if weight >= .999:
		pose(second,t,heading)
		return
	pose(first,t,heading)
	var initial: Array[Transform3D] = []
	for i in skeleton.get_bone_count():
		initial.append(skeleton.get_bone_pose(i))
	pose(second,t,heading)
	for i in skeleton.get_bone_count():
		skeleton.set_bone_pose(i,initial[i].interpolate_with(skeleton.get_bone_pose(i),weight))

## Sample in seconds relative to first boot contact. The carrier supplies the
## flight trajectory and heading on a separate parent so the gun stays local.
func pose_drop(t: float) -> void:
	pose("air_drop",(t+.8)/1.6)
