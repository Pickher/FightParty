extends Node3D
## Metres, +Z forward. The march, right hand, left hand and impacts have
## independent clocks. Every sample can be reconstructed without preroll.
const Beam := preload("res://scripts/visuals/assault/medic_beam.gd")
const Capture := preload("res://scripts/visuals/assault/medic_capture.gd")
const Dose := preload("res://scripts/visuals/assault/medic_dose.gd")
const Wounds := preload("res://scripts/visuals/assault/wounds.gd")
const MODEL := "res://assets/models/expedition_medic/expedition_medic.glb"
const CELLS_TO_METRES := 1.95
const STRIDE := 2.08
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const SIDES := ["R","L"]
var skeleton: Skeleton3D
var beam_enabled := true
var beam := Beam.new()
var drug := Dose.new()
var wounds: Wounds
var _capture: Capture
var _player: AnimationPlayer
var _bone := {}
var _bind := {}
var _aim := {}
var _nozzle: Vector3
var _body: MeshInstance3D

func setup() -> void:
	var model: Node3D = load(MODEL).instantiate()
	add_child(model)
	skeleton = model.find_child("Skeleton3D",true,false)
	_body = skeleton.get_node("medic")
	_player = model.find_child("AnimationPlayer",true,false)
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_nozzle = skeleton.get_node("HandR/Muzzle").position
	for i in skeleton.get_bone_count():
		var key := String(skeleton.get_bone_name(i))
		_bone[key] = i
		_bind[key] = skeleton.get_bone_rest(i).origin
	_seek("heal",.52)
	for key in _bone: _aim[key] = _joint(key).basis
	add_child(beam)
	beam.setup()
	add_child(drug)
	drug.setup()
	sample(0.)

func _seek(action: String, phase: float) -> void:
	if _player.assigned_animation!=action: _player.play(action)
	_player.seek(phase*_player.current_animation_length,true)

func _joint(key: String) -> Transform3D:
	return skeleton.get_bone_global_pose(_bone[key])

func _rotate(key: String, parent: Basis, absolute: Basis) -> void:
	skeleton.set_bone_pose_rotation(_bone[key],(parent.transposed()*absolute).get_rotation_quaternion())

func _add(key: String, rotation: Basis) -> void:
	var index: int = _bone[key]
	skeleton.set_bone_pose_rotation(index,rotation.get_rotation_quaternion()*skeleton.get_bone_pose_rotation(index))

static func _pulse(t: float, a: float, b: float, c: float, d: float) -> float:
	return smoothstep(a,b,t)*(1.-smoothstep(c,d,t))

