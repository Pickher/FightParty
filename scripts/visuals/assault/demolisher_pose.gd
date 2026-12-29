extends RefCounted
## Pose in metres. The air-drop skin has +X forward and its right arm at +Z.
## Poses are absolute, so dropping a model and sampling it again is lossless.
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const STRIDE := 2.24
const CONTACT := .527
const HIPS := Vector3(-.025,1.19,0.)
const UPPER := Vector3(.16,-.385,.088)
const LOWER := Vector3(-.09,-.489,.093)
const REACH := .933
const Barrel := preload("res://scripts/visuals/assault/demolisher_barrel.gd")
const SIDES := [-1,1]
var hips: Transform3D
var chest: Transform3D
var thigh: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var shin: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var boot: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var upper: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var gun: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var rail: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var kick := 0.
var bank := 1
var surge := 0.
var fall := 0.

static func pulse(t: float, a: float, b: float, c: float, d: float) -> float:
	return smoothstep(a,b,t)*(1.-smoothstep(c,d,t))

static func mirrored(v: Vector3, side: int) -> Vector3:
	return Vector3(v.x,v.y,v.z*side)

static func axis(side: int) -> Basis:
	return Basis(Quaternion(Vector3(.21,-.517,.183*side).normalized(),X))

func muzzle(side: int) -> Vector3:
	return rail[int(side>0)]*(X*(Barrel.MOUTH-(Barrel.STROKE*kick if side==bank else 0.)))

# Solve the knee on the outward bend plane. Work backwards from the contact
# point: the planted foot travels exactly as far as the unit advances.
func _leg(i: int, side: int) -> void:
	var start := hips*Vector3(0.,-.02,.294*side)
	var a := mirrored(UPPER,side)
	var b := mirrored(LOWER,side)
	var v := boot[i].origin-start
	var d := clampf(v.length(),.12,REACH)
	var dir := v.normalized()
	var projection := (a.length_squared()-b.length_squared()+d*d)/(2.*d)
	var axis_knee := (X+Z*(.22*side)).slide(dir).normalized()
	var knee := dir*projection+axis_knee*sqrt(maxf(0.,a.length_squared()-projection*projection))
	thigh[i] = Transform3D(Basis(Quaternion(a.normalized(),knee.normalized())),start)
	shin[i] = Transform3D(Basis(Quaternion(b.normalized(),(v-knee).normalized())),start+knee)

func _step(i: int, side: int, phase: float, moving: float, boost: float) -> void:
	var t := fposmod(phase+.5*i,1.)
	var u := clampf((t-CONTACT)/(1.-CONTACT),0.,1.)
	var heel := smoothstep(.866,1.,t)+1.-smoothstep(0.,.13,t)
	var push := pulse(t,.403,.55,.61,.84)
	var pitch := (.10*heel-.213*push)*moving
	var run := STRIDE*(CONTACT*.5-t)
	if u>0.: run = STRIDE*(CONTACT*(smoothstep(0.,1.,u)-.5)-.027*sin(TAU*u))
	var roll := Basis(Z,pitch)
	var anchor := Vector3(.045+lerpf(.064*side,run,moving),.296,(.475-.038*moving)*side)
	var pivot := Vector3(.565 if pitch<0. else -.335,-.296,0.)
	anchor += pivot-roll*pivot
	anchor.y += (.161+.036*boost)*pow(sin(PI*u),2.)*moving
	boot[i] = Transform3D(roll,anchor)

func _arm(i: int, side: int, arm: Basis, aim: Basis) -> void:
	var joint := chest*Vector3(-.017,.497,.565*side)
	upper[i] = Transform3D(arm,joint)
	var elbow := upper[i]*Vector3(.015,-.307,.233*side)
	gun[i] = Transform3D(aim*axis(side),elbow)
	rail[i] = Transform3D(aim,elbow+aim*Vector3(0.,.158,.106*side))

