extends Node3D
## Two reversible studies. All participants sample the same clock, even on seek.
const Carrier = preload("res://scripts/visuals/assimilator_coroner.gd")
const Mother = preload("res://scripts/visuals/assimilator_mother.gd")
const Rat = preload("res://scripts/visuals/assimilator_blastrat.gd")
const CLIPS := ["transfer","launch"]
const NAMES := ["收运转化","孵化突进"]
const LENGTHS := [10.65,7.07]
const CARRIER_SCALE := .475/.62
const RAT_SCALE := .268
const HANDOFF := 7.25
const LAND := 2.09
const ROLL := 2.33
const STOP := ROLL+2.52
const BURST := STOP+.47
var carrier := Carrier.new()
var mother := Mother.new()
var rat := Rat.new()
var focus: Vector3
var height: float
var bearing: float

func setup() -> void:
	for unit in [carrier,mother,rat]:
		add_child(unit)
		unit.setup()
	carrier.scale = Vector3.ONE*CARRIER_SCALE
	carrier.rotation.y = PI*.5
	rat.scale = Vector3.ONE*RAT_SCALE
	sample("transfer",0.)

func sample(clip: String, t: float) -> void:
	carrier.visible = clip=="transfer" and t<9.36
	rat.visible = clip=="launch" and t>=LAND
	if clip=="transfer":
		_transfer(t)
	else:
		_launch(t)

func _transfer(t: float) -> void:
	# Turn the load lengthwise to the intake. At the exchange both actors
	# place the same posed infantry at the same world transform.
	var dock := Vector3(-.20*CARRIER_SCALE,.029-.008*CARRIER_SCALE,-1.65)
	var start := dock-Vector3.RIGHT*1.76*CARRIER_SCALE
	carrier.position = start if t<5.8 else dock
	var travel := smoothstep(3.4,5.8,t)
	carrier.position.x -= .94*(1.-travel)
	if t<3.4:
		carrier.sample("hook",t)
	elif t<5.8:
		carrier.sample("carry",t-3.4)
	else:
		carrier.sample("release",minf(2.4,t-5.8))
		var retreat := smoothstep(HANDOFF,9.36,t)
		carrier.position += Vector3(-2.1,3.3,-.48)*retreat
	if t<HANDOFF:
		mother.sample("idle",fposmod(t-HANDOFF,3.2))
	else:
		carrier.cargo.hide()
		mother.sample("convert",t-HANDOFF)
		if mother.cargo.has(Mother.HUMAN):
			mother.cargo[Mother.HUMAN].get_node("Skeleton3D/Carbine").hide()
	var approach := smoothstep(3.,6.04,t)
	var enter := smoothstep(6.7,8.6,t)
	focus = Vector3(-1.95*(1.-approach),.87-.29*enter,-1.65+.68*approach)
	height = 2.86+.36*approach-.46*enter
	bearing = -2.98+.69*smoothstep(4.6,9.6,t)

func _launch(t: float) -> void:
	mother.sample("hatch",minf(3.,t))
	if t>=LAND:
		mother.cargo[Mother.RAT].hide()
		var offset := Vector3(0.,0.,2.67)
		if t<ROLL:
			var f := (t-LAND)/(ROLL-LAND)
			rat.position = Vector3(0.,Rat.RADIUS*RAT_SCALE+.54*f*(1.-f),2.34+.33*f)
			rat.sample_ball(TAU*(2.7+.3*f))
		elif t<STOP:
			rat.position = offset
			rat.sample("roll",t-ROLL)
		else:
			rat.position = offset+Vector3.BACK*3.*TAU*Rat.RADIUS*RAT_SCALE
			if t<BURST: rat.sample("curl",BURST-t)
			else: rat.sample("burst",t-BURST)
	# Follow the ball through the first bounce and settle before it detonates.
	var close := smoothstep(1.52,3.39,t)
	var follow := clampf((t-ROLL)/2.52,0.,1.)
	var target := 2.67+3.*TAU*Rat.RADIUS*RAT_SCALE*follow
	focus = Vector3(0.,lerpf(.94,.21,close),lerpf(.98,target,close))
	height = lerpf(3.32,1.18,close)+.37*smoothstep(4.98,5.65,t)
	bearing = -1.14