# Stance follows the ground in the direction of travel, including when the
# medic is retreating. Bend the knee towards the toes, never the stride.
func _legs(hip: Transform3D, phase: float, gait: float, direction: Vector3,
		pivot: float, slope: float, air: float, brace: float) -> void:
	var feet: Array[Transform3D] = []
	var contact := .408
	for i in 2:
		var s := 2.*i-1.
		var t := fposmod(phase+.5*i,1.)
		var u := clampf((t-contact)/(1.-contact),0.,1.)
		var step := STRIDE*(contact*.5-t)
		if u>0.: step = STRIDE*(contact*(smoothstep(0.,1.,u)-.5)-.047*sin(TAU*u))
		var toe := .48*_pulse(t,.30,.474,.56,.83)-.135*(1.-smoothstep(0.,.11,t)+smoothstep(.86,1.,t))
		var swivel := maxf(0.,s*pivot)
		var pitch := toe*direction.z*gait+.27*air-slope
		var foot := Basis(Y,.11*s+.28*pivot+.22*gait*direction.x)*Basis(X,pitch)
		var boot := Vector3(.047+s*(.204+.047*brace-.074*gait*absf(direction.z)),.199,-.036+.046*s)
		boot += direction*step*gait
		# Avoid crossing shins while side-stepping. Pass the returning boot behind.
		boot.x = .047+s*maxf(.058,(boot.x-.047)*s)
		boot.z += .133*direction.x*gait*s-.106*gait*absf(direction.x)*sin(PI*u)
		boot.z += (.133*brace+.15*air)*s
		boot.y += tan(slope)*boot.z+.04*slope+.105*swivel+(.15+.086*s)*air
		boot.y += (.19+.055*slope)*pow(maxf(0.,sin(PI*u)),1.6)*gait
		boot.y += maxf(.245*(pitch+slope),-.096*(pitch+slope))
		feet.append(Transform3D(foot,boot))
		var delta := boot-hip*(_bind["Thigh"+SIDES[i]] as Vector3)
		var reach: float = _bind["Shin"+SIDES[i]].length()+_bind["Boot"+SIDES[i]].length()-.002
		hip.origin.y += minf(0.,delta.y+sqrt(maxf(.001,reach*reach-delta.x*delta.x-delta.z*delta.z)))
	skeleton.set_bone_pose(_bone.Hips,hip)
	for i in 2:
		var tag: String = SIDES[i]
		var a: Vector3 = _bind["Shin"+tag]
		var b: Vector3 = _bind["Boot"+tag]
		var ankle := feet[i].origin-hip*(_bind["Thigh"+tag] as Vector3)
		var axis := ankle.normalized()
		var h := (a.length_squared()-b.length_squared()+ankle.length_squared())/(2.*ankle.length())
		var outside := (feet[i].basis.z+X*(2.*i-1.)*.18).slide(axis).normalized()
		var knee := axis*h+outside*sqrt(maxf(.0,a.length_squared()-h*h))
		var thigh := Basis(Quaternion(a.normalized(),knee.normalized()))
		var shin := Basis(Quaternion(b.normalized(),(ankle-knee).normalized()))
		_rotate("Thigh"+tag,hip.basis,thigh)
		_rotate("Shin"+tag,thigh,shin)
		_rotate("Boot"+tag,shin,feet[i].basis)

func _stride(time: float, distance: float, gait: float, travel: float, turn: float,
		heal: float, slope := 0., duck := 0., air := 0., brace := 0.) -> void:
	var phase := fposmod(distance/STRIDE,1.)
	var step := cos(TAU*phase-.12)*gait
	var roll := sin(TAU*phase-.22)*gait
	var direction := Vector3(sin(travel),0.,cos(travel))
	var breath := sin(2.42*time)*(1.-gait)
	var shift := Vector3(-.038*roll+.013*breath-.058*turn-.03*heal,
			-.018+.007*breath-gait*(.058+.039*cos(2.*TAU*phase))-.19*duck-.28*brace-.056*heal,
			-.023*gait+.046*heal-.075*brace)
	var hip := Basis(Y,.144*step*direction.z+.14*turn)*Basis(Z,.056*roll)
	_legs(Transform3D(hip,_bind.Hips+shift),phase,gait,direction,turn,slope,air,brace)
	var yaw := -.158*step*direction.z+.27*turn
	var dip := .018*(cos(2.42*time)-1.)+.135*gait*direction.z+.48*duck+.51*brace
	var tilt := .056*roll-.064*turn-.13*gait*direction.x
	var chest := Basis(Y,yaw)*Basis(Z,tilt)*Basis(X,dip)
	chest = chest.slerp(_aim.Chest*Basis(X,.034*roll),heal)
	var glance := .17*breath+.59*turn-.15*heal
	var head := Basis(Y,glance)*Basis(X,.16*duck+.19*brace-.042*breath)
	_rotate("Chest",hip,chest)
	_rotate("Head",chest,head)
	for i in 2:
		var tag: String = SIDES[i]
		var s := 2.*i-1.
		var swing := s*(step*direction.z+.037*breath)
		var out := s*(-.167+.45*air+.24*brace+.17*gait*absf(direction.x))
		var upper := chest*Basis(Z,out)*Basis(X,-.089-.59*swing-.35*brace)
		var fore := chest*Basis(Y,-s*.136)*Basis(Z,-s*.207)*Basis(X,-.44-.37*swing-.31*gait-.27*duck-.47*brace)
		var hand := fore*Basis(X,.056)
		_rotate("Upper"+tag,chest,upper)
		_rotate("Fore"+tag,upper,fore)
		_rotate("Hand"+tag,fore,hand)

