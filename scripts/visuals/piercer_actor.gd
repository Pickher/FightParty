extends Node3D
## Local +X follows the map heading, +Y is height. All poses can be sampled
## directly from presentation data, including a paused or reversed preview.
const Model = preload("res://assets/models/piercer/piercer_rig.glb")
const Cutaway = preload("res://scripts/visuals/piercer_shell.gdshader")
const Bed = preload("res://scripts/visuals/piercer_bed.gd")
const LENGTH := 1.904
const DEPLOY := 2.5
const PACK := 0.75
const STRIDE := 0.91
const DEATH_TIME := 2.0
const FEET := [Vector3(-.760,0,-.002),Vector3(-.690,.016,-.537),
	Vector3(.760,.004,.021),Vector3(.655,.008,-.600),Vector3(.002,.004,-.952)]
const OFFSETS := [.0,.54,.50,.04,.27]

var rig: Skeleton3D
var shell: MeshInstance3D
var _pose: Node3D
var _bed: Bed
var _coat := ShaderMaterial.new()
var _joints := {}
var _hips: Array[int] = []
var _knees: Array[int] = []
var _base: Vector3
var _seed: int
var _phase: float
var _torso: Transform3D

func setup(seed_value: int = 0) -> void:
	if rig:
		return
	_seed = seed_value
	_phase = fposmod(float(seed_value)*2.399963, TAU)
	_pose = Model.instantiate()
	add_child(_pose)
	_pose.scale = Vector3.ONE/LENGTH
	rig = _pose.get_node("Skeleton3D")
	shell = rig.get_node("Carapace")
	shell.extra_cull_margin = 1.0
	var mat := shell.get_active_material(0) as BaseMaterial3D
	_coat.shader = Cutaway
	_coat.set_shader_parameter("paint", mat.albedo_texture)
	_coat.set_shader_parameter("relief", mat.normal_texture)
	_coat.set_shader_parameter("finish", mat.roughness_texture)
	shell.material_override = _coat
	for i in rig.get_bone_count():
		_joints[rig.get_bone_name(i)] = i
	_base = rig.get_bone_rest(_joints.Thorax).origin
	for limb in ["LFore","LHind","RFore","RHind","Keel"]:
		_hips.append(_joints[limb+"Hip"])
		_knees.append(_joints[limb+"Knee"])
	sample(0,0,0,0,0)

func _turn(joint: int, pitch: float, yaw: float, roll: float) -> void:
	rig.set_bone_pose_rotation(joint, Quaternion.from_euler(Vector3(pitch,yaw,roll)))

static func _pulse(t: float, start: float, apex: float, end: float) -> float:
	return smoothstep(start,apex,t)*(1.0-smoothstep(apex,end,t))

# Two-link inverse kinematics. The foot moves backwards by the travelled
# distance in stance, then lifts and recovers with matched endpoint speed.
func _step(i: int, phase: float, gait: float, fold: float, dig: float, curl: float, twitch: float) -> void:
	var joint := _hips[i]
	var shin := _knees[i]
	var hip := _base + rig.get_bone_rest(joint).origin
	var upper := rig.get_bone_rest(shin).origin
	var toe: Vector3 = FEET[i]
	var lower := toe - hip - upper
	var t := fposmod(phase+float(OFFSETS[i]),1.0)
	var duty := .44 if i != 4 else .29
	var recover := clampf((t-duty)/(1.0-duty),0,1)
	var lift := sin(recover*PI)
	var forward := duty*.5-t+smoothstep(0,1,recover)
	var target := toe
	target.z += (forward*STRIDE*LENGTH + (.14 if i==4 else .04))*gait
	target.y = .003 + lift*lift*gait*(.225 if i<4 else .163)
	target.x *= 1.0-gait*.12
	target.x += signf(toe.x)*(.057*lift*gait+.061*dig)
	target.z += dig*(.082 if i%2 == 0 else -.1)
	# As the front disappears the hind legs still brace on the lip. Then
	# each joint folds under the abdomen instead of simply sliding down.
	var tucked := Vector3(toe.x*.40, .055+.055*twitch, toe.z*.54-.052)
	var dying := Vector3(toe.x*.45, .18+.1*twitch, toe.z*.40+.04)
	var local := _torso.affine_inverse()*target + _base
	local = local.lerp(tucked,fold).lerp(dying,curl)
	var axis := local-hip
	var length := clampf(axis.length(),absf(upper.length()-lower.length())+.0001,upper.length()+lower.length()-.0001)
	axis = axis.normalized()
	var pole := Vector3(0,1,0) + Vector3(hip.x,0,hip.z+.12)*.8
	var radial := (pole-axis*pole.dot(axis)).normalized()
	var along := (upper.length_squared()-lower.length_squared()+length*length)/(2.0*length)
	var bend := sqrt(maxf(.0,upper.length_squared()-along*along))
	var knee := axis*along + radial*bend
	var q := Quaternion(upper.normalized(), knee.normalized())
	var r := Quaternion(lower.normalized(), (axis*length-knee).normalized())
	rig.set_bone_pose_rotation(joint, q)
	rig.set_bone_pose_rotation(shin, q.inverse()*r)

