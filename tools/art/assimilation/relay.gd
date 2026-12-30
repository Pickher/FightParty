extends Node3D
## Both studies sample a shared clock, even on seek.
const Carrier = preload("res://scripts/visuals/assimilator_coroner.gd")
const Mother = preload("res://tools/art/assimilation/mother_study.gd")
const CLIPS := ["transfer","combined"]
const NAMES := ["收运转化","边退边打"]
const CARRIER_SCALE := .475/.62
const LIFT := 2.64
const RELEASE := LIFT+1.76*CARRIER_SCALE/(4.*Mother.CELL)
const HANDOFF := RELEASE+.93+.5
const LENGTHS := [HANDOFF+6.52,Mother.COMBINED]
var carrier := Carrier.new()
var mother := Mother.new()
var focus: Vector3
var height: float
var bearing: float

func setup() -> void:
	for unit in [carrier,mother]:
		add_child(unit)
		unit.setup()
	carrier.scale = Vector3.ONE*CARRIER_SCALE
	carrier.rotation.y = PI*.5
	sample("transfer",0.)

func sample(clip: String, t: float) -> void:
	carrier.visible = clip=="transfer" and t<HANDOFF+1.72
	if clip=="transfer":
		_transfer(t)
	else:
		mother.sample("combined",t)
		var settle := smoothstep(2.1,3.58,t)
		focus = Vector3(0.,.83,1.15-1.12*settle)
		height = 4.46
		bearing = -1.36

func _transfer(t: float) -> void:
	# The load touches down at the intake with exactly the same transform
	# in both actors. Hook contact and release each last half a second.
	var dock := Vector3(-.20*CARRIER_SCALE,.029-.008*CARRIER_SCALE,-1.65)
	var start := dock-Vector3.RIGHT*1.76*CARRIER_SCALE
	carrier.position = start if t<RELEASE else dock
	if t<LIFT:
		var pull := remap(t,.91,1.41,.91,2.13)
		if t<.91: pull = t
		if t>=1.41: pull = remap(t,1.41,LIFT,2.13,3.4)
		carrier.sample("hook",pull)
	elif t<RELEASE:
		carrier.sample("carry",remap(t,LIFT,RELEASE,0.,2.4))
	else:
		var drop := minf(t-RELEASE,.93)+maxf(0.,t-RELEASE-.93)*1.04
		carrier.sample("release",drop)
		carrier.position += Vector3(-2.1,3.3,-.48)*smoothstep(HANDOFF,HANDOFF+1.72,t)
	if t<HANDOFF:
		var patrol := fposmod(t-HANDOFF,3.2)
		mother.sample("idle",patrol,t-patrol)
		mother.trail.sample(t+1.2,0.,0.,0.,-1.)
	else:
		carrier.cargo.hide()
		mother.sample("convert",t-HANDOFF,HANDOFF)
	var approach := smoothstep(1.94,RELEASE+.87,t)
	var enter := smoothstep(HANDOFF-.48,HANDOFF+.9,t)
	var forward := smoothstep(HANDOFF+1.,HANDOFF+4.68,t)
	focus = Vector3(-1.43*(1.-approach),.88-.32*enter,-1.65+.80*approach+1.24*forward)
	height = 2.92+.56*approach-.52*enter-.24*forward
	bearing = -2.99+.72*smoothstep(2.3,HANDOFF+1.24,t)+1.41*forward