func _arm(tag: String, weight: float, upper: Basis, elbow: Basis, wrist: Basis) -> void:
	var parent := _joint("Chest").basis
	for item in [["Upper",upper],["Fore",elbow],["Hand",wrist]]:
		var index: int = _bone[item[0]+tag]
		var rotation := (parent.transposed()*(item[1] as Basis)).get_rotation_quaternion()
		skeleton.set_bone_pose_rotation(index,skeleton.get_bone_pose_rotation(index).slerp(rotation,weight))
		parent = item[1]

func _treat(target: Vector3, weight: float, phase: float) -> void:
	var delta := target-_joint("UpperR").origin
	var yaw := clampf(atan2(delta.x,delta.z),-.81,.81)
	var pitch := clampf(atan2(-delta.y,Vector2(delta.x,delta.z).length()),-.84,.66)
	var track := Basis(Y,yaw)*Basis(X,pitch-.095+.015*sin(TAU*phase))
	for tag in SIDES:
		_arm(tag,weight,track*_aim["Upper"+tag],track*_aim["Fore"+tag],track*_aim["Hand"+tag])
	_add("Head",Basis(Y,.72*yaw*weight)*Basis(X,pitch*.57*weight))
	if beam_enabled:
		beam.sample(_joint("HandR")*_nozzle,target,phase,smoothstep(.48,1.,weight))

func _inject(target: Vector3, age: float) -> void:
	var reach := _pulse(age,0.,.12,.335,.695)
	var delta := target-_joint("UpperL").origin
	var yaw := clampf(atan2(delta.x,delta.z),-.59,1.86)
	var pitch := clampf(atan2(-delta.y,Vector2(delta.x,delta.z).length()),-.74,.91)
	var flick := _pulse(age,.07,.148,.159,.345)
	var arm := Basis(Y,yaw*.69)*Basis(Z,.29)*Basis(X,-1.03+.42*pitch)
	var direction := Basis(Y,yaw)*Basis(X,pitch-.13*flick)
	var palm := Basis(Quaternion((_bind.HandL as Vector3).normalized(),direction.z))
	_arm("L",reach,arm,palm,palm*Basis(X,.245*flick))
	_add("Head",Basis(Y,.47*yaw*reach))
	drug.sample(_joint("HandL")*Vector3(.014,-.04,.047),target,age)

func _reset() -> void:
	beam.hide()
	drug.hide()
	if wounds:
		wounds.hide()
		_body.material_override = null
		_body.show()

func sample(time: float, distance := 0., velocity := 0., travel_angle := 0., turn := 0.,
		heal := 0., target := Vector3(0.,1.1,3.), dose := -1., death_age := -1.,
		style := "", dose_target := Vector3.ZERO, phase := 0.) -> void:
	_reset()
	if death_age>=0.:
		_fall(death_age,style)
		return
	_stride(time,distance,smoothstep(.035,2.35,velocity),travel_angle,turn,heal)
	if heal>0.: _treat(target,heal,phase)
	if dose>=0. and dose<Dose.LIFE: _inject(dose_target,dose)

func pose_captured(age: float, rule: Dictionary) -> Vector3:
	_reset()
	if not _capture: _capture = Capture.new(skeleton)
	_capture.sample(age,rule.pull_duration,rule.stun_seconds)
	return _capture.contact()

func pose_board(progress: float, distance: float, slope: float) -> void:
	_reset()
	_stride(progress*.45,distance,1.,0.,0.,0.,slope,.29+.71*smoothstep(.168,.51,progress))

