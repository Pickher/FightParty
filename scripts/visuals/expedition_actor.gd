extends Node3D
## Independent of combat. A normalized clip position also determines every VFX phase.
const Effects = preload("res://scripts/visuals/expedition_effects.gd")
const UNIT_KEYS := ["demolisher","medic","tank","pyro","transport","star"]
var key: String
var player: AnimationPlayer
var rig: Skeleton3D
var fx := Effects.new()
var sockets: Dictionary = {}
var origins: Dictionary = {}

func setup(unit_key: String) -> void:
	assert(unit_key in UNIT_KEYS)
	key = unit_key
	var scene: PackedScene = load("res://assets/models/expedition_%s/expedition_%s.glb" % [key,key])
	var model := scene.instantiate()
	add_child(model)
	player = model.find_child("AnimationPlayer",true,false)
	rig = model.find_child("Skeleton3D",true,false)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for child in rig.get_children():
		if child is BoneAttachment3D:
			for socket in child.get_children():
				sockets[String(socket.name)] = [child.get_bone_idx(),socket.transform]
	add_child(fx)
	fx.setup()
	# Cache each muzzle at release. After that instant the round is independent of recoil.
	for shot in Effects.salvos(key):
		_seek(shot[0],shot[1])
		origins[shot[3]] = mount(shot[2]).origin
	sample("idle",0.)

func mount(socket: String) -> Transform3D:
	var bind: Array = sockets[socket]
	return rig.get_bone_global_pose(bind[0]) * bind[1]

func _seek(action: String, phase: float) -> void:
	if player.assigned_animation != action:
		player.play(action)
	player.seek(player.current_animation_length * phase, true)

func sample(action: String, phase: float, effects := true) -> void:
	var u := clampf(phase,0.,1.)
	_seek(action,u)
	fx.visible = effects
	if effects:
		fx.display(self,action,u)
