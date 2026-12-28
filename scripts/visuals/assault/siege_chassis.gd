extends Node3D
## Deploy is normalized, running from ride (0) to tripod (1). All mounts
## use the same local metre coordinates as the seats and the crew's IK.
const Panels := preload("res://scripts/visuals/assault/siege_panels.gd")
const Trails := preload("res://scripts/visuals/ground_trails.gd")
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const DRIVER := Vector3(.407,.812,0.)
const REAR := Vector3(-.573,.934,.387)
const FEET := [Vector3(-.207,.368,.641),Vector3(-.207,.368,-.641),Vector3(.783,.348,.35)]
const CYAN := Color(.07,.822,1.)
const ICE := Color(.74,.98,1.)
var seats: Array[Node3D] = []
var rests: Array[Node3D] = []
var steps: Array[Node3D] = []
var beams: Array[Node3D] = []
var sills: Array[Node3D] = []
var hubs: Array[Node3D] = []
var handles: Array[Node3D] = []
var yoke: Array[Node3D] = []
var front: Node3D
var dock: Node3D
var switch: Node3D
var lever: Node3D
var stalk: Node3D
var column: Node3D
var arm: Node3D
var lamps := Trails.new()
var tablet := Vector3.ZERO
var button := Vector3.ZERO
var seat_heights := PackedFloat32Array()
var steer := 0.
var offset := 0.
var underway := 0.

func _piece(key: String) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = Panels.shape(key)
	add_child(piece)
	return piece

func setup() -> void:
	for i in 3:
		seats.append(_piece("seat"))
		rests.append(_piece("back"))
		seat_heights.append(0.)
	for i in 6:
		steps.append(_piece("step"))
	for i in 12:
		beams.append(_piece("piston" if i<6 else "rod"))
	for i in 2:
		sills.append(_piece("sill"))
		hubs.append(_piece("port"))
		handles.append(_piece("grip"))
		yoke.append(_piece("piston"))
	front = _piece("hood")
	dock = _piece("dock")
	stalk = _piece("rod")
	column = _piece("piston")
	switch = _piece("switch")
	lever = _piece("rod")
	arm = _piece("piston")
	add_child(lamps)
	lamps.setup(64)

static func _link(part: Node3D, a: Vector3, b: Vector3, width := 1.) -> void:
	var span := b-a
	var orient := Basis(Quaternion(X,span.normalized()))
	part.transform = Transform3D(orient.scaled_local(Vector3(span.length(),width,width)),(a+b)*.5)

static func pulse(t: float, at: float, radius: float) -> float:
	return 1.-smoothstep(0.,radius,absf(t-at))

func _cabin(u: float, lift: float) -> void:
	# After riders stand, the backrests hinge forward onto the saddles.
	# Twin outriggers draw the pillions together and stow the stacked pads.
	for i in 3:
		var side := 1.-i*2.
		var dr := i==2
		var tilt := smoothstep(.334+.016*i,.474+.018*i,u) if dr else smoothstep(.073,.24,u)
		var ride := DRIVER if dr else Vector3(REAR.x,REAR.y,REAR.z*side)
		var withdraw := smoothstep(.411+.013*i,.625+.009*i,u)
		var stow := Vector3(.075 if dr else -.153,.488 if dr else .587,.0 if dr else .108*side)
		var pivot := ride.lerp(stow,withdraw)+lift*Y
		# Split the pillions as the gunner steps between the rear hubs.
		if not dr: pivot.z += side*.174*pulse(u,.31,.198)
		var axis := Basis(Z,(-1.21 if dr else 1.31)*withdraw)
		seat_heights[i] = ride.y+lift
		seats[i].transform = Transform3D(axis,pivot)
		var fold := axis*Basis(Z,.123+(-1.68 if dr else 1.48)*tilt)
		rests[i].transform = Transform3D(fold,pivot+axis*Vector3(-.196,.091,0.)+fold.y*.147)
		var start := Vector3(.183 if dr else -.264,.492,0.)+Y*lift
		_link(beams[i],start,pivot-axis.y*.083,1.23 if dr else 1.05)
		_link(beams[3+i],start+Vector3(-.1,0.,.047),pivot-axis.x*.149-axis.y*.045,.82)
		for j in 2:
			var s := 2.*j-1.
			var foot: Vector3 = FEET[i]
			foot.z = s*foot.z if dr else foot.z+(s-side)*.237
			var swing := smoothstep(.334+.043*j,.517+.031*j,u)
			var at := foot.lerp(Vector3(.092 if dr else -.08,.445,.128*signf(foot.z)),swing)+Y*lift
			var pedal := i*2+j
			steps[pedal].transform = Transform3D(Basis(X,-signf(foot.z)*1.46*swing),at)
			_link(beams[6+pedal],Vector3(at.x*.67,.51+lift,at.z*.34),at-Y*.025)
		var exposed := withdraw<.994
		seats[i].visible = exposed
		rests[i].visible = exposed
		beams[i].visible = exposed
		beams[i+3].visible = exposed
	for j in 6:
		steps[j].visible = u<.54
		beams[6+j].visible = u<.54

