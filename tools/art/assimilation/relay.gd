extends Node3D
## Both studies sample a shared clock, even on seek.
const Mother = preload("res://tools/art/assimilation/mother_study.gd")
const Nest = preload("res://tools/art/assimilation/rat_nest.gd")
const CLIPS := ["transfer","combined",Nest.CLIPS[0],Nest.CLIPS[1]]
const NAMES := ["收运转化","边退边打",Nest.NAMES[0],Nest.NAMES[1]]
const LIFT := 2.64
const HANDOFF := 6.
const RELEASE := HANDOFF-.94
const LENGTHS := [HANDOFF+6.52,Mother.COMBINED,Nest.LENGTHS[0],Nest.LENGTHS[1]]
# Fly around the left flank, then square up on the -Z rear approach.
const START := Vector3(-2.70,.025,-.23)
const TURN := Vector3(-1.45,.025,-1.88)
const REAR := Vector3(0.,.025,-3.46)
const STAGING := Mother.Factory.STAGING
var carrier: Mother.Factory.Carrier
var nest := Nest.new()
var mother := Mother.new()
var focus: Vector3
var height: float
var bearing: float

func setup() -> void:
	add_child(mother)
	mother.setup()
	add_child(nest)
	nest.setup(mother)
	carrier = mother.factory.get_carrier()
	sample("transfer",0.)

func sample(clip: String, t: float) -> void:
	nest.visible = clip in Nest.CLIPS
	if nest.visible:
		nest.sample(clip,t)
		focus = nest.focus
		height = nest.height
		bearing = nest.bearing
	elif clip=="transfer":
		_transfer(t)
	else:
		mother.sample("combined",t)
		var settle := smoothstep(2.1,3.58,t)
		focus = Vector3(0.,.83,1.15-1.12*settle)
		height = 4.46
		bearing = -1.36

func _transfer(t: float) -> void:
	if t<HANDOFF:
		var patrol := fposmod(t-HANDOFF,3.2)
		mother.sample("idle",patrol,t-patrol)
		mother.trail.sample(t+1.2,0.,0.,0.,-1.)
		mother.open_intake(t-HANDOFF)
		if t<RELEASE: _approach(t)
		else: mother.factory.deliver(t-HANDOFF)
	else:
		mother.sample("convert",t-HANDOFF,HANDOFF)
	var follow := smoothstep(LIFT-.34,RELEASE,t)
	var enter := smoothstep(RELEASE-.18,HANDOFF,t)
	var forward := smoothstep(HANDOFF+.5,HANDOFF+4.63,t)
	focus = Vector3(-1.36*(1.-follow),.79-.13*enter,-.46-.84*follow+.45*enter+1.24*forward)
	height = 3.12+.23*follow-.92*enter+.33*forward
	bearing = -3.24+.84*smoothstep(LIFT+.59,RELEASE+.47,t)+1.55*forward

func _approach(t: float) -> void:
	carrier.show()
	if t<LIFT:
		carrier.position = START
		var heading := TURN-START
		carrier.rotation.y = atan2(heading.x,heading.z)
		# Reserve the first 0.12 s of the half-second pickup for the seal.
		# The disc peels away at normal speed after the claws take over.
		var pull := t
		if t>=.91: pull = remap(t,.91,1.03,.91,1.11)
		if t>=1.03: pull = remap(t,1.03,1.41,1.11,2.05)
		if t>=1.41: pull = remap(t,1.41,LIFT,2.05,3.4)
		carrier.sample("hook",pull)
		return
	var u := (t-LIFT)/(RELEASE-LIFT)
	carrier.sample("carry",u*2.4)
	# The curve supplies the whole displacement. Keep the carrier's bank
	# and bob, rotating the passenger lengthwise during the turn.
	var along := u-sin(TAU*u)*.40/TAU
	var tangent := START.bezier_derivative(TURN,REAR,STAGING,along)
	var position_local := START.bezier_interpolate(TURN,REAR,STAGING,along)
	position_local.y += .17*pow(sin(PI*u),2.)
	carrier.rotation.y = atan2(tangent.x,tangent.z)
	carrier.position = position_local
	carrier.cargo.position.z -= carrier.body.position.z
	carrier.body.position.z = 0.
	carrier.cargo.rotation.y = PI*.5*smoothstep(.30,.94,u)
