extends RefCounted
## The three skins share a joint layout but have different bind poses.
## Work in the artist's +Z forward frame. Foot targets and grips constrain
## two-link chains, so shoulder motion need not slide the hands off the gun.
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const GUNNER := 0
const MECHANIC := 1
const DRIVER := 2
const SCALE := 1.38
const Chassis := preload("res://scripts/visuals/assault/siege_chassis.gd")
var root: Node3D
var bones: Skeleton3D
var role: int
var rest := PackedVector3Array()
var pose: Array[Transform3D] = []
var chest: Transform3D
var frame: Chassis
var seat: Vector3
var unseat: float
var unlock: float
var lever: float
var landing: float
var u: float
var reach: float
var fall: float
var heading: float
var round_in_hand := Vector3.ZERO

func setup(model: Node3D, index: int) -> void:
	root = model
	role = index
	bones = model.get_node("Skeleton3D")
	for i in bones.get_bone_count():
		rest.append(bones.get_bone_rest(i).origin)
		pose.append(bones.get_bone_rest(i))

func _chain(j: int, start: Vector3, end: Vector3, pole: Vector3, tip: Basis) -> void:
	var upper := rest[j+1]-rest[j]
	var lower := rest[j+2]-rest[j+1]
	var axis := (end-start).normalized()
	var length := clampf(start.distance_to(end),absf(upper.length()-lower.length())+.001,upper.length()+lower.length()-.0001)
	var along := (upper.length_squared()-lower.length_squared()+length*length)/(.0001+2.*length)
	var depth := sqrt(maxf(0.,upper.length_squared()-along*along))
	var joint := start+axis*along+pole.slide(axis).normalized()*depth
	var limit := start+axis*length
	pose[j] = Transform3D(Basis(Quaternion(upper.normalized(),(joint-start).normalized())),start)
	pose[j+1] = Transform3D(Basis(Quaternion(lower.normalized(),(limit-joint).normalized())),joint)
	pose[j+2] = Transform3D(tip,limit)

func _legs(shift: Vector3, hips: Basis) -> void:
	# The outside boot plants first. Bring the other knee over the saddle
	# and fold both lower legs under the rider on the return trip.
	for side in 2:
		var j := 3+6*side
		var s := 2.*side-1.
		var outside := side==1 if role==MECHANIC else side==0
		var early := .0 if outside else .078
		var plant := maxf(smoothstep(.107+early,.381+early,u),smoothstep(0.,.55,fall))
		var step := sin(plant*PI)
		var sole := rest[j+2]
		sole.z += (.078*s+.037)*step
		sole += fall*Vector3(.061*s,.041+.032*side,-.008+signf(s)*.022)
		var foot: Vector3 = Chassis.FEET[role]
		foot.z = -s*foot.z if role==DRIVER else foot.z-(s+signf(foot.z))*.237
		var board := Vector3(seat.z-foot.z,(foot.y+frame.offset-root.position.y)/SCALE+.127,
			(foot.x-seat.x)/SCALE)
		board.x /= SCALE
		# Stay above the decks while swinging out. Use local anchors so
		# the bent legs rotate with the mechanic on his way to the lever.
		sole = board.lerp(sole,plant)
		sole.y += step*(.098 if outside else .203)
		sole.x += s*(.044 if outside else .028)*step
		# The gunner steps down through the centre aisle between the
		# two hubs. The driver's trailing foot clears the nose fairing.
		if role==GUNNER:
			sole.x += (.054 if outside else -.014)*sin(smoothstep(.052,.292,u)*PI)
			sole.y += .167*sin(smoothstep(.065,.407,u)*PI)
		elif role==DRIVER and not outside:
			sole.y += .205*sin(smoothstep(.087,.321,u)*PI)
			sole.z -= .105*sin(smoothstep(.086,.336,u)*PI)
		if role!=DRIVER:
			var advance := smoothstep(.493+.076*side,.663+.066*side,u)
			sole.y += .078*sin(PI*advance)
			sole.z += .074*sin(TAU*advance)
			if role==MECHANIC and not outside:
				sole.z -= .125*sin(smoothstep(.273,.711,u)*PI)
				# Carry the inside boot around the leading edge of the tyre.
				sole.x += .052*Chassis.pulse(u,.375,.063)
		var ankle := -.083*(1.-plant)-.162*step+.17*fall
		var hip := rest[0]+shift+hips*(rest[j]-rest[0])
		_chain(j,hip,sole,Vector3(s*.12,.44*(1.-plant),1.),Basis(X,ankle))

