extends Node3D
## Heading zero faces +X. The caller places the actor at flight height and
## supplies the actual detector morph fraction, including interrupted exits.
const Model = preload("res://assets/models/overseer/overseer_rig.glb")
const Shell = preload("res://scripts/visuals/overseer_shell.gdshader")
const Splash = preload("res://scripts/visuals/swarm_effect.gd")
const DEATH_TIME := 1.42
const CENTER := Vector3(0., 1.024, 0.)
# The rig and its debris were authored for a two-cell unit.
const REFERENCE_WIDTH := 2.0
const SIZE := 1.045
const AIR_HEIGHT := 1.1

var _model: Node3D
var _rig: Skeleton3D
var _coat := ShaderMaterial.new()
var _bones := {}
var _phase: float
var _id: int
var _spray: Splash
var _tails: Array[int] = []


# Read the visual snapshot so returning to a unit halfway through morphing
# continues at the right frame, without starting a new local timer.
static func watch_progress(unit: Dictionary, sim, tick: float) -> float:
	var state: Dictionary = unit.get("skill_states", {}).get("detector", {})
	var phase: String = unit.get("watch_state", state.get("watch_state", "mobile"))
	match phase:
		"deployed":
			return 1.0
		"deploying", "packing":
			var config: Dictionary = sim.catalog.overseer.skills.detector
			var duration := maxi(1, ceili(config.morph_seconds * sim.rules.tick_rate))
			var remaining := clampf((float(state.get("until_tick", tick)) - tick) / duration, 0.0, 1.0)
			return remaining if phase == "packing" else 1.0 - remaining
	return 0.0


func setup(seed_value: int = 0) -> void:
	if _rig:
		return
	_id = seed_value
	_phase = fposmod(seed_value*2.399963,TAU)
	_model = Model.instantiate()
	add_child(_model)
	_rig = _model.get_node("Skeleton3D")
	for j in _rig.get_bone_count():
		_bones[_rig.get_bone_name(j)] = j
	for side in ["L","M","R"]:
		for link in ["Root","Stem","End"]:
			_tails.append(_bones[side+link])
	var mesh := _rig.get_node("Carapace") as MeshInstance3D
	var pigment := mesh.get_active_material(0) as BaseMaterial3D
	_coat.shader = Shell
	_coat.set_shader_parameter("pigment",pigment.albedo_texture)
	_coat.set_shader_parameter("floor_y",CENTER.y-1.09/SIZE)
	_coat.set_shader_parameter("seed",_phase)
	mesh.material_override = _coat
	mesh.extra_cull_margin = 2.1
	sample(0.,0.,0.,0.)


func _turn(j: int, pitch: float, yaw: float, roll: float) -> void:
	_rig.set_bone_pose_rotation(j,Quaternion.from_euler(Vector3(pitch,yaw,roll)))


func _extend(j: int, delta: Vector3) -> void:
	_rig.set_bone_pose_position(j,_rig.get_bone_rest(j).origin+delta)


func sample(time: float, heading: float, distance: float, moving: float, action: float = 0.,
		death_age: float = INF, turn: float = 0.) -> void:
	var dead := is_finite(death_age) and death_age >= 0.
	visible = not dead or death_age < DEATH_TIME
	if not visible:
		return
	var age := death_age if dead else 0.
	var live := 1.-smoothstep(0.,.09,age)
	time -= age
	var breath := time*3.05+_phase
	var sweep := time*5.32+_phase
	var beat := sin(breath)
	var wave := breath+.795*distance
	var unfurl := smoothstep(.0,.83,action)
	var scan := smoothstep(.27,1.,action)
	var spread := unfurl+.16*sin(PI*unfurl)
	var pulse := scan*sin(sweep)
	var fly := moving*(1.-unfurl)
	var bank := clampf(turn,-1.,1.)
	var tilt := .068*sin(breath-.612)+.215*fly-.181*scan-.042*pulse
	var roll := .083*cos(breath*.77)+.389*bank
	var face := Basis(Vector3.UP,PI*.5-heading)
	_model.basis = (face*Basis.from_euler(Vector3(tilt,0.,roll)*live)).scaled(Vector3.ONE*SIZE)
	var rise := .062*beat+.11*unfurl+.028*pulse
	_model.position = Vector3.UP*(rise*live)-_model.basis*CENTER
	var inflate := .03*beat+.033*scan+.017*pulse+.16*(1.-live)
	_rig.set_bone_pose_scale(_bones.Mantle,Vector3(1.+inflate,1.-.44*inflate,1.+.423*inflate))
	_turn(_bones.Abdomen,-.111*beat-.124*fly,.222*sin(wave-.82)-.34*bank,.061*beat)
	_turn(_bones.Head,-.54*tilt-.213*spread,.161*sin(breath*.83)+.21*bank,-.34*roll)
	_extend(_bones.Crown,Vector3(0.,.092*scan+.019*pulse,.019*beat))
	_rig.set_bone_pose_scale(_bones.Crown,Vector3(1.+.18*scan,1.+.087*scan+.072*pulse,1.))
	# Open the optical sacs first, then flare the horns and pull the hooks
	# up into a guard pose. Keep scanning while the detector is stationary.
	for side in ["L","R"]:
		var s := -1. if side == "L" else 1.
		var flick := sin(breath*1.82+.75*s)
		var pump := sin(sweep-.8*s)
		var beat_side := sin(wave+s*.47)
		var eye: int = _bones[side+"Eye"]
		_extend(eye,Vector3(s*(.127*unfurl+.018*beat),.126*unfurl+.021*pump*scan,.012*beat))
		_turn(eye,-.054*beat,s*.113*scan*pump,s*(.44*unfurl+.073*flick))
		_rig.set_bone_pose_scale(eye,Vector3.ONE*(1.+.167*scan+.059*pulse))
		_turn(_bones[side+"Aerial"],.106*flick+.23*scan,-s*(.116+.794*scan+.14*pump),s*.098*beat)
		_turn(_bones[side+"Spur"],.131*beat_side+.159*unfurl,-s*(.263+.687*spread+.123*beat_side),.08*s*flick)
		_turn(_bones[side+"Fin"],.204*beat_side+.42*fly,-s*.147*beat,s*(.341*scan+.13*beat))
		_turn(_bones[side+"Feeler"],.32*flick+.27*fly,.11*pump,s*(.276*scan+.123*beat))
		_turn(_bones[side+"Arm"],.206*beat_side+.521*fly-.279*spread,-s*.14*flick,s*(.578*scan+.091*beat))
		_turn(_bones[side+"Hook"],-.173*sin(wave-1.+.57*s)+.205*fly,-s*.127*beat,s*(.157+.437*scan+.105*beat_side))
		_turn(_bones[side+"Tip"],.229*flick,.18*beat_side,-s*(.179*beat+.221*scan))
	# Phase lag down three independent chains, with a drift opposite to the turn.
	for i in 3:
		var s := float(i)-1.
		for j in 3:
			var ph := wave+.87*s-.87*j
			var sway := .208*sin(ph)-.16*bank+s*(.077+.145*spread)
			var trail := .134*cos(ph)+fly*(.34-.077*j)
			_turn(_tails[3*i+j],trail,.096*sin(ph-.62),sway)
	_coat.set_shader_parameter("focus",unfurl)
	_coat.set_shader_parameter("sweep",sweep)
	_coat.set_shader_parameter("age",age if dead else -1.)
	if dead and not _spray:
		_spray = Splash.new()
		add_child(_spray)
		_spray.setup_burst("mutalisk_air",Vector3.UP*.33,.99,_id)
	if _spray:
		_spray.sample(age-.026 if dead else -1.)