func _controls(u: float, rise: float, operator_lock: float) -> void:
	var fold := smoothstep(.218,.499,u)
	var nose := smoothstep(.428,.661,u)
	var at := Vector3(.677,.567,0.).lerp(Vector3(.155,.518,0.),nose)+rise*Y
	var axis := Basis(Y,steer)
	front.position = at+axis*Vector3(.39,.37,0.)*(1.-nose)
	front.basis = axis*Basis(Z,.14-1.536*nose)
	_link(column,at-X*.087,front.position+Vector3(-.063,.015,0.),1.56)
	front.visible = nose<.988
	column.visible = front.visible
	# The lower edge of the original tablet sits in a cyan powered socket.
	dock.position = at+axis*Vector3(.141-.275*fold,.599-.417*fold,0.)
	dock.basis = axis*Basis(Z,.257+1.21*fold)
	_link(stalk,at+X*.063,dock.position,1.18)
	stalk.visible = nose<.88
	dock.visible = stalk.visible
	tablet = dock.position+Vector3(-.028,.108,0.)
	var engage := smoothstep(.279,.483,u)
	var hinge := Vector3(-.329,.741,-.438).lerp(Vector3(-.143,.816,-.324),engage)+rise*Y
	var handle := hinge+Vector3(.307,.368,-.078).lerp(Vector3(-.165,.298,-.23),engage)
	var press := pulse(u,.5,.131)+pulse(u,.816,.112)
	handle.y -= .063*press
	handle.z -= .229*engage*(1.-smoothstep(.653,.814,u))
	_link(arm,hinge,handle,.743)
	switch.position = handle
	switch.basis = Basis(X,-.41+.365*press)*Basis(Y,.23*engage)
	button = handle+switch.basis*Vector3(-.047,.07,-.069)
	_link(lever,handle,button,.651)
	if operator_lock>0.:
		lamps.glow(button,Vector3.ONE*.087,Color(ICE,.77*operator_lock))
	if u<.264:
		var power := 1.-smoothstep(.0,.264,u)
		var a := dock.position+dock.basis.x*.064+Y*.03
		lamps.streak(a-Z*.127,a+Z*.127,.025,Color(CYAN,power))
		lamps.glow(a+Y*.081,Vector3(.155,.195,.411),Color(CYAN,.23*power))

func _armor(u: float, lift: float, center: Vector3) -> void:
	for i in 2:
		var side := 1.-i*2.
		var slide := smoothstep(.436,.66,u)
		var close := smoothstep(.611,.813,u)
		var flip := pulse(u,.558,.183)
		var pivot := Vector3(-.219,.558+lift,side*(.44+.149*flip))
		pivot += Vector3(.219*slide,-.077*slide,side*(-.253*close))
		var axis := Basis(Z,.09+.182*flip)*Basis(X,side*(.103+1.445*close))*Basis(Y,PI*i)
		sills[i].transform = Transform3D(axis,pivot)
		sills[i].visible = close<.931
		var rot := PI*.91*slide+.718*close
		hubs[i].transform = Transform3D(Basis(Y,PI*i)*Basis(Z,rot),center+Z*(.348*side))
		var hot := maxf(pulse(u,.592,.12),pulse(u,.816,.054))
		if hot>.001:
			var ring := hubs[i].position+Z*side*.083
			for k in 3:
				var from := X.rotated(Z,rot*2.+k*TAU/3.)
				var to := from.rotated(Z,.66*hot)
				lamps.streak(ring+from*.12,ring+to*.12,.028,Color(ICE,.95*hot))
				lamps.glow(ring+from*.12,Vector3.ONE*.087,Color(CYAN,hot))

func sight(u: float, center: Vector3, heading: float, kick: float) -> void:
	# Both sights telescope out of the rotating cradle before the gunner
	# takes hold. The handles themselves are the IK anchors.
	var extend := smoothstep(.584,.778,u)
	var axis := Basis(Y,heading)
	for i in 2:
		var side := 1.-2.*i
		var hinge := center+axis*Vector3(-.128,-.083,.15*side)
		var end := center+axis*Vector3(-.406,-.03-.033*kick,.246*side)
		var wrist := hinge.lerp(end,extend)
		var local := axis*Basis(Z,.07+(1.-extend)*1.3)
		handles[i].transform = Transform3D(local,wrist)
		_link(yoke[i],hinge+axis.x*.054,wrist-local.y*.12,.78)
		handles[i].visible = extend>.004
		yoke[i].visible = handles[i].visible

func sample(u: float, center: Vector3) -> void:
	lamps.begin()
	var lock := pulse(u,.52,.14)+pulse(u,.814,.115)
	_cabin(u,offset)
	_controls(u,offset,lock)
	_armor(u,offset,center)
	# A narrow moving glint follows the rim of each closing fairing.
	if u>.04 and u<.69:
		for i in 2:
			var glow := pulse(u,.39+.03*i,.23)
			var at := sills[i].position+sills[i].basis*Vector3((u-.4)*1.7,.012,.066)
			lamps.glow(at,Vector3.ONE*(.113+.076*glow),Color(ICE,glow))
			lamps.streak(at-X*.109,at+X*.109,.026,Color(CYAN,glow))
	lamps.finish()

func suspension(u: float, travel: float, velocity: float, landing: float, steering: float) -> void:
	underway = clampf(absf(velocity)/4.,0.,1.)
	steer = steering*(1.-smoothstep(.01,.306,u))
	var land := smoothstep(-.016,.095,landing)*(1.-smoothstep(.095,.366,landing))
	var after := maxf(0.,landing-.146)
	var absorption := -.104*land+.037*sin(25.*after)*exp(-7.1*after)
	var road := (.009*cos(travel*4.6)+.014*sin(travel*2.79))*underway
	offset = absorption+road+.028*pulse(u,.515,.071)
