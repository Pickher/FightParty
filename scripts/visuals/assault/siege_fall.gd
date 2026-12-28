extends RefCounted
## Deterministic, articulated falls. Each sample starts at the live skin's
## last position, so seeking never accumulates forces or starts another fall.
const Crew := preload("res://scripts/visuals/assault/siege_operator.gd")
const Fire := preload("res://scripts/visuals/assault/siege_fire.gd")
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const SCALE := Crew.SCALE
const DELAY := [.0,.042,.083]
const HANG := [.567,.475,.526]
const EJECT := [.79,.671,.725]
const ON_FOOT := [Vector3(-1.31,0.,.27),Vector3(-.41,0.,-1.12),Vector3(.764,0.,1.073)]
const IN_CAB := [Vector3(-1.53,0.,.55),Vector3(-1.24,0.,-1.24),Vector3(2.24,0.,.264)]
const RUN := [Vector3(-.92,0.,.39),Vector3(-.44,0.,-.898),Vector3(.82,0.,.572)]
const PELVIS := Vector3(0.,.71,0.)
var actor: Crew
var index: int
var up: Vector3
var height: float
var rest: PackedVector3Array
var body: Array[Transform3D]
var side: float
var prone: bool
var roll: float
var settle := 0.
var weight := 0.

static func touchdown(i: int, riding: bool) -> float:
	return DELAY[i]+(EJECT[i] if riding else HANG[i])

# Place the end of a limb at or above the ground without stretching the
# segment. Once the elbow touches, the forearm may still rotate freely.
func _link(j: int, anchor: Vector3, direction: Vector3, clearance: float, support: float, ease: float) -> Vector3:
	var bind := rest[j+1]-rest[j]
	var axis := direction.normalized()
	var base := height+up.dot(anchor-PELVIS)
	# Gravity closes the remaining gap under a passive limb, joint by
	# joint. Targets are the thickness of the glove, boot or knee guard.
	var rise := maxf((clearance-base)/bind.length(),axis.dot(up))
	rise = clampf(lerpf(rise,(support-base)/bind.length(),ease),-.998,.998)
	axis = axis.slide(up).normalized()*sqrt(1.-rise*rise)+up*rise
	body[j] = Transform3D(Basis(Quaternion(bind.normalized(),axis)),anchor)
	return anchor+axis*bind.length()

func _leg(j: int, s: float, lift: float, flex: float, open: float, toe: float) -> void:
	var swing := Basis(Z,s*open)
	var bend := .126
	if not prone and s==side: bend += .093 if index==0 else .074
	var knee := _link(j,rest[j],swing*Basis(X,-lift)*-Y,.086,bend,settle)
	var heel := .079 if prone else (.163 if index==0 else .142)
	if prone: heel += .101*(1.-weight)
	if not prone and index==1 and s>0.: heel = .101
	var foot := _link(j+1,knee,swing*Basis(X,flex-lift)*-Y,heel,heel,weight)
	var sole := swing*Basis(X,toe)*Basis(Y,s*.12)
	body[j+2] = Transform3D(sole,foot)

func _arm(j: int, upper: Vector3, lower: Vector3, twist: float) -> void:
	var shoulder := actor.chest*rest[j]
	var elbow := _link(j,shoulder,upper,.078,.066 if index==2 else .088,settle)
	var palm := .048 if prone and index==2 else (.086 if index==1 else .076)
	var hand := _link(j+1,elbow,lower,.074,palm,weight)
	var bone := rest[j+2]-rest[j+1]
	var dir := (hand-elbow).normalized()
	body[j+2] = Transform3D(Basis(dir,twist)*Basis(Quaternion(bone.normalized(),dir)),hand)

func _spine(lean: float, bank: float, twist: float, nod: float, look: float) -> void:
	var torso := Basis(Y,twist)*Basis(Z,bank)*Basis(X,lean)
	body[0] = Transform3D(Basis.IDENTITY,PELVIS)
	actor.chest = Transform3D(torso,rest[1]-torso*rest[1])
	body[1] = Transform3D(torso,rest[1])
	var head := torso*Basis(Y,look)*Basis(X,nod)
	body[2] = Transform3D(head,actor.chest*rest[2])

func _orient(pos: Vector3, axis: Basis) -> void:
	up = axis.transposed()*Y
	height = pos.y/SCALE
	var scaled := axis.scaled_local(Vector3.ONE*SCALE)
	actor.root.transform = Transform3D(scaled,pos-scaled*PELVIS)

# After the first hard contact there is a smaller bounce and a damped
# shoulder roll. Wrists and boots trail the pelvis by different amounts.
static func _ring(t: float, frequency: float, drag: float) -> float:
	return 0. if t<0. else sin(t*frequency)*exp(-drag*t)