func pose_drop(age: float) -> void:
	_reset()
	_stride(maxf(age,0.),0.,0.,0.,0.,0.,0.,0.,1.-smoothstep(-.24,.018,age),_pulse(age,-.026,.117,.151,.591))

func _burn(t: float) -> void:
	# Three short, increasingly uneven steps. Blend on the last planted
	# foot into the knees of the authored collapse and hold the kneel.
	var stagger := _pulse(t,0.,.156,.64,1.013)
	var wave := sin(10.3*t)
	var beats := minf(t,.89)*3.61+.084*sin(9.*t)*stagger
	var travel := 1.29*minf(t,.89)
	var blend := smoothstep(.656,1.027,t)
	var gait: Array[Transform3D] = []
	if blend<1.:
		_stride(t,beats,.436*stagger,.06,0.,0.)
		_add("Chest",Basis(Z,.26*wave*stagger)*Basis(X,-.24*stagger))
		_add("Head",Basis(X,-.32*stagger))
		if blend>0.:
			for i in skeleton.get_bone_count(): gait.append(skeleton.get_bone_pose(i))
	if blend>0.:
		var kneel := smoothstep(.655,1.22,t)
		_seek("death",.404*kneel+.046*smoothstep(1.22,1.98,t))
		if blend<1.:
			for i in gait.size():
				skeleton.set_bone_pose(i,gait[i].interpolate_with(skeleton.get_bone_pose(i),blend))
	var flail := _pulse(t,.018,.19,.85,1.46)
	for i in 2:
		var s := 2.*i-1.
		var lift := 1.+.57*s*wave
		_arm(SIDES[i],flail,Basis(Z,s*(.46+.34*lift))*Basis(X,-.76*lift),
				Basis(Z,.17*s)*Basis(X,-1.51-.65*lift),Basis(X,-1.36-.58*lift))
	_add("Chest",Basis(X,.196*smoothstep(1.16,1.91,t)))
	_add("Head",Basis(X,.38*smoothstep(1.19,1.75,t)))
	skeleton.set_bone_pose_position(_bone.Hips,_joint("Hips").origin+Vector3(.11*wave*stagger,0.,travel))
	wounds.display("burn",t/2.82,smoothstep(1.91,2.78,t))
	_body.visible = t<2.78

func _corrode(t: float) -> void:
	# A reflex to protect the neck, a failing knee, then the weight of
	# the pack pulls the shoulders down. Leave the body for recovery.
	var hit := _pulse(t,.0,.112,.17,.46)
	var seize := _pulse(t,.071,.31,.66,1.12)
	var shake := sin(t*34.)*seize
	var collapse := smoothstep(.5,1.14,t)
	var slip := clampf((t-1.13)/.68,0.,1.)
	var drop := .09*hit+.08*smoothstep(.05,.28,t)+.356*collapse+.39*slip*slip+.174*smoothstep(1.81,2.27,t)
	_seek("death",drop)
	_add("Chest",Basis(Z,.212*seize+.042*shake)*Basis(X,.27*seize))
	_add("Head",Basis(Y,.34*seize)*Basis(X,.291*seize+.053*shake))
	_arm("L",seize,Basis(Z,.04)*Basis(X,-.573),Basis(Z,-1.93)*Basis(X,-.131),Basis(Z,-1.74))
	_arm("R",seize,Basis(Z,-.281+.057*shake),Basis(X,-.14),Basis(X,.082))
	wounds.display("corrode",t/2.6,smoothstep(2.65,3.12,t))

func _fall(t: float, style: String) -> void:
	if not wounds:
		wounds = Wounds.new()
		add_child(wounds)
		wounds.setup(skeleton)
	match style:
		"burn": _burn(t)
		"corrode": _corrode(t)
		_:
			_seek("death",minf(1.,t/1.44))
			wounds.display("death",t/1.44,smoothstep(2.65,3.12,t))
