extends "res://scripts/visuals/assimilator_mother.gd"
## Deterministic example events for an art viewer. This never writes to a unit.
const Spill = preload("res://scripts/visuals/mother_spill.gd")
const Shell = preload("res://scripts/visuals/mother_shell.gd")
const Trail = preload("res://scripts/visuals/mother_trail.gd")
const Factory = preload("res://scripts/visuals/mother_factory.gd")
const CLIPS := ["idle","move","fire","retreat","hatch","load","convert","convert_heavy","hit","death"]
const NAMES := ["巡视","前进","炮击","退射","孵化","装填","轻转化","重转化","受击","死亡"]
const LENGTHS := [3.2,3.6,4.86,3.36,11.,4.21,6.52,9.72,1.48,4.04]
const CELL := .55
const UNTIL := 2.64
const COMBINED := 6.12
const DOCK := .68
const THREAT := 1.94
const CLEAR := 2.58
const FATAL := .57
const REOPEN := 8.16

class Frame extends Pose:
	var ammo := 0
	var alert := false
	var blocked := false

var spill := Spill.new()
var shell := Shell.new()
var trail := Trail.new()
var factory := Factory.new()
var supply := Shell.Rat.new()
var state := Frame.new()
var ammo: int:
	get: return state.ammo
var alert: bool:
	get: return state.alert
var blocked: bool:
	get: return state.blocked
var flight := 0.
var rules: Dictionary
var magazine: Dictionary
var gun: Dictionary
var rat: Dictionary
var recipes: Dictionary

func setup() -> void:
	super.setup()
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/同化者/同化之母/unit.json"))
	rat = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/同化者/爆鼠/unit.json"))
	magazine = rules.skills.brood_ammo
	gun = rules.attack_modes[0]
	recipes = rules.skills.assimilation_factory.recipes
	for part in [shell,trail,factory,supply,spill]:
		add_child(part)
		part.setup()
	supply.scale = Vector3.ONE*(Shell.RADIUS/Shell.Rat.RADIUS)
	supply.rotation.y = PI*.5
	sample("idle",0.)

func _frame(clip: String, t: float, offset := 0.) -> Frame:
	var p := Frame.new()
	p.clock = t
	var count := int(magazine.initial)
	var progress := t+offset
	var first := -1.
	var shots := 0
	var production := float(magazine.production_seconds)
	match clip:
		"move":
			p.gait = 1.
			p.travel = float(rules.speed)*CELL*t
		"fire":
			first = .50
		"retreat","combined":
			first = .42
			p.gait = 1.-smoothstep(UNTIL,UNTIL+.36,t)
			p.retreating = true
			p.travel = -float(rules.speed)*CELL*minf(UNTIL,t)
			if clip=="combined":
				# The carrier delivered 1.2 s before this pass began.
				p.converting = t+1.2
				p.exit_age = p.converting-float(recipes.expedition_assault.seconds)
				p.hit = t-1.98
				progress += 7.4
		"hatch":
			count = int(magazine.capacity)-1
		"load":
			count = 0
			p.loading = t-DOCK
			var added := t-(DOCK+float(rat.skills.brood_supply.load_seconds))
			if added>=0.: count = 1
			p.empty = clampf(-added,0.,.24)
			var safe := CLEAR+float(magazine.safe_seconds)
			p.alert = t>=THREAT and t<safe
			p.guard = clampf(t-THREAT,0.,.18)-clampf(t-safe,0.,.18)
		"convert","convert_heavy":
			p.heavy = clip=="convert_heavy"
			p.converting = t
			var ready := float(recipes.expedition_demolisher.seconds if p.heavy else recipes.expedition_assault.seconds)
			p.exit_age = t-(REOPEN if p.heavy else ready)
			p.blocked = t>=ready and p.exit_age<0.
		"hit":
			p.hit = t-.33
			p.converting = 2.+t
			progress += 6.1
		"death":
			p.death = t-FATAL
			p.clock = minf(t,FATAL)
			first = .43
			progress = 5.+p.clock
	if first>=0. and p.clock>=first:
		shots = 1+floori((p.clock-first)/float(gun.interval))
		p.shot = t-(first+(shots-1)*float(gun.interval))
	count -= shots
	if progress>=production:
		count += 1
		p.hatched = progress-production
		progress = 0. if count==int(magazine.capacity) else p.hatched
	p.brood = progress/production
	p.ammo = count if p.death<0. else 0
	return p