func _gunner(kick: float) -> void:
	var contact := smoothstep(.635,.809,u)*(1.-smoothstep(.0,.29,fall))
	for side in 2:
		var j := 6+6*side
		var s := 2.*side-1.
		var hand := frame.handles[side].position
		var goal := root.transform.affine_inverse()*hand
		var start := chest*rest[j]
		var thigh := Vector3(s*.184,.797,.22)
		var rest_hand := thigh.lerp(chest*rest[j+2]+Vector3(s*.132,-.076,-.13),unseat)
		rest_hand.y += .092*sin(contact*PI)
		goal = rest_hand.lerp(goal,contact)
		_chain(j,start,goal,Vector3(s*.58,-1.,-.45),Basis(X,.045*kick))

func _loader(t: float, busy: float, port: Vector3) -> void:
	var get_round := smoothstep(.22,.65,t)
	var rise := smoothstep(.639,.914,t)
	var line_up := smoothstep(.805,1.136,t)
	var push := smoothstep(1.087,1.287,t)
	var pull := smoothstep(1.308,1.719,t)
	var left := chest*rest[14]+Vector3(.048,.02+.045*busy,-.027)
	left += Vector3(-.097,.03,.079)*reach
	left += Vector3(.092,.08,-.024)*fall
	left = Vector3(.278,.852,.258).lerp(left,unseat)
	left.y += .097*sin(unseat*PI)
	var handle := Basis(Y,.31*busy+.35*(1.-unseat))*Basis(X,-.217*fall)
	_chain(12,chest*rest[12],left,Vector3(.4,-.26,-1.),handle)
	var right := chest*rest[8]+Vector3(-.035,.027,.077)
	right += Vector3(-.138,.086,-.102)*fall
	right = Vector3(-.157,.849,.236).lerp(right,unseat)
	right.y += .076*sin(unseat*PI)
	right = right.lerp(root.transform.affine_inverse()*frame.button,lever)
	var top := pose[14].origin+Vector3(-.108,-.036,.049)
	var chamber := root.transform.affine_inverse()*port
	var goal := right.lerp(top,get_round)
	goal += Y*(.207*rise)
	goal = goal.lerp(chamber-Z*.109,line_up)
	goal = goal.lerp(chamber,push).lerp(right,pull)
	var elbow := Vector3(-.54-.67*busy,-.47,-1.)
	var wrist := Basis(Y,-.45*busy)*Basis(X,-1.1*busy-.87*lever-.64*(1.-unseat))
	_chain(6,chest*rest[6],goal,elbow,wrist)
	round_in_hand = root.transform*(pose[8].origin+Y*.036+Z*.058)

func _drive(reading: float) -> void:
	var center := (rest[8]+rest[14])*.5
	var screen := chest.basis*Basis(X,.20*reading-.33*fall)
	var up := .061*reading+.076*sin(unlock*PI)
	var pivot := chest*center+Vector3(0.,up-.133*fall,.034-.123*fall)
	pivot = (root.transform.affine_inverse()*frame.tablet).lerp(pivot,unlock)
	screen = (Basis(Y,frame.steer)*Basis(X,.482)).slerp(screen,unlock)
	for side in 2:
		var j := 6+6*side
		var palm := pivot+screen*(rest[j+2]-center)
		_chain(j,chest*rest[j],palm,Vector3(2.*side-1.,-.76,-.69),screen)

func _place(yaw: float, death: float) -> void:
	var pos: Vector3
	var move := smoothstep(.109,.426,u)
	var arc := sin(move*PI)
	var board := (1.-unseat)*(frame.seat_heights[role]+.189-.71*SCALE)
	var hop := (.281 if role==GUNNER else .202)*sin(unseat*PI)
	match role:
		GUNNER:
			seat = Chassis.REAR
			var align := smoothstep(.492,.724,u)
			pos = seat.lerp(Vector3(-1.206,0.,.011),move)
			pos.x += .115*arc
			pos.z -= .161*arc
			pos = pos.lerp(Basis(Y,yaw)*Vector3(-.739,0.,.01),align)
			# Let the right hub finish retracting before taking the last step.
			pos.x -= .056*Chassis.pulse(u,.695,.064)
			heading = PI*.5+yaw+.139*arc
		MECHANIC:
			seat = Chassis.REAR*Vector3(1.,1.,-1.)
			var lock := smoothstep(.653,.814,u)
			var work := Vector3(-.223,0.,-1.291).lerp(Vector3(-.365,0.,-.945),lock)
			pos = seat.lerp(work,move)
			pos.x += .133*arc
			pos.z -= .079*arc
			heading = PI*.5-1.37*smoothstep(.151,.502,u)
		DRIVER:
			seat = Chassis.DRIVER
			pos = seat.lerp(Vector3(.12,0.,1.108),move)
			pos.x -= .033*arc
			heading = PI*.5+.376*move-.593*arc
	pos.y = board+hop
	var dir: Vector3 = [Vector3(-.98,0.,.19),Vector3(-.24,0.,-.97),Vector3(.44,0.,.9)][role]
	var fly := maxf(0.,death-.058*role)
	var land := .647+.055*role
	var air := minf(fly,land)
	var skid := maxf(0.,fly-land)
	var angle := -1.538*fall+.091*sin(21.*skid)*exp(-10.*skid)
	var tilt := Basis(dir.cross(Y).normalized(),angle)
	var face := atan2(-dir.x,-dir.z)+.062*(role-1.)
	var rot := tilt*Basis(Y,lerp_angle(heading,face,fall))
	var hip := .71*Y*SCALE
	var descent := 4.905*air*(land-air)+maxf(0.,4.905*skid*(.255-skid))
	var center := hip+Y*(descent-(.756+.006*role)*smoothstep(.11,land,air))
	pos += dir*(1.063*air+.143*(1.-exp(-6.*skid)))+center-rot*hip
	root.transform = Transform3D(rot.scaled_local(Vector3.ONE*SCALE),pos)