func sample(time: float, distance: float, velocity: float, side: int, shot: float,
		overload: float, death: float, corrode: bool, steering: float) -> void:
	bank = side
	var phase := fposmod(distance/STRIDE,1.)
	var moving := smoothstep(.035,2.6,velocity)
	var aim := pulse(shot,-.18,-.009,.19,.67)
	var brace := pulse(shot,-.16,-.017,.13,.536)
	var cycle := pulse(shot,.234,.387,.488,.695)
	var boost := pulse(overload,0.,.19,14.48,15.)
	surge = pulse(overload,.0,.193,.28,.78)*(1.-aim)
	kick = pulse(shot,.0,.046,.064,.252)
	var lag := maxf(0.,shot-.053) if shot<1. else 0.
	var shock := kick-.135*sin(32.*lag)*exp(-11.*lag)
	var breath := sin(3.12*time)*(1.-brace)
	var weight := moving*(1.-brace)
	var roll := sin(TAU*phase-.26)*weight
	var stride := cos(TAU*phase-.21)*weight
	var bump := weight*(.023*cos(TAU*2.*phase+.18)-.016)
	var pivot := steering*(1.-moving)*(1.-brace)
	var shift := Vector3(-.044*shock+.028*brace,bump-.044*brace-.043*surge,-.078*roll-.052*side*brace-.086*pivot)
	hips = Transform3D(Basis(Y,-.116*stride)*Basis(X,.033*roll),HIPS+shift)
	for i in 2:
		_step(i,SIDES[i],phase,weight,boost)
		if pivot*SIDES[i]>0.:
			boot[i].origin.y += absf(pivot)*.097
			boot[i].basis = Basis(Y,pivot*.24)
		# Lower the pelvis only enough for the less flexible leg to reach.
		var foot := boot[i].origin-hips*Vector3(0.,-.02,.294*SIDES[i])
		hips.origin.y += minf(0.,foot.y+sqrt(maxf(.01,REACH*REACH-foot.x*foot.x-foot.z*foot.z)))
	var lean := -.037-.086*weight-.043*boost*(1.-brace)+.022*breath-.132*brace+.124*shock+.15*surge
	var twist := .174*pivot+.116*stride+side*(.292*aim-.159*shock-.086*cycle)
	var tilt := -.053*roll-.127*steering*(1.-brace)-.067*side*aim
	chest = Transform3D(Basis(Y,twist)*Basis(X,tilt)*Basis(Z,lean),hips*Vector3(.025,.11,0.))
	fall = 0.
	if death>=0.:
		if corrode: _kneel(death)
		else: _collapse(death)
	for i in 2:
		var s: int = SIDES[i]
		_leg(i,s)
		var active := aim if s==side else 0.
		var other := aim-active
		var drive := shock if s==side else 0.
		var rack := cycle if s==side else 0.
		var swing := stride*s
		# Upper arms counter-swing with the opposite leg. The off hand
		# tucks towards the belt as the firing shoulder comes forward.
		var pitch := .215+.365*swing+.016*breath+.718*active-.455*drive-.47*other+.228*surge
		var arm := Basis(Y,twist*.42)*Basis(Z,pitch)*Basis(X,s*(-.065-.14*surge+.14*active))
		var pitch_gun := -.36+.067*s+.207*swing+.024*breath-.245*other+.293*surge
		pitch_gun = lerpf(pitch_gun,-.047,active)+.325*drive-.29*rack
		var attack := Basis(Y,s*(.126+.094*active-.24*surge))*Basis(Z,pitch_gun)*Basis(X,-s*.376*rack)
		if death>=0. and corrode:
			_catch(i,s,death,arm,attack)
			continue
		if death>=0.:
			var release := smoothstep(.0,.168,death)
			var thrown := pulse(death,.02,.24+.044*s,.29,.68+.092*s)
			var rebound := maxf(0.,death-(.79+.073*s))
			var bounce := sin(23.*rebound)*exp(-7.3*rebound)
			var hit_arm := Basis(Y,-s*.41*fall)*Basis(Z,.235+thrown*.9-.34*fall)*Basis(X,-s*(.14+.54*thrown+.46*fall))
			var hit_gun := Basis(Y,-s*(.21+.74*thrown+(.88+.28*s)*fall))*Basis(Z,-.37+1.01*thrown+.22*fall+.153*bounce)
			arm = arm.slerp(hit_arm,release)
			attack = attack.slerp(hit_gun,release)
		_arm(i,s,arm,attack)

func _collapse(t: float) -> void:
	var brace := pulse(t,.0,.096,.121,.344)
	var flight := clampf((t-.074)/.57,0.,1.)
	var hip_down := flight*flight
	var thump := maxf(0.,t-.644)
	var settle := sin(thump*19.)*exp(-5.7*thump)
	fall = smoothstep(.103,.807,t)
	var slump := minf(1.,t*5.)
	var lean := .43*brace+1.48*fall-.088*settle
	var offset := Vector3(-.18*brace-.84*smoothstep(.0,.739,t),-.682*hip_down+.079*maxf(0.,settle),.14*fall)
	hips.origin = hips.origin.lerp(HIPS,slump)+offset
	hips.basis = hips.basis.slerp(Basis(Y,.18*fall)*Basis(Z,.62*fall),slump)
	chest = Transform3D(Basis(Y,-.191*fall)*Basis(X,.103*brace)*Basis(Z,lean),hips*Vector3(.025,.11,0.))
	for i in 2:
		var s: int = SIDES[i]
		var slide := smoothstep(.08,.57+.1*s,t)
		var foot := Vector3(.045+.064*s-.135*slide,.296+.12*slide,(.475+.098*slide)*s)
		var air := pulse(t,.08,.312,.32,.567+.103*s)
		foot.y += (.22-.067*s)*air
		foot.x -= .17*air
		boot[i] = boot[i].interpolate_with(Transform3D(Basis(Y,-.33*s*slide)*Basis(Z,1.01*slide+.31*air),foot),smoothstep(0.,.212,t))

