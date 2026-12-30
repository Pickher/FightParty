extends Node3D
## Seconds on a reversible, seekable visual timeline, independent of troop ownership.
## Local +Z is the ship's nose. All deck measurements come from the animated hatch.
const Ship = preload("res://scripts/visuals/assault_transport.gd")
const Actor = preload("res://scripts/visuals/assault/trooper.gd")
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const Drop := preload("res://scripts/visuals/assault/air_drop.gd")
const DEMOLISHER := "res://scripts/visuals/assault/demolisher.gd"
const MedicLayer := preload("res://scripts/visuals/assault/medic_layer.gd")
const SiegeLayer := preload("res://scripts/visuals/assault/siege_layer.gd")
const SIEGE_RELEASE := "res://scripts/visuals/assault/siege_release.gd"
const RELEASE_Z := -1.42
const CONTACT := .61
const SIZE := 4.
const HINGE := Ship.HINGE*SIZE
const TOE := Ship.TOE*SIZE
const BAY := -.32*SIZE
const PASSAGE := BAY-TOE.z
const SPEED := 2.25
const STRIDE := 1.26
const STARTUP := .26
const LEAD := 2.05
const WAIT := 2.72
const SPREAD := 3.6
const BOARD_START := .08
# No two members share the passage. Start the next approach after the
# previous member passes out of sight, independently of the frame rate.
const LEAD_TIME := (LEAD+PASSAGE)/SPEED+STARTUP*.5+.045
const FOLLOW_TIME := (WAIT+PASSAGE)/SPEED+STARTUP*.5+.045
const BOARD_CLEAR := BOARD_START+LEAD_TIME+2.*FOLLOW_TIME
const BOARD_DURATION := BOARD_CLEAR+2.32
const EXIT_START := 2.15
# Include the trailing foot and a clear patch of ground beyond the toe.
const EXIT_GAP := (PASSAGE+.88)/SPEED
const EXIT_CLEAR := EXIT_START+3.*EXIT_GAP
const EXIT_DURATION := EXIT_CLEAR+2.55
var craft := Ship.new()
var crew: Array[Actor] = []
var medic
var releases := {}
var jets := Trails.new()
var lift := 0.
var door := 0.
var boost := 0.
var rack

func sample_sling(slung: bool) -> void:
	if not slung:
		if rack: rack.hide()
		return
	if not rack:
		rack = load("res://scripts/visuals/assault/cargo_rack.gd").new()
		add_child(rack)
		rack.setup()
		rack.sample(1.,1.)
	rack.show()
	# Put the rack on the hull after its authored animations, without scaling
	# the four-metre vehicle with the aircraft's import scale.
	rack.transform = craft.transform*craft.hull_frame()
	rack.basis = rack.basis.orthonormalized()

func setup(passengers := 3) -> void:
	add_child(craft)
	craft.scale = Vector3.ONE*SIZE
	craft.setup()
	add_child(jets)
	jets.setup(24)
	for i in passengers:
		_add_member()

func _add_member() -> void:
	var member := Actor.new()
	add_child(member)
	member.setup()
	crew.append(member)

func has_medic_passenger() -> bool:
	return (medic != null and medic.visible) or (releases.has(MedicLayer.KIND) and releases[MedicLayer.KIND].visible)

func _select_boarder(kind := "") -> void:
	if medic: medic.visible = kind==MedicLayer.KIND
	for i in crew.size():
		crew[i].visible = i==0 and kind=="expedition_assault"

func _board_medic(passage: float) -> void:
	if not medic:
		if not ResourceLoader.exists(MedicLayer.MODEL): return
		medic = load(MedicLayer.RIG).new()
		add_child(medic)
		medic.setup()
	var distance := PASSAGE*passage
	var z := TOE.z+distance
	# Smooth the transition under the boots as they straddle either lip.
	var slope := atan2(_height(z+.23)-_height(z-.23),.46)
	medic.position = Vector3(0.,_height(z),z)
	medic.pose_board(passage,distance,slope)