func sample(clip: String, seconds: float, offset := 0.) -> void:
	var duration: float = COMBINED if clip=="combined" else LENGTHS[CLIPS.find(clip)]
	var t := clampf(seconds,0.,duration)
	state = _frame(clip,t,offset)
	# Reconstruct the exact opening at launch, not the current muzzle of a
	# retreating or dying body. One flight + impact fits inside one cooldown.
	var origin := Vector3.ZERO
	var target := Vector3.ZERO
	flight = 0.
	if state.shot>=0.:
		var launch := _frame(clip,t-state.shot,offset)
		launch.shot = 0.
		pose(launch)
		origin = body.position+vent.position+Vector3.UP*.016
		target.z = 5.5 if clip=="fire" else 2.79
		flight = absf(target.z-launch.travel)/CELL/float(gun.delivery.speed)
	shell.sample(state.shot,flight,origin,target)
	pose(state)
	_supply(clip,t)
	factory.position = body.position
	var destination := Vector3.BACK*1.10055
	if state.heavy: destination = Vector3.BACK.rotated(Vector3.UP,-PI*.25)*1.21055
	factory.sample(state.converting,state.heavy,state.exit_age,destination,intake.position)
	var ripple := state.shot
	for age in [state.hit,state.converting-.86,state.exit_age-.14,state.hatched,state.death-.63]:
		if age>=0. and (ripple<0. or age<ripple): ripple = age
	var distance := 0.
	var pass_time := 0.
	if clip in ["move","retreat","combined"]:
		pass_time = duration if clip=="move" else UNTIL
		distance = float(rules.speed)*CELL*pass_time*(1. if clip=="move" else -1.)
	var age := state.clock+(1.2 if pass_time==0. and clip!="idle" else 0.)
	trail.sample(age,state.travel,pass_time,distance,ripple)
	var burst := state.death-BREAK
	spill.position = body.position
	spill.sample(burst,float(rules.skills.sludge_trail.death_radius)*CELL)
	trail.visible = burst<.4

func _supply(clip: String, t: float) -> void:
	var duration := float(rat.skills.brood_supply.load_seconds)
	supply.visible = clip=="load" and t<DOCK+duration and not alert
	if not supply.visible: return
	var remaining := maxf(0.,DOCK-t)*float(rat.speed)*CELL
	var contact := Vector3(-1.10-remaining,Shell.RADIUS+.014,0.)
	var u := smoothstep(0.,duration,state.loading)
	supply.position = contact.lerp(flank.position+Vector3.RIGHT*.33,u)
	supply.position.y += .30*u*(1.-u)
	supply.sample_ball((u*.53-remaining)/Shell.RADIUS)

# The carrier's grip and the mouth are sampled on opposite sides of
# the same handoff. The factory clock only begins on release.
func open_intake(relative_time: float) -> void:
	state.receiving = minf(.5,relative_time+.5)
	pose(state)

func status() -> String:
	if state.death>=BREAK: return "死亡铺泥   ·   30 s"
	if state.death>=0.: return "库存清空"
	if state.receiving>=0.: return "后口接收"
	if blocked: return "出口受阻   ·   成品等待"
	if state.exit_age>=0.: return "爆破手出舱" if state.heavy else "突击部队出舱"
	if state.converting>=0.:
		var seconds := float(recipes.expedition_demolisher.seconds if state.heavy else recipes.expedition_assault.seconds)
		return "转化   %.1f / %d s"%[minf(state.converting,seconds),seconds]
	if alert: return "警戒   ·   停止外部装填"
	if ammo==0: return "接收爆鼠" if state.loading>=0. else "空仓"
	if ammo==int(magazine.capacity): return "满仓   ·   暂停孵化"
	if state.loading>=0.: return "装填完成"
	return "孵化   %.1f / %d s"%[state.brood*float(magazine.production_seconds),magazine.production_seconds]