# Acid locks the right shoulder. The left knee buckles first. Weight then
# transfers to the forearms, which slip out from under the breastplate.
func _kneel(t: float) -> void:
	var recoil := pulse(t,.0,.107,.136,.37)
	var curl := smoothstep(.146,.49,t)
	var spasm := sin(29.*t)*pulse(t,.12,.23,.43,.85)
	var left := smoothstep(.32,.79,t)
	var right := smoothstep(.637,1.056,t)
	var lurch := left-right
	var tip := clampf((t-1.09)/.59,0.,1.)
	var land := maxf(0.,t-1.68)
	var bounce := sin(19.*land)*exp(-7.*land)*(1.-smoothstep(.59,.85,land))
	fall = tip*tip
	var squash := .045*pulse(t,.65,.79,.805,.99)
	hips.origin += Vector3(-.073*recoil-.108*left+.35*fall,
			-.375*left-.198*right-.012*fall-squash+.038*bounce,
			-.15*lurch+.072*right)
	hips.basis = Basis(Y,-.16*lurch)*Basis(X,.24*lurch)*Basis(Z,-.2*curl-1.13*fall)
	var pitch := .258*recoil-.337*curl-.31*left+.253*right-1.068*fall+.054*spasm+.156*bounce
	var lean := -.19*curl+.37*lurch+.115*right+.055*spasm
	var twist := -.37*recoil+.42*curl-.29*right-.201*fall
	var axis_chest := Basis(Y,twist)*Basis(X,lean)*Basis(Z,pitch)
	chest.basis = chest.basis.slerp(axis_chest,smoothstep(.0,.098,t))
	chest.origin = hips*Vector3(.025,.11,0.)+Y*(.046*fall+.036*maxf(0.,bounce))
	for i in 2:
		var s: int = SIDES[i]
		var knee := left if i==0 else right
		var trailing := smoothstep(1.12+.052*s,1.86+.052*s,t)
		var boot_pitch := -.12*knee-.20*trailing
		var angle := -1.37*knee*s-.27*trailing*s
		var bend := Basis(Y,angle)*Basis(Z,boot_pitch)
		var pivot := Vector3(.58,-.296,0.)
		var anchor := Vector3(.045+.064*s-.512*knee-.170*trailing,.296,(.475+.11*knee+.083*trailing)*s)
		anchor.y += (pivot-bend*pivot).y+.046*sin(PI*knee)
		anchor.x -= .064*s*knee
		boot[i] = Transform3D(bend,anchor)

func _catch(i: int, s: int, t: float, arm: Basis, aim: Basis) -> void:
	var shield := pulse(t,.06,.32,.44,.88) if s>0 else 0.
	var shake := sin(t*30.+s)*pulse(t,.08,.22,.47,.78)
	var reach := smoothstep(.395+.098*s,1.01+.098*s,t)
	var buckle := smoothstep(1.31+.094*s,1.81+.094*s,t)
	var slip := smoothstep(1.48,2.04+.087*s,t)
	var rebound := maxf(0.,t-1.68-.035*s)
	var shock := sin(18.*rebound)*exp(-6.1*rebound)*(1.-smoothstep(.54,.8,rebound))
	var pitch := .06+.57*shield+.53*reach-(.49+.41*s)*slip+.065*shake+.17*shock
	var swing := Basis(Y,-s*.27*slip)*Basis(Z,pitch)*Basis(X,-s*(.282-.78*buckle))
	var level := lerpf(-.54+.063*shake+.93*shield,-1.31,reach)+1.068*buckle+.035*shock+(.052-.025*s)*slip
	var spread := .082+1.20*shield-(1.13+.67*s)*slip
	var roll := s*(.38*shield+.42*slip)
	var bore := Basis(Y,s*spread)*Basis(Z,level)*Basis(X,roll)
	var react := smoothstep(.0,.156,t)
	_arm(i,s,arm.slerp(swing,react),aim.slerp(bore,react))
	# Once a muzzle touches down, let the wrist pivot instead of driving
	# the tube into the ground as the shoulder continues to sink.
	var lip := .158*cos(roll)-.146
	var limit := asin(clampf((.011-gun[i].origin.y)/sqrt(Barrel.MOUTH*Barrel.MOUTH+lip*lip),-1.,0.))-atan2(lip,Barrel.MOUTH)
	if level<limit and reach>.05:
		bore = Basis(Y,s*spread)*Basis(Z,limit)*Basis(X,roll)
		_arm(i,s,swing,bore)