func sample(t: float, spread: float, yaw: float, kick: float, shot: float, death: float,
		drop: float, port: Vector3, vehicle: Chassis) -> void:
	frame = vehicle
	u = spread
	unseat = smoothstep(.063,.438,u)
	unlock = smoothstep(.044,.234,u)
	lever = smoothstep(.253,.435,u)*(1.-smoothstep(.823,.948,u))
	landing = smoothstep(-.055,.103,drop)*(1.-smoothstep(.106,.453,drop))
	fall = smoothstep(.039,.647+.055*role,death-.058*role)
	_place(yaw,death)
	var release := smoothstep(.0,.4,fall)
	lever *= 1.-release
	unlock = maxf(unlock,release)
	unseat = maxf(unseat,release)
	var busy := smoothstep(.2,.61,shot)*(1.-smoothstep(1.322,1.708,shot))
	reach = smoothstep(.209,.565,shot)*(1.-smoothstep(.714,.95,shot))
	var insert := smoothstep(.822,1.164,shot)*(1.-smoothstep(1.31,1.61,shot))
	var glance := .5+.5*sin(t*2.37+role)
	var read := .13+.43*glance+.44*smoothstep(.26,.755,shot)*(1.-smoothstep(1.17,1.66,shot))
	var jump := sin(PI*unseat)
	var lift_off := sin(smoothstep(.0,.177,spread)*PI)
	var cushion := sin(smoothstep(.31,.513,spread)*PI)
	var sink := .021*unseat+.057*landing+.028*lift_off+.104*cushion
	var bend := .178*jump+.138*landing-.091*fall
	var twist := .0
	var nod := -.085+.08*glance
	match role:
		GUNNER:
			sink += .051*kick
			bend += .15*(1.-unseat)-.132*kick-.052+.15*sin(smoothstep(.652,.971,u)*PI)
			nod -= .175*spread
			nod += .372*sin(smoothstep(.651,.948,u)*PI)
		MECHANIC:
			bend += .25*reach+.318*insert+.129*lever+.112*(1.-unseat)
			twist += .355*reach+.139*insert+.136*lever
			sink += .098*reach+.028*busy
			nod += .478*reach+.12*insert+.219*lever
		DRIVER:
			bend += .052*read+.12*(1.-unseat)
			nod += (.496*read-.134*kick)*unseat+.223*sin(PI*unlock)
			twist += (-.08+.143*glance)*unseat
	var sway := sin(PI*unseat)*(.032 if role==MECHANIC else -.032)
	var shift := Vector3(sway,-sink+.004*sin(3.21*t+role),-.032*kick)
	var hips := Basis(Y,1.41*sway)
	pose[0] = Transform3D(hips,rest[0]+shift)
	var lean := frame.steer*.451+frame.underway*.026*sin(4.63*t+role)
	var torso := Basis(Y,twist)*Basis(X,bend)*Basis(Z,lean)
	var pivot := rest[1]
	chest = Transform3D(torso,pivot+shift-torso*pivot)
	pose[1] = Transform3D(torso,chest*pivot)
	var look := .57*twist-.12*spread*(role-1)+.53*frame.steer
	pose[2] = Transform3D(Basis(Y,look)*Basis(X,nod+.35*fall+.182*landing),chest*rest[2])
	_legs(shift,hips)
	match role:
		GUNNER: _gunner(kick)
		MECHANIC: _loader(shot,busy,port)
		DRIVER: _drive(read)
	for i in pose.size(): bones.set_bone_pose(i,pose[i])
