extends Node3D
## Attack 0 drives the rotary cutter. Attack 1 fires the offhand launcher.
const Model = preload("res://assets/models/herc/herc_rig.glb")
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const Armor = preload("res://scripts/visuals/herc_armor.gdshader")
const DEATH_TIME := 1.12
const SCALE := .73
const HOT := Color(1.,.83,.39)
const FIRE := Color(1.,.29,.02)
const GOLDEN := 2.399963
const BIT_AXIS := Vector3(.18,-.478,.86)
const SOCKET := Vector3(.127,-.653,.157)

var _frame: Node3D
var _rig: Skeleton3D
var _bones := {}
var _armor := ShaderMaterial.new()
var _glow := Trails.new()
var _phase := 0.
var _socket := Vector3.ZERO


func setup(seed_value: int = 0) -> void:
	if _frame:
		return
	_phase = fposmod(seed_value*GOLDEN, TAU)
	_frame = Model.instantiate()
	add_child(_frame)
	_rig = _frame.get_node("Skeleton3D")
	var body := _rig.get_node("Carapace") as MeshInstance3D
	body.extra_cull_margin = 2.
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in _rig.get_bone_count():
		_bones[_rig.get_bone_name(i)] = i
	var base := body.get_active_material(0) as BaseMaterial3D
	_armor.shader = Armor
	_armor.set_shader_parameter("paint", base.albedo_texture)
	_armor.set_shader_parameter("finish", base.roughness_texture)
	_armor.set_shader_parameter("relief", base.normal_texture)
	_armor.set_shader_parameter("seed",_phase)
	body.material_override = _armor
	_frame.add_child(_glow)
	_glow.setup(40)
	sample(0., 0., 0., 0.)


func hook_socket() -> Vector3:
	return _frame.transform * _socket


func _sparks(origin: Vector3, age: float, spread: float, count: int) -> void:
	for i in count:
		var a := _phase+GOLDEN*i
		var u := age/(.24+.07*sin(a*6.2))
		if u >= 1. or u <= .004:
			continue
		var axis := Vector3(cos(a),.61+sin(a*2.6),sin(a)).normalized()
		var p := origin+axis*spread*(1.-exp(-3.4*u))*(.69+.32*cos(a*3.8))
		p.y -= spread*u*u*.74
		_glow.streak(p-axis*.26*spread*(1.-u)*smoothstep(.0,.12,u),p,.042*(1.-u), HOT if i%3 else FIRE)


func _blast(age: float) -> void:
	var core := Vector3(0.,.226,-.463)
	if age < .46:
		var wave := smoothstep(0.,.135,age)
		var power := 1.-smoothstep(.123,.46,age)
		_glow.glow(core, Vector3.ONE*(.21+2.*wave),Color(FIRE,power))
		_glow.glow(core, Vector3.ONE*(.08+1.39*wave),Color(HOT,power))
		for i in 5:
			var a := _phase+GOLDEN*i
			var jet := Vector3(cos(a),.46+sin(a*2.8),sin(a))*wave
			_glow.glow(core+jet,Vector3.ONE*power*.73,FIRE)
			_glow.glow(core+jet,Vector3.ONE*power*.35,HOT)
		_sparks(core,age,2.33,24)


func _shot(age: float) -> void:
	var k := 1.-smoothstep(.041,.167,age)
	if k > .0:
		_glow.glow(_socket,Vector3.ONE*.82*k,FIRE)
		_glow.glow(_socket,Vector3.ONE*.38*k,HOT)
		var blast := Vector3(-.15,-.035,1.)
		_glow.streak(_socket,_socket+blast*.62,.29*k,FIRE)
		_glow.streak(_socket,_socket+blast*.47,.175*k,HOT)
		var u := smoothstep(0.,.13,age)
		for i in 9:
			var a := GOLDEN*i+_phase
			var dir := blast+Vector3(.102*(i-4),.26*sin(a),.132*cos(a))
			var p := _socket+dir*(.43+u*1.26)
			_glow.streak(p-dir*.43,p,.041*k,HOT if i%2 else FIRE)
	_sparks(_socket,age,1.,13)


func _legs(side: String, step: float, walk: float, push: float,
		squat: float, air: float) -> void:
	var s := 1. if side == "Right" else -1.
	var lift := maxf(0.,-cos(step)*s)*walk
	var drive := s*sin(step)*walk
	var bend := .72*lift+.48*squat+.13*walk+(.58+s*.23)*air
	var hip := drive*.475-.56*bend-s*(.091*walk+.188*push)+.5*air
	_rig.set_bone_pose_rotation(_bones[side+"Hip"],Quaternion.from_euler(
			Vector3(hip,.07*s*push,-s*.12*push)))
	_rig.set_bone_pose_rotation(_bones[side+"Knee"],Quaternion(Vector3.RIGHT,bend))
	var plant := .35*lift+.26*air
	_rig.set_bone_pose_rotation(_bones[side+"Foot"],Quaternion(Vector3.RIGHT,plant-hip-bend))