## The match owns passenger timing. Only the passenger named on the manifest
## crosses the ramp. The preview below keeps its own three-person choreography.
func sample_battle(t: float, opening: float, altitude: float, passage: float, entering: bool,
		aim: Vector3, flash: float, kind := "expedition_assault") -> void:
	lift = altitude
	door = opening
	craft.sample(door,lift)
	if boost>.001: craft.vector_thrust(boost)
	_exhaust(t,aim,flash)
	_select_boarder(kind if passage>=0. else "")
	if passage < 0.: return
	for other in releases: releases[other].hide()
	if kind==MedicLayer.KIND:
		_board_medic(passage)
		return
	if kind!="expedition_assault": return
	if crew.is_empty(): _add_member()
	var member := crew[0]
	var z := lerpf(TOE.z,BAY,passage if entering else 1.-passage)
	var phase := fposmod(PASSAGE * passage / STRIDE,1.)
	member.position = Vector3(0.,_height(z),z)
	member.blend_stride("board" if entering else "exit","cabin",
			smoothstep(HINGE.z-.28,HINGE.z+.28,z),phase,PI*.5 if entering else -PI*.5)
	_support(member)

## The ship travels across the field during each transfer. The hatch follows
## its tilted model, but the requested landing distance is in flat map units.
## Invert the projected deck basis so the last pose meets the ground sprite.
func _touchdown(distance_m: float) -> Vector3:
	var axes := global_basis.orthonormalized()
	var deck := Transform2D(Vector2(axes.x.x,axes.x.z),Vector2(axes.z.x,axes.z.z),Vector2.ZERO)
	var heading := Vector2(axes.z.x,axes.z.z/axes.y.y).normalized()
	var mark := deck.affine_inverse()*(-distance_m*heading)
	return Vector3(mark.x,0.,mark.y)

## One cached rig per passenger class. Sampling the same blocked transfer
## repeatedly holds the recovered pose without a second impact or dust burst.
func sample_release(kind: String, t: float, distance_m: float) -> void:
	for other in releases:
		if t<0. or other!=kind: releases[other].hide()
	if t<0.: return
	if kind not in ["expedition_assault","expedition_demolisher",SiegeLayer.KIND,MedicLayer.KIND]: return
	_select_boarder()
	if not releases.has(kind):
		if kind==SiegeLayer.KIND and not ResourceLoader.exists(SiegeLayer.MODEL): return
		if kind==MedicLayer.KIND and not ResourceLoader.exists(MedicLayer.MODEL): return
		# The whole folded trike uses one hatch mask and one touchdown.
		var rig = load(SIEGE_RELEASE).new() if kind==SiegeLayer.KIND else Drop.new()
		add_child(rig)
		if kind==SiegeLayer.KIND:
			rig.configure()
		elif kind==MedicLayer.KIND:
			rig.setup(load(MedicLayer.RIG))
		elif kind=="expedition_demolisher":
			rig.setup(load(DEMOLISHER),1.57)
		else:
			rig.setup(Actor)
		releases[kind] = rig
	var drop: Drop = releases[kind]
	var belly := craft.transform*craft.hull_frame().origin
	var height := belly.y
	var fall := Drop.fall_time(height)
	drop.position = _touchdown(distance_m)
	var velocity := (drop.position-Vector3(0.,0.,RELEASE_Z))/fall
	# Reach peak compression before the last visible tick of a 0.45 s transfer.
	var age := fall*(t/CONTACT-1.) if t<=CONTACT else (t-CONTACT)+.34*smoothstep(.81,1.,t)
	# The medic faces +Z at rest, the other rigs +X. Face aft on release.
	drop.sample(age,height,velocity,PI if kind==MedicLayer.KIND else -PI*.5)

## Scrub from the spawn tick so pausing or moving the camera cannot restart the sequence.
func sample_passage(seconds: float) -> void:
	if seconds < BOARD_DURATION:
		sample(true,seconds)
	else:
		sample(false,seconds-BOARD_DURATION)

func sample(entering: bool, seconds: float) -> void:
	var t := maxf(seconds,0.)
	if entering:
		lift = smoothstep(BOARD_CLEAR+.96,BOARD_DURATION,t)
		door = smoothstep(.04,.86,t)*(1.-smoothstep(BOARD_CLEAR,BOARD_CLEAR+.94,t))
	else:
		lift = 1.-smoothstep(.0,1.27,t)
		door = smoothstep(1.29,EXIT_START,t)*(1.-smoothstep(EXIT_CLEAR,EXIT_CLEAR+1.08,t))
	craft.sample(door,lift)
	_exhaust(t)
	for i in crew.size():
		_walk(crew[i],i,t,entering)

