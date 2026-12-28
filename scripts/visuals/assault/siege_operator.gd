extends RefCounted
## The three skins share a joint layout but have different bind poses.
## Work in the artist's +Z forward frame. Foot targets and grips constrain
## two-link chains, so shoulder motion need not slide the hands off the gun.
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const GUNNER := 0
const LOADER := 1
const SPOTTER := 2
const SCALE := 1.38
const STRIDE := 2.02
var root: Node3D
var bones: Skeleton3D
var role: int
var rest := PackedVector3Array()
var pose: Array[Transform3D] = []
var chest: Transform3D
var phase: float
var stride: float
var tuck: float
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

func _legs(shift: Vector3, hips: Basis, step: float) -> void:
	for side in 2:
		var j := 3+6*side
		var sign_side := 2.*side-1.
		var u := fposmod(phase+.5*side,1.)
		var swing := clampf((u-.361)/.639,0.,1.)
		var support := minf(1.,u/.361)
		var lift := sin(PI*swing)
		var advance := (.5-support+smoothstep(0.,1.,swing))*.361*STRIDE/SCALE
		var sole := rest[j+2]
		sole.x -= sign_side*stride*.052
		sole.z += stride*(advance-rest[j+2].z)
		sole.y += stride*.188*lift+.062*tuck
		sole.y += step*(.073 if side==0 else .044)
		sole.z += .086*step*sign_side
		sole.z += tuck*(.058*sign_side-.048)
		sole += fall*Vector3(.061*sign_side,.041+.032*side,-.008+sign_side*.022)
		var ankle := .585*sin(TAU*swing)*lift*stride-.14*step+.32*tuck+.17*fall
		var hip := rest[0]+shift+hips*(rest[j]-rest[0])
		_chain(j,hip,sole,Vector3(.17*sign_side,0.,1.),Basis(X,ankle))

func _gunner(grips: Transform3D, kick: float) -> void:
	var contact := 1.-smoothstep(.0,.29,fall)
	for side in 2:
		var j := 6+6*side
		var s := 2.*side-1.
		var hand := grips*Vector3(-.306,.856-.024*kick,-s*.178)*SCALE
		var goal := root.transform.affine_inverse()*hand
		var start := chest*rest[j]
		goal = (chest*rest[j+2]+Vector3(s*.13,.06,-.157)).lerp(goal,contact)
		_chain(j,start,goal,Vector3(s*.58,-1.,-.45),Basis(X,.045*kick))

func _loader(t: float, busy: float, port: Vector3) -> void:
	var get_round := smoothstep(.22,.65,t)
	var rise := smoothstep(.639,.914,t)
	var line_up := smoothstep(.805,1.136,t)
	var push := smoothstep(1.087,1.287,t)
	var pull := smoothstep(1.308,1.719,t)
	var carry := sin(TAU*phase+.67)*stride
	var left := chest*rest[14]+Vector3(.048+.057*stride,.02+.045*busy,-.027-.062*carry)
	left += Vector3(-.097,.03,.079)*reach
	left += Vector3(.092,.08,-.024)*fall
	var handle := Basis(Y,.31*busy+.075*carry)*Basis(X,-.083*carry-.217*fall)
	_chain(12,chest*rest[12],left,Vector3(.4,-.26,-1.),handle)
	var right := chest*rest[8]+Vector3(-.035,.027+.122*stride,.125*carry+.077*stride)
	right += Vector3(-.138,.086,-.102)*fall
	var top := pose[14].origin+Vector3(-.108,-.036,.049)
	var chamber := root.transform.affine_inverse()*port
	var goal := right.lerp(top,get_round)
	goal += Y*(.207*rise)
	goal = goal.lerp(chamber-Z*.109,line_up)
	goal = goal.lerp(chamber,push).lerp(right,pull)
	var elbow := Vector3(-.54-.67*busy,-.47,-1.)
	var wrist := Basis(Y,-.45*busy)*Basis(X,-1.1*busy-.4*stride)
	_chain(6,chest*rest[6],goal,elbow,wrist)
	round_in_hand = root.transform*(pose[8].origin+Y*.036+Z*.058)

