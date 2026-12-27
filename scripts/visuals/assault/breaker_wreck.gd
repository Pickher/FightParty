extends Node3D
## A grounded cook-off. All coordinates are local metres (+Z forward).
## The same split mesh is used on a transport loss, with different dynamics.
const Model := preload("res://assets/models/expedition_breaker/expedition_breaker.glb")
const Fracture := preload("res://scripts/visuals/assault/falling_breaker.gd")
const Effects := preload("res://scripts/visuals/assault/crash_effects.gd")
const RELEASE := [.12,.24,.265,.23]
const AIR := [.81,.78,.53,.61]
const THROW := [Vector3(-2.35,0.,2.02),Vector3(1.18,0.,-2.52),
		Vector3(1.79,0.,1.98),Vector3(2.84,0.,1.19)]
const YAW := [.89,-1.27,.71,-.57]
# Downward support normals and pivot heights of the four fragments.
# Each rests on a face of the GLB's convex hull after its last bounce.
const FACE := [Vector3(-.60749,.79371,-.03131),Vector3(.99978,0.,-.02082),
		Vector3(-.99584,-.09084,-.00671),Vector3(-.99637,-.08115,-.02558)]
const HEIGHT := [.34353,.38094,.42779,.44785]
const DROP := .46
var vehicle: Node3D
var fracture := Fracture.new()
var fx := Effects.new()
var _start: Array[Vector3] = []
var _initial: Array[Quaternion] = []
var _spin: Array[Quaternion] = []
var _strike: Array[Vector3] = []

func setup() -> void:
	vehicle = Model.instantiate()
	add_child(vehicle)
	fracture.setup(vehicle)
	add_child(fx)
	fx.setup()
	for i in RELEASE.size():
		var frame := _body(RELEASE[i])
		var p: Vector3 = frame*Fracture.PIVOTS[i]
		_start.append(p)
		_initial.append(frame.basis.get_rotation_quaternion())
		_spin.append(Quaternion(FACE[i].normalized(),Vector3.DOWN))
		_strike.append(Vector3(p.x,.07,p.z)+THROW[i]*AIR[i])
	sample(-1.)

func _body(t: float) -> Transform3D:
	# Blast heaves the hull. As the right track breaks away the load
	# comes to rest on the left tread and the exposed undercarriage.
	var u := clampf((t-.04)/(DROP-.04),0.,1.)
	var age := maxf(0.,t-DROP)
	var kick := .5*Fracture.G*(DROP-.04)*(DROP-.04)*u*(1.-u)
	var rock := clampf(age/.24,0.,1.)
	var bounce := .061*sin(PI*rock)
	var roll := .26*smoothstep(.22,DROP,t)-.097*smoothstep(0.,.17,age)
	roll -= .053*sin(PI*rock)
	var s := sin(roll)
	var c := cos(roll)
	var floor_y := maxf(-.92405*s,maxf(.77614*s-.27923*c,1.1622*s-.34497*c))
	var turn := smoothstep(.05,.58,t)
	var basis := Basis(Vector3.UP,-.13*turn)*Basis(Vector3.BACK,-roll)
	return Transform3D(basis,Vector3(-.39*turn,floor_y+kick+bounce,-.18*turn))

func _piece(i: int, age: float) -> Transform3D:
	var duration: float = AIR[i]
	var a := minf(age,duration)
	var u := a/duration
	var skip := clampf((age-duration)/.21,0.,1.)
	var bounce := .32*skip*(1.-skip)
	var center: Vector3 = _start[i]+THROW[i]*(a+.21*skip*(1.-.5*skip))
	center.y = lerpf(_start[i].y,HEIGHT[i],u)+.5*Fracture.G*a*(duration-a)+bounce
	var yaw: float = YAW[i]*(u+.13*skip*(1.-.5*skip))
	var spin := Basis(Vector3.UP,yaw)*Basis(_initial[i].slerp(_spin[i],u))
	return Transform3D(spin,center-spin*Fracture.PIVOTS[i])

# Sparks escape along the ruptured bay while the slower pod rolls away.
func _cinders(i: int, t: float) -> void:
	if t>.79: return
	var side := -1. if i==0 else 1.
	for j in 11:
		var a := j*2.4
		var age := t-.039*(j%6)
		var life := .48+.1*sin(a*4.)
		if age<0. or age>=life: continue
		var velocity := Vector3(side*(4.+1.81*sin(a)),.1+2.9*cos(a),3.8*sin(a*2.))
		var head := _start[i]+velocity*age+Vector3.DOWN*(.5*Fracture.G*age*age)
		if head.y<.06: continue
		var tail := head-(velocity+Vector3.DOWN*Fracture.G*age)*minf(age,.051)
		var alpha := 1.-smoothstep(.09,life,age)
		fx.jets.streak(head,tail,.061,Color(1.,.42,.09,alpha))
		fx.jets.glow(head,Vector3.ONE*.086,Color(1.,.94,.54,alpha))

func sample(t: float) -> void:
	vehicle.transform = _body(t)
	fracture.set_damage(smoothstep(.015,.64,t))
	var local := vehicle.transform.affine_inverse()
	fx.begin(t,t-.14,Vector3(.8,0.,.13),Vector3(-.32,0.,-.67),true)
	if t>=0.:
		fx.blast(t*1.43,Vector3(0.,2.09,.13),1.08)
		fx.impact(t-.055,Vector3(0.,.1,0.),Vector3.ZERO,.92)
		fx.impact(t-DROP,Vector3(.64,.06,-.14),Vector3(-1.3,0.,-.69),.71)
		for i in RELEASE.size():
			var age: float = t-RELEASE[i]
			if age<0.: continue
			fracture._debris[i].transform = local*_piece(i,age)
			if i<2:
				fx.blast(age*1.42,_start[i],.82 if i==0 else .97)
				_cinders(i,age)
			fx.scrape(age-AIR[i],_strike[i],.79 if i<2 else .52)
		fx.embers(t-.26,Vector3(-.39,1.69,-.45),1.16)
		fx.embers(t-.77,Vector3(.42,1.19,-.73),.81)
	fx.finish()