func sample(time: float, heading: float, distance: float, moving: float, attack_age: float = INF,
		death_age: float = INF, turn: float = 0., variant: int = 0, grapple: float = INF) -> void:
	var dead := is_finite(death_age) and death_age >= 0.
	visible = not dead or death_age < DEATH_TIME
	if not visible:
		return
	var age := attack_age if not dead and is_finite(attack_age) else 2.
	var hook := grapple if not dead and is_finite(grapple) else 2.
	var step := distance*TAU/1.08+_phase
	var wave := sin(_phase+time*2.74)
	var shoot := variant == 1
	var prep := smoothstep(-.143,-.064,age)*(1.-smoothstep(-.064,.007,age))
	var drive := smoothstep(-.074,.004,age)*(1.-smoothstep(.083,.358,age))
	var brace := smoothstep(-.143,-.012,age)*(1.-smoothstep(.14,.35,age))
	var aim := smoothstep(-.143,-.017,age)*(1.-smoothstep(.073,.292,age)) if shoot else 0.
	var recoil := smoothstep(0.,.055,age)*(1.-smoothstep(.061,.225,age)) if shoot else 0.
	var cut := drive if not shoot else 0.
	var coil := prep if not shoot else 0.
	var reach := smoothstep(.0,.18,hook)*(1.-smoothstep(.62,.91,hook))
	var leap := smoothstep(.18,.39,hook)*(1.-smoothstep(.688,.842,hook))
	var land := smoothstep(.751,.863,hook)*(1.-smoothstep(.881,1.,hook))
	var squat := .52*coil+.28*brace+1.27*land
	var walk := moving*(1.-maxf(brace,maxf(aim,maxf(reach,land)))) if not dead else 0.
	var swing := sin(step)*walk
	var sink := .036*walk*(1.-cos(2.*step))+.084*squat
	var lunge := .23*cut-.108*coil-.124*recoil
	_frame.basis = Basis(Vector3.UP, PI*.5-heading).scaled(Vector3.ONE*SCALE)
	_frame.position = _frame.basis*Vector3(0.,.925-sink,0.)
	_legs("Left",step,walk,brace,squat,leap)
	_legs("Right",step,walk,brace,squat,leap)
	var bank := .128*clampf(turn,-1.,1.)+.035*swing+.097*reach
	var pitch := .026*wave+.117*walk+.191*cut-.11*recoil+.45*leap+.236*land
	var yaw := .11*swing-.28*coil+.377*cut-.349*aim+.13*recoil-.301*reach
	var chest: int = _bones.Chest
	_rig.set_bone_pose_position(chest,_rig.get_bone_rest(chest).origin+Vector3.BACK*lunge)
	_rig.set_bone_pose_rotation(chest,Quaternion.from_euler(Vector3(pitch,yaw,bank)))
	_rig.set_bone_pose_rotation(_bones.Helm,Quaternion.from_euler(Vector3(-.63*pitch,-.82*yaw,-bank)))

	# The motors rotate at the shoulder. Counter-rotate each forearm so
	# the tool axis stays aimed through the strike while the torso twists.
	var motor := Quaternion.from_euler(Vector3(-.17-.19*swing+.59*coil-1.07*cut+.28*aim+.34*leap,
			-.15*coil,.024-.11*coil))
	var cutter := Quaternion.from_euler(Vector3(-.147-.122*swing-.56*coil-.537*cut-.25*walk-.18*land-.269*leap,
			-.1*cut+.076*coil,.06*coil))
	_rig.set_bone_pose_rotation(_bones.DrillArm,motor)
	_rig.set_bone_pose_rotation(_bones.Chuck,motor.inverse()*cutter)
	var spin := smoothstep(-.143,.24,age)*TAU*4. if not shoot else 0.
	_rig.set_bone_pose_rotation(_bones.Bit,Quaternion(BIT_AXIS.normalized(),spin))
	var extend := maxf(reach,aim)
	var arm := Quaternion.from_euler(Vector3(-.097+.233*swing+.44*cut-1.19*extend+.51*recoil,
			-.18*extend,.09*extend))
	var gun := Quaternion.from_euler(Vector3(-.294+.167*swing-.223*walk-1.02*extend-.18*recoil-.46*leap,
			-.28*extend,0.))
	_rig.set_bone_pose_rotation(_bones.GunArm,arm)
	_rig.set_bone_pose_rotation(_bones.Launcher,arm.inverse()*gun)
	_socket = _rig.get_bone_global_pose(_bones.Launcher)*SOCKET
	_armor.set_shader_parameter("age",death_age if dead else -1.)
	_glow.begin()
	if dead:
		_blast(death_age)
	elif age >= 0. and age < .31:
		if shoot:
			_shot(age)
		else:
			var tip: Vector3 = _rig.get_bone_global_pose(_bones.Bit)*(BIT_AXIS*.51)
			var hot := 1.-smoothstep(.033,.153,age)
			_glow.glow(tip,Vector3.ONE*(.37*hot+.001),Color(FIRE,hot))
			_sparks(tip,age,1.,18)
	_glow.finish()