func _spotter(reading: float) -> void:
	var center := (rest[8]+rest[14])*.5
	var screen := chest.basis*Basis(X,.20*reading-.33*fall)
	var up := .061*reading+.014*sin(phase*TAU)*stride
	var pivot := chest*center+Vector3(0.,up-.133*fall,.034-.123*fall)
	for side in 2:
		var j := 6+6*side
		var palm := pivot+screen*(rest[j+2]-center)
		_chain(j,chest*rest[j],palm,Vector3(2.*side-1.,-.76,-.69),screen)

func _place(deploy: float, yaw: float, death: float) -> void:
	var pos: Vector3
	match role:
		GUNNER:
			pos = Vector3(-.739,0.,.01)
			heading = PI*.5+yaw
			pos = Basis(Y,yaw)*pos
		LOADER:
			pos = Vector3(-.46,0.,-1.017).lerp(Vector3(-.365,0.,-.945),deploy)
			heading = PI*.5-1.37*deploy
		SPOTTER:
			pos = Vector3(.28,0.,1.049).lerp(Vector3(.12,0.,1.108),deploy)
			heading = PI*.5+.376*deploy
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
	var arc := 4.905*air*(land-air)+maxf(0.,4.905*skid*(.255-skid))
	var center := hip+Y*(arc-(.756+.006*role)*smoothstep(.11,land,air))
	pos += dir*(1.063*air+.143*(1.-exp(-6.*skid)))+center-rot*hip
	root.transform = Transform3D(rot.scaled_local(Vector3.ONE*SCALE),pos)

func sample(t: float, travel: float, velocity: float, spread: float, yaw: float,
		kick: float, shot: float, death: float, drop: float, grips: Transform3D, port: Vector3) -> void:
	phase = travel/STRIDE+.311*role
	stride = clampf(absf(velocity)/4.,0.,1.)
	var set_up := smoothstep(.025,.68,spread)
	var step := sin(PI*set_up)
	var air := smoothstep(-.17,.28,-drop)
	var land := smoothstep(-.052,.091,drop)*(1.-smoothstep(.097,.396,drop))
	tuck = air+.5*land
	fall = smoothstep(.039,.647+.055*role,death-.058*role)
	_place(set_up,yaw,death)
	var busy := smoothstep(.2,.61,shot)*(1.-smoothstep(1.322,1.708,shot))
	reach = smoothstep(.209,.565,shot)*(1.-smoothstep(.714,.95,shot))
	var insert := smoothstep(.822,1.164,shot)*(1.-smoothstep(1.31,1.61,shot))
	var glance := .5+.5*sin(t*2.37+role)
	var read := .13+.43*glance+.44*smoothstep(.26,.755,shot)*(1.-smoothstep(1.17,1.66,shot))
	var adjust := sin(PI*spread)
	var sink := .021+.075*adjust+.082*air+.163*land
	var bend := .146*stride+.119*adjust+.16*land-.091*fall
	var twist := -.067*sin(TAU*phase)*stride
	var nod := -.085+.08*glance
	match role:
		GUNNER:
			sink += .051*kick
			bend += .055*adjust-.132*kick-.052
			nod -= .175*spread
		LOADER:
			bend += .25*reach+.318*insert
			twist += .355*reach+.139*insert
			sink += .098*reach+.028*busy
			nod += .478*reach+.12*insert
		SPOTTER:
			bend += .052*read
			nod += .496*read-.134*kick
			twist += -.08+.143*glance
	var bob := (-.063+.044*cos(TAU*(phase*2.+.115)))*stride
	var sway := sin(phase*TAU)*stride
	var shift := Vector3(-.034*sway+.015*step,bob-sink+.006*sin(3.21*t+role),.016*stride-.032*kick)
	var hips := Basis(Y,.095*sway)
	pose[0] = Transform3D(hips,rest[0]+shift)
	var torso := Basis(Y,twist)*Basis(X,bend)*Basis(Z,.038*sway)
	var pivot := rest[1]
	chest = Transform3D(torso,pivot+shift-torso*pivot)
	pose[1] = Transform3D(torso,chest*pivot)
	pose[2] = Transform3D(Basis(Y,.57*twist-.12*spread*(role-1))*Basis(X,nod+.037*stride+.35*fall),chest*rest[2])
	_legs(shift,hips,step)
	match role:
		GUNNER: _gunner(grips,kick)
		LOADER: _loader(shot,busy,port)
		SPOTTER: _spotter(read)
	for i in pose.size(): bones.set_bone_pose(i,pose[i])
