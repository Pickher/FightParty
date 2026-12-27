extends Node3D
## Body motion only. The drop controller supplies horizontal travel and free fall.
const Model := preload("res://assets/models/expedition_demolisher/expedition_demolisher.glb")
const CONTACT := .80
var player: AnimationPlayer
var skeleton: Skeleton3D

func setup() -> void:
	var model: Node3D = Model.instantiate()
	add_child(model)
	player = model.find_child("AnimationPlayer", true, false)
	skeleton = model.find_child("Skeleton3D", true, false)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play("drop")
	pose_drop(-CONTACT)

func pose_drop(t: float) -> void:
	player.seek(clampf(t + CONTACT, 0., player.current_animation_length), true)