func _land(t: float, span: float, progress: float, brace: float, running: bool) -> void:
	var spread := smoothstep(.0,.46,progress)
	var drop := smoothstep(.63,1.07,progress)
	var hit := _ring(t,22.,7.)
	var bend := .34*brace-.11*spread+.115*drop+.19*hit
	var look := side*(.24+.5*drop+.22*_ring(t-.09,18.,5.))
	if prone:
		bend = .28*brace+.15*spread-.542*drop-.16*hit
		look *= 1.38
	var rest_bend: float = [-.265,-.114,-.04][index]
	if prone: rest_bend = [-.259,-.086,-.045][index]
	bend = lerpf(bend,rest_bend,smoothstep(-.047,.188,t))
	_spine(bend,side*(.135*brace-.071*drop+.086*hit),-.117*side*spread,
		.42*brace-.155*spread+.29*hit+.11*drop,look)
	for k in 2:
		var s := 2.*k-1.
		var j := 3+6*k
		var high := s==side
		var delay := .079 if high else -.018
		var falling := smoothstep(-.34*span+delay,.146+delay,t)
		settle = smoothstep(-.121+delay,.206+delay,t)
		weight = smoothstep(-.079+delay,.396+delay,t)
		var fling := _ring(t-delay,17.+k*2.,5.6)
		var raised := (.907 if high else .426)+.321*brace
		var folded := (1.21 if high else .874)+.346*brace
		var opening := .174+.23*spread
		var low := .364 if high else .039
		if index==1: low = .602 if high else .251
		if prone: low = -.108 if high else -.044
		var lift := lerpf(raised,low,falling)+.34*fling
		var knee := lerpf(folded,absf(low)*1.81+.075,falling)+.53*fling
		var toe := knee-lift+.136+(.97 if prone else .09)*falling+.26*fling
		var gap := lerpf(opening,.211 if high else .43,falling)
		if index==1: gap *= .63
		_leg(j,s,lift,knee,gap,toe)
		settle = smoothstep(-.068-delay,.205-delay,t)
		weight = smoothstep(.022-delay,.446-delay,t)
		var down := smoothstep(-.19+delay,.234+delay,t)
		var whip := _ring(t-.063-delay,18.,5.6)
		var arm := Vector3(s*(.32+.43*spread),.11 if high else -.55,.52-.48*spread)
		var fore := Vector3(s*.19,.671 if high else -.254,.94)
		if running:
			arm = Vector3(s*.49,.18 if high else -.41,1.)
			fore = Vector3(s*.38,.65,.74)
		var end_arm := Vector3(s*.89,-.46 if high else -.94,-.39)
		var end_fore := Vector3(s*.67,.61 if high else -.56,-.28)
		if index==1 or prone:
			end_arm = Vector3(s*.69,.428 if high else -.85,.33)
			end_fore = Vector3(-s*.49 if high else s*.62,.91 if high else -.18,.31)
		if running and index==1 and not high:
			end_arm = Vector3(.657,-.144,.3)
			end_fore = Vector3(-.24,.77,.19)
		arm = arm.lerp(end_arm,down)+Z*(.43*whip)
		fore = fore.lerp(end_fore,smoothstep(-.1+delay,.324+delay,t))+Z*(.72*whip)
		_arm(j+3,arm,fore,-s*(.345+.36*down+.311*whip))

func _blast(t: float, riding: bool, pos: Vector3) -> void:
	var span: float = EJECT[index] if riding else HANG[index]
	var u := minf(1.,t/span)
	var after := t-span
	var skid := maxf(after,0.)
	var dir: Vector3 = IN_CAB[index] if riding else ON_FOOT[index]
	var distance := u+.131*(1.-exp(-6.7*skid))
	var aim := atan2(dir.x,dir.z)+(0. if prone else PI)
	var yaw := lerp_angle(actor.heading,aim+side*(.38 if riding else .205),smoothstep(.013,.92,u))
	var tuck := sin(PI*smoothstep(.0,.96,u))
	var rock := _ring(after,17.1,6.7)
	var turn := smoothstep(.032,1.044,u)
	var pitch := (1.62 if prone else -1.584)*turn+(.149 if prone else -.161)*rock
	var spin := roll*smoothstep(.24,1.11,u)+side*(.19*rock+.42*tuck)
	if riding:
		spin += side*(.57 if index!=1 else -.88)*sin(PI*u)
		pitch += .24*sin(TAU*u)
	var axis := Basis(Y,yaw)*Basis(X,pitch)*Basis(Y,spin)
	pos += dir*distance
	var contact: float = [.261,.267,.244][index]
	pos.y = lerpf(pos.y,contact,u)+4.905*span*span*u*(1.-u)
	pos.y += 4.905*maxf(0.,skid*(.217-skid))
	_orient(pos,axis)
	_land(after,span,u,tuck,false)