## distance is cumulative travel in cells. depth is the normalized deployment
## clock, 0 on the surface and 1 underground. Pass INF for inactive events.
func sample(time: float, heading: float, distance: float, moving: float, depth: float,
		shot_age: float = INF, death_age: float = INF, emerging: bool = false) -> void:
	var dead := is_finite(death_age) and death_age >= 0
	var age := death_age if dead else -1.0
	var d := clampf(depth,0,1)
	var shot := shot_age if d >= 1.0 and not dead and not emerging else INF
	var recoil := _pulse(shot,-.035,.065,.29)
	var load := _pulse(shot,-.25,-.038,.049)
	var follow := _pulse(shot,.115,.255,.54)
	var flash := _pulse(shot,-.20,.008,.25)
	var startle := _pulse(age,0,.12,.315)
	var collapse := smoothstep(.135,.435,age)
	var sink := smoothstep(.88,1.93,age)
	var decay := smoothstep(.285,1.65,age)
	var tremor := _pulse(age,.12,.34,.88)
	var beat := sin(time*3.47+_phase)
	var walk := clampf(moving,0,1)*(1.0-smoothstep(0,.12,d))*(1.-smoothstep(0,.14,age))
	var phase := distance/STRIDE
	var swing := sin(TAU*phase)
	var stride := walk*swing
	var bob := -cos(TAU*2.*phase)*walk
	var rake := 0.0
	var lunge := 0.0
	var dig := 0.0
	if not emerging:
		rake = _pulse(d,.001,.086,.155)
		lunge = _pulse(d,.094,.17,.29)+.75*_pulse(d,.28,.35,.49)+.56*_pulse(d,.478,.56,.70)
		dig = _pulse(d,.02,.16,.77)
	var heave := _pulse(d,.035,.21,.53) if emerging else .0
	var submerged := smoothstep(.17,.94,d) if not emerging else smoothstep(.12,.95,d)
	var dip := .076*lunge + .046*dig
	var pitch := .018*beat + .056*bob - .185*rake + .207*lunge + .20*dig - .21*heave
	pitch += -.18*load+.142*recoil-.051*follow-.34*startle+.185*collapse
	var roll := -.073*stride+.024*cos(2.56*time+_phase)+.11*dig*sin(26.*d)
	roll += .21*startle-.84*collapse+.114*tremor*sin(age*32.)
	var root := _base + Vector3(.045*stride,.013*beat+.047*bob, .027*bob)
	root.y += .073*rake-dip-.599*submerged+.115*heave
	root.z += -.111*rake+.087*lunge-.184*submerged+.054*heave
	root.y += .095*load-.083*recoil+.034*follow+.123*startle-.244*collapse-.95*sink
	root.x -= .15*collapse*(1.-submerged)
	root.z -= .057*load-.08*recoil+.196*collapse
	_torso = Transform3D(Basis.from_euler(Vector3(pitch,.073*stride+.041*dig*sin(32.*d),roll)), root)
	_pose.rotation.y = PI*.5-heading
	rig.set_bone_pose_position(_joints.Thorax,root)
	rig.set_bone_pose_rotation(_joints.Thorax,_torso.basis.get_rotation_quaternion())
	for i in 5:
		var lag := .077*float(i%2)+.017*i
		var tuck := smoothstep(.18+lag,.59+lag,d)
		var curl := smoothstep(.045+.026*i,.417+.039*i,age)
		_step(i,phase,walk,tuck,dig,curl,sin(age*37.+i*2.33)*tremor)
	var tension := sin(time*4.23+_phase)
	_turn(_joints.Neck, -.058*beat-.046*bob+.182*lunge-.157*rake-.12*heave+.105*submerged
		-.221*load+.108*recoil-.16*startle+.29*collapse, -.072*stride+.153*dig*sin(d*28.),-.041*stride+.127*startle)
	_turn(_joints.Crown, .038*tension-.054*bob+.178*submerged-.33*load+.19*recoil+.39*collapse,.0,.027*beat)
	_turn(_joints.Tusk,-.059*beat-.195*rake+.262*lunge-.16*load+.21*recoil+.21*collapse,.0,.0)
	_turn(_joints.Mandible,.12+.113*tension+.16*walk+.184*dig+.31*load+.81*startle+.34*collapse,.0,.0)
	for index in 2:
		var s := -1.0 if index == 0 else 1.0
		var key := "L" if index == 0 else "R"
		var sweep := sin(d*28.+PI*index)
		var reach := dig*sweep
		var hook := dig*cos(d*28.+PI*index)
		var clench := tremor*sin(age*33.+s*4.)
		_turn(_joints[key+"Fan"], .055*beat+.12*load, s*(.045*beat+.077*submerged+.17*load),
			s*(.061*tension-.225*dig+.23*submerged-.475*load+.111*recoil-.205*startle))
		_turn(_joints[key+"Rake"], .11+.094*tension+.49*s*stride-.65*rake+.55*lunge+.756*reach-.72*heave
			+.52*submerged-.85*startle+.51*collapse+.32*clench, s*(.21+.14*s*stride+.43*hook-.42*submerged+.71*startle-.67*collapse),
			s*(.17*beat+.235*reach+.46*collapse))
		_turn(_joints[key+"Hook"], .185+.22*beat-.33*s*stride+.53*hook+.53*submerged-.78*startle+.672*collapse,
			s*(-.069-.19*walk-.31*reach-.48*collapse), s*.14*hook)
	shell.visible = age < DEATH_TIME
	_coat.set_shader_parameter("buried",submerged)
	_coat.set_shader_parameter("decay",decay)
	_coat.set_shader_parameter("charge",flash+.044*submerged*(1.+beat))
	_coat.set_shader_parameter("injury",_pulse(age,.02,.172,.335))
	if not _bed and (d > 0. or dead):
		_bed = Bed.new()
		add_child(_bed)
		_bed.setup(_seed)
	if _bed:
		_bed.rotation.y = _pose.rotation.y
		_bed.sample(d,emerging,shot,age)
