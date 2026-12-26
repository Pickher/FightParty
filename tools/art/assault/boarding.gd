extends Node3D
## Seconds on a reversible, seekable visual timeline, independent of troop ownership.
## Local +Z is the ship's nose. All deck measurements come from the animated hatch.
const Ship = preload("res://scripts/visuals/assault_transport.gd")
const Actor = preload("res://tools/art/expedition_assault_actor.gd")
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const SIZE := 6.
const HINGE := Ship.HINGE*SIZE
const TOE := Ship.TOE*SIZE
const BOARD_DURATION := 8.25
const EXIT_DURATION := 8.5
const STRIDE := 1.26
const BAY := -1.75
const SPREAD := 3.8
var craft := Ship.new()
var crew: Array[Actor] = []
var jets := Trails.new()
var lift := 0.
var door := 0.

func setup() -> void:
	add_child(craft)
	craft.scale = Vector3.ONE*SIZE
	craft.setup()
	add_child(jets)
	jets.setup(24)
	for i in 3:
		var member := Actor.new()
		add_child(member)
		member.setup()
		crew.append(member)

func sample(entering: bool, seconds: float) -> void:
	var t := maxf(seconds,0.)
	if entering:
		lift = smoothstep(6.85,8.24,t)
		door = smoothstep(.04,.96,t)*(1.-smoothstep(5.78,6.83,t))
	else:
		lift = 1.-smoothstep(.0,1.27,t)
		door = smoothstep(1.29,2.56,t)*(1.-smoothstep(6.43,7.91,t))
	craft.sample(door,lift)
	_exhaust(t)
	for i in crew.size():
		_walk(crew[i],i,t,entering)

func _walk(member: Actor, i: int, t: float, entering: bool) -> void:
	var z: float
	var halt := 0.
	var brake := 0.
	if entering:
		z = -9.68+1.99*(t-.795*i)
	else:
		var progress := (t-1.71-.797*i)*2.25
		var distance := (BAY+.16)-(-11.85+.39*i)
		# Brake in the last step, then transfer the rifle to the ready position.
		brake = maxf(progress-distance+.36,0.)
		if brake>0.: progress = distance-.36*pow(1.-clampf(brake/.72,0.,1.),2.)
		halt = smoothstep(.05,.85,brake)
		z = BAY+.16-progress
	member.visible = z<BAY
	if not member.visible: return
	var lane := float(([0.,1.85,-1.85] if entering else [1.86,-1.86,0.])[i])
	var k := clampf((TOE.z-z)/SPREAD,0.,1.)
	var side := lane*smoothstep(0.,1.,k)
	var dx := -lane*6.*k*(1.-k)/SPREAD
	var heading := atan2(1.,dx) if entering else atan2(-1.,-dx)
	member.position = Vector3(side,_height(z),z)
	# First-order arc length correction for the curved approach lanes.
	var arc := 18.*lane*lane/SPREAD*k*k*k*(1./3.-k*.5+k*k*.2)
	var phase := fposmod((z-TOE.z-arc)*(1. if entering else -1.)/STRIDE+.13,1.)
	var climb := "board" if entering else "exit"
	if halt>=1.:
		member.pose("idle",fposmod(phase+(brake-.85)/2.25,1.),heading)
	elif halt>0.:
		member.blend_stride("move","idle",halt,phase,heading)
	elif z<TOE.z+1.:
		member.blend_stride("move",climb,smoothstep(TOE.z-.27,TOE.z+.27,z),phase,heading)
	else:
		member.blend_stride(climb,"cabin",smoothstep(HINGE.z-.28,HINGE.z+.28,z),phase,heading)

	if z>TOE.z-.7 and z<HINGE.z+.7:
		_support(member)

func _height(z: float) -> float:
	return HINGE.y*clampf(inverse_lerp(TOE.z,HINGE.z,z),0.,1.)

# At the lip a single sole can span two planes. Correct the blended height
# against the actual animated toe and heel, without tilting the whole rig.
func _support(member: Actor) -> void:
	var rig := member.skeleton
	var basis_to_deck := global_transform.affine_inverse()*rig.global_transform
	var rise := 0.
	for bone in ["BootL","BootR"]:
		var foot := basis_to_deck*rig.get_bone_global_pose(rig.find_bone(bone))
		for sole in [Vector3(-.0998,-.1591,0),Vector3(-.0842,-.163,0),Vector3(.1773,-.163,0),
				Vector3(.2281,-.1552,0),Vector3(.2398,-.1474,0)]:
			var p: Vector3 = foot*sole
			rise = maxf(rise,_height(p.z)-p.y)
	member.position.y += rise

func _exhaust(t: float) -> void:
	jets.begin()
	if lift>.001:
		for socket in ["EngineL","EngineR"]:
			var nozzle := craft.transform*craft.mount(socket)
			var down := -nozzle.basis.y.normalized()
			var end := nozzle.origin+down*lift*(2.25+.12*sin(43.*t))
			jets.glow(nozzle.origin,Vector3(.59,.41,.59),Color(.1,.58,1.,lift))
			jets.streak(nozzle.origin,end,.34,Color(.05,.51,1.,.79*lift))
			jets.streak(nozzle.origin,nozzle.origin.lerp(end,.76),.18,Color(.55,.93,1.,lift))
			jets.glow(Vector3(end.x,.03,end.z),Vector3(1.42,.12,1.42),Color(.1,.58,.95,.34*sin(lift*PI)))
	jets.finish()