# The escape paths are offset and curved, with asynchronous steps. One arm
# beats at the sleeve while the other protects the head. The last stride
# shortens; the knees fold before the chest and then the head go down.
func _burn(t: float, pos: Vector3) -> void:
	var end: float = Fire.STUMBLE[index]
	var age := t-end
	var run := minf(t,end)
	var u := run/end
	var gait := smoothstep(.11,.4,run)
	var speed := (1.62+.109*index)
	var path: Vector3 = RUN[index]
	var curve := path.cross(Y)*side
	var lapse := smoothstep(0.,.78,age)
	var along := speed*(maxf(0.,run-.15)*smoothstep(.08,.43,run))
	var phase := (run+minf(.32,maxf(age,0.))*.6)*(10.81+index*.48)+index*1.94
	var yaw := lerp_angle(actor.heading,atan2(path.x,path.z),smoothstep(.028,.495,run))
	yaw += side*(.298*cos(TAU*u)+.087*sin(phase))*gait
	var lurch := smoothstep(-.18,.31,age)
	var knees := smoothstep(.012,.414,age)
	var shoulders := smoothstep(.23,.756,age)
	var strike := _ring(age-.645,22.,8.)
	var hit := _ring(age-.334,24.,8.)
	pos += path*(along+.59*minf(maxf(age,0.),.72)+.354*lapse)
	pos += curve*(.21*sin(TAU*u)*gait+.14*lapse)
	var base := lerpf(pos.y,.902+.057*sin(phase*2.),gait)
	pos.y = lerpf(lerpf(base,.597,knees),[.257,.268,.239][index],shoulders)+.084*hit+.063*strike
	var axis := Basis(Y,yaw)*Basis(X,.106*gait+.251*lurch+1.26*shoulders+.096*strike)
	axis *= Basis(Y,roll*shoulders+side*.12*sin(phase)*gait*(1.-shoulders))
	_orient(pos,axis)
	var push := .257*sin(phase*.5)+.142*sin(phase*1.6)
	_spine(.201+push*.42+.17*lurch,side*(.104+.125*cos(phase)),.244*sin(phase),.19+push,.346*sin(phase*.6))
	for k in 2:
		var j := 3+6*k
		var s := 2.*k-1.
		var stride := phase+k*PI
		var forward := -.233*cos(stride)*gait
		var high := smoothstep(-.075,1.,sin(stride))*gait
		var ankle := Vector3(s*(.114+.038*sin(phase)),.0,forward-.053)
		ankle.y = (.135+.028*lurch-height+.158*high-up.x*ankle.x-up.z*ankle.z)/maxf(.48,up.y)
		var knee := Vector3(s*.164,.023,1.)
		actor._chain(j,rest[j],PELVIS+ankle,knee,Basis(X,-.086+.51*high))
		var reach := sin(stride*.78+index)
		var upper := Vector3(s*.73,.736*reach-.241,.515)
		var lower := Vector3(-s*(.321+.473*cos(phase*.632)),.787+.234*reach,.38+.41*sin(stride))
		_arm(j+3,upper,lower,-.73*s)
	if age>-.065:
		# Fold both knees under the weight of the last step, then release
		# the lower legs, leaving the feet behind as the torso goes over.
		var standing := body.duplicate()
		_land(age-.692,.692,lapse,sin(PI*lapse),true)
		for k in 2:
			var leg := 3+6*k
			var amount := smoothstep(.248+.062*k,.74,age)
			settle = smoothstep(.391,.818,age)
			weight = smoothstep(.487,.964,age)
			var reach := 1.34*maxf(0.,1.-amount)
			var gap := .15+.139*k
			if index==1: gap = .364-.266*k
			if index==0: gap = .406-.149*k
			_leg(leg,2.*k-1.,.26*(1.-amount)-.087,reach+.091,gap,1.25)
		var fade := smoothstep(-.065,.27,age)
		for j in body.size():
			body[j] = standing[j].interpolate_with(body[j],fade)

func sample(person: Crew, death: float, riding: bool, burning: bool) -> void:
	actor = person
	settle = 0.
	weight = 0.
	index = person.role
	var delay: float = Fire.IGNITE[index] if burning else DELAY[index]
	var t := maxf(0.,death-delay)
	if t<=0.: return
	# Hold a stable final pose for slow fades and future conversion.
	t = minf(t,Fire.STUMBLE[index]+1.48 if burning else 1.81)
	rest = actor.rest
	body = actor.pose
	var previous := body.duplicate()
	var entry := actor.root.transform
	var origin: Vector3 = entry*previous[0].origin
	side = -1. if index==1 else 1.
	prone = burning or index==2
	roll = [.162,-.944,-.356][index] if not burning else [-.287,.163,-.183][index]
	if riding: roll += side*(.044 if index==1 else .184)
	if burning: _burn(t,origin)
	else: _blast(t,riding,origin)
	var blend := smoothstep(0.,.246 if burning else .189,t)
	var target := actor.root.transform
	# Blend around the pelvis instead of the feet. Rotating the actor root
	# around the latter would drag a passenger back down through the deck.
	var pivot := target*PELVIS
	var root_axes := entry.basis.orthonormalized().slerp(target.basis.orthonormalized(),blend)
	var axes := root_axes.scaled_local(Vector3.ONE*SCALE)
	var anchor: Vector3 = previous[0].origin.lerp(PELVIS,blend)
	actor.root.transform = Transform3D(axes,pivot-axes*anchor)
	for j in body.size():
		body[j] = previous[j].interpolate_with(body[j],blend)
		actor.bones.set_bone_pose(j,body[j])
