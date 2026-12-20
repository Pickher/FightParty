extends Node3D
## Travelling wave along the ventral spine with an independently aimed hood.
const Model = preload("res://assets/models/hydralisk/hydralisk_rig.glb")
const Fall = preload("res://scripts/visuals/hydralisk_fall.gdshader")
const DEATH_TIME := 1.46
const IMPACT_TIME := .41
const SCALE := 1.0/1.8995
const STRIDE := 1.48

var rig: Skeleton3D
var _model: Node3D
var _surface: MeshInstance3D
var _coat: ShaderMaterial
var _j := {}
var _tail: Array[int] = []
var _arms: Array[int] = []
var _elbows: Array[int] = []
var _blades: Array[int] = []
var _hood: Array[int] = []
var _base: Vector3
var _phase: float
var _side: float


func setup(seed_value: int = 0) -> void:
	if rig:
		return
	_phase = fposmod(float(seed_value)*2.399963, TAU)
	_side = -1. if seed_value & 1 else 1.
	_model = Model.instantiate()
	add_child(_model)
	rig = _model.get_node("Skeleton3D")
	_surface = rig.get_node("Carapace")
	_surface.extra_cull_margin = 1.25
	for i in rig.get_bone_count():
		_j[rig.get_bone_name(i)] = i
	_base = rig.get_bone_rest(_j.Base).origin
	for i in 6:
		_tail.append(_j["Tail%d" % i])
	for hand in ["L","R"]:
		_arms.append(_j[hand+"Arm"])
		_elbows.append(_j[hand+"Fore"])
		_blades.append(_j[hand+"Blade"])
		_hood.append(_j[hand+"Hood"])
	sample(0.,0.,0.,0.)


func muzzle(side: int = 0) -> Vector3:
	# Sample the actual articulated neck. The two ejection slits are just
	# under the flaring hood, on either side of the central nasal ridge.
	var socket := Vector3(.124*side,-.004,.357)
	return _model.transform * (rig.get_bone_global_pose(_j.Skull)*socket)


func _bend(index: int, x: float, y: float, z: float) -> void:
	rig.set_bone_pose_rotation(index,Quaternion.from_euler(Vector3(x,y,z)))


static func _pulse(t: float, begin: float, peak: float, end: float) -> float:
	return smoothstep(begin,peak,t)*(1.-smoothstep(peak,end,t))


func _collapse(age: float) -> void:
	if not _coat:
		var mat := _surface.get_active_material(0) as BaseMaterial3D
		_coat = ShaderMaterial.new()
		_coat.shader = Fall
		_coat.set_shader_parameter("shell",mat.albedo_texture)
		_coat.set_shader_parameter("relief",mat.normal_texture)
	if _surface.material_override != _coat:
		_surface.material_override = _coat
	_coat.set_shader_parameter("age",age)


func sample(time: float, heading: float, distance: float, moving: float,
		attack_age: float = INF, death_age: float = INF, turn: float = 0.,
		_burrow: float = 0., elevation: float = 0.) -> void:
	var dead := is_finite(death_age) and death_age >= 0.
	visible = not dead or death_age < DEATH_TIME
	if not visible:
		return
	var age := death_age if dead else -1.
	if dead:
		_collapse(age)
	elif _surface.material_override:
		_surface.material_override = null
	var active := 1.-smoothstep(0.,.14,age)
	var shock := _pulse(age,0.,.097,.283)
	var drop := smoothstep(.12,IMPACT_TIME,age)
	var bounce := _pulse(age,IMPACT_TIME,.486,.616)
	var spasm := _pulse(age,.24,.43,.86)*sin(age*34.)
	var beat := TAU*distance/STRIDE+_phase
	var run := moving*active
	var sway := run*sin(beat)
	var push := run*cos(beat*2.)
	var breath := sin(3.43*time+_phase)*active
	var watch := sin(2.2*time+_phase)*active*(1.-moving)
	var wind := _pulse(attack_age,-.15,-.068,-.008)*active
	var spread := _pulse(attack_age,-.148,-.026,.279)*active
	var strike := _pulse(attack_age,-.068,0.,.09)*active
	var recoil := _pulse(attack_age,0.,.081,.291)*active
	var lift := clampf(elevation,0.,1.)*active
	var lean := turn*active
	var pitch := .106*run+.026*push-.142*wind+.156*strike-.103*recoil
	var roll := .094*sway+.157*lean
	_model.rotation.y = PI*.5-heading
	_model.scale = Vector3.ONE*SCALE
	var pos := _base + Vector3(.077*sway,.011*breath+.012*push,.023*push)
	pos += Vector3(.167*_side*drop,-.045*wind+.039*strike-.088*drop+.061*bounce,.081*strike-.052*recoil)
	rig.set_bone_pose_position(_j.Base,pos)
	_bend(_j.Waist,pitch-.335*shock+.97*drop-.165*bounce,
			.09*sway-.39*_side*drop,roll+.67*_side*drop)
	_bend(_j.Thorax,.024*breath+.071*run-.134*wind+.115*strike-.123*recoil-.14*lift
			-.255*shock+.49*drop+.074*spasm,
			-.105*sway+.15*watch+.49*_side*shock,-.52*roll+.29*_side*drop)
	_bend(_j.Skull,-.076*active-.117*run-.03*breath+.193*wind-.23*strike+.101*recoil
			-.417*lift-.22*shock+.24*drop,.173*lean+.092*watch-.26*_side*drop,
			-.35*roll+.046*watch-.55*_side*shock+.41*_side*drop)
	_bend(_j.Jaw,.052+.048*breath+.11*run+.46*spread+.27*shock+.22*drop,0.,0.)
	for i in 2:
		var s := -1. if i == 0 else 1.
		var swing := s*run*sin(beat-.44)
		var fling := s*_side
		_bend(_hood[i],-.073*spread+.042*breath,-s*(.027*breath+.60*spread+.276*shock),
				s*(.19*spread-.13*recoil+.31*shock))
		_bend(_arms[i],.28*swing+.13*run+.26*wind-.29*strike+.22*recoil
				-.49*shock+drop*(.28+.52*fling),
				s*(.081*run+.49*spread+.37*shock+.45*drop),
				s*(.06*breath+.15*wind+.13*recoil+.46*shock-.19*drop))
		_bend(_elbows[i],-.22*run-.28*swing-.08*breath-.27*wind+.39*strike
				-.28*recoil-.55*shock-.56*drop-.11*spasm,
				s*(.12*spread+.21*drop),.09*fling*drop)
		_bend(_blades[i],.102*swing+.105*wind-.215*strike+.26*drop,
				-s*.13*spread,.11*breath)
	# Tangent differences prevent the last link from amplifying all the
	# preceding bends. Advance by ground distance, even during speed buffs.
	var last := .0
	for i in _tail.size():
		var angle := beat-.83*i-.47
		var wave := run*(.435+.071*i)*sin(angle)
		var steer := lean*(.09+.116*i)
		var idle := active*(1.-moving)*(.018+.034*i)*sin(time*2.38+_phase-.58*i)
		var twist := _side*smoothstep(.084+.037*i,.40+.067*i,age)
		var yaw := wave+steer+idle
		_bend(_tail[i],.016*run*cos(angle)+.026*spasm,
				yaw-last+twist*(.43+.09*i)+.063*spasm,0.)
		last = yaw