func _walk(member: Actor, i: int, t: float, entering: bool) -> void:
	var z: float
	var lane: float
	var spread: float
	var idle := 0.
	var rest_time := 0.
	if entering:
		var start := BOARD_START if i==0 else BOARD_START+LEAD_TIME+(i-1)*FOLLOW_TIME
		var age := maxf(0.,t-start)
		var run := age-STARTUP*.5 if age>=STARTUP else .5*age*age/STARTUP
		spread = LEAD if i==0 else WAIT
		lane = [0.,-1.77,1.77][i]
		z = TOE.z-spread+SPEED*run
		idle = 1.-smoothstep(0.,STARTUP,age)
		rest_time = minf(0.,t-start)
	else:
		var progress := (t-EXIT_START-i*EXIT_GAP)*SPEED
		lane = [1.97,-1.97,0.][i]
		spread = SPREAD
		var distance := PASSAGE+SPREAD+(.12 if i==2 else .88)
		# Coast to a stop and return to the ready pose clear of the next lane.
		var brake := maxf(progress-distance+.36,0.)
		if brake>0.: progress = distance-.36*pow(1.-clampf(brake/.72,0.,1.),2.)
		idle = smoothstep(.05,.85,brake)
		rest_time = maxf(0.,brake-.85)/SPEED
		z = BAY-progress
	member.visible = z<BAY
	if not member.visible: return
	var k := clampf((TOE.z-z)/spread,0.,1.)
	var side := lane*smoothstep(0.,1.,k)
	var dx := -lane*6.*k*(1.-k)/spread
	var heading := atan2(1.,dx) if entering else atan2(-1.,-dx)
	member.position = Vector3(side,_height(z),z)
	# First-order arc length correction for the curved approach lanes.
	var arc := 18.*lane*lane/spread*k*k*k*(1./3.-k*.5+k*k*.2)
	var phase := fposmod((z-TOE.z-arc)*(1. if entering else -1.)/STRIDE+.13,1.)
	var climb := "board" if entering else "exit"
	if idle>=1.:
		member.pose("idle",fposmod(phase+rest_time,1.),heading)
	elif idle>0.:
		member.blend_stride("move","idle",idle,phase,heading)
	elif z<TOE.z+.7:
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

func _exhaust(t: float, aim := Vector3.INF, flash := 0.) -> void:
	jets.begin()
	# The flight clip also keys the mount. Apply its independent pose on every
	# locked frame, including the interval between muzzle flashes.
	if aim.is_finite():
		var gun := craft.transform * craft.aim_cannon(craft.transform.affine_inverse() * aim,flash)
		if flash > 0.:
			var tip := gun.origin + gun.basis.z.normalized() * 1.3
			jets.glow(gun.origin,Vector3.ONE*.56,Color(1.,.52,.12,flash))
			jets.streak(gun.origin,tip,.22,Color(1.,.66,.14,flash))
			jets.streak(gun.origin,gun.origin.lerp(tip,.69),.1,Color(1.,.94,.64,flash))
	if lift>.001:
		for socket in ["EngineL","EngineR"]:
			var nozzle := craft.transform*craft.mount(socket)
			var down := -nozzle.basis.y.normalized()
			var end := nozzle.origin+down*lift*(1.55+1.94*boost+.09*sin(43.*t))
			if boost>.001:
				jets.glow(nozzle.origin,Vector3(.73,.48,.73),Color(.21,.81,1.,.78*boost))
				jets.streak(nozzle.origin,end,.46,Color(.08,.42,1.,.44*boost))
				jets.streak(nozzle.origin,nozzle.origin.lerp(end,.54),.21,Color(.82,.98,1.,boost))
				for i in 3:
					var ripple := fposmod(t*5.6+i/3.,1.)
					var radius := .24-.1*ripple
					jets.glow(nozzle.origin.lerp(end,ripple),Vector3(radius,.06,radius),Color(.49,.92,1.,boost*(1.-ripple)))
			jets.glow(nozzle.origin,Vector3(.39,.27,.39),Color(.1,.58,1.,lift))
			jets.streak(nozzle.origin,end,.23,Color(.05,.51,1.,.79*lift))
			jets.streak(nozzle.origin,nozzle.origin.lerp(end,.76),.12,Color(.55,.93,1.,lift))
			jets.glow(Vector3(end.x,.03,end.z),Vector3(.95,.08,.95),Color(.1,.58,.95,.34*sin(lift*PI)))
	jets.finish()
