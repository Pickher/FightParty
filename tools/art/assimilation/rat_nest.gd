extends Node3D
## Two fixed sequences of brood events. The relay may supply its own mother.
const Mother = preload("res://tools/art/assimilation/mother_study.gd")
const Rat = preload("res://scripts/visuals/assimilator_blastrat.gd")
const CLIPS := ["load","release"]
const NAMES := ["装填护卫","破仓脱出"]
const LENGTHS := [5.45,2.60]
const CELL := Mother.CELL
const DOCK := .96
const ALERT := 2.08
const QUIET := 3.22
const FATAL := .55
const OPEN := FATAL+Mother.BREAK
const FLOOR := .017
var mother: Mother
var rats: Array[Rat] = []
var focus: Vector3
var height: float
var bearing: float
var status := ""
var _supply: Dictionary
var _size: float
var _speed: float
var _fast: float

func setup(shared: Mother = null) -> void:
	mother = shared
	if not mother:
		mother = Mother.new()
		add_child(mother)
		mother.setup()
	_supply = mother.rat.skills.brood_supply
	_size = float(mother.rat.collision_radius)*CELL/Rat.RADIUS
	_speed = float(mother.rat.speed)*CELL
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/front_rules.json"))
	_fast = _speed*float(rules.sludge_speed_multiplier)

func sample(clip: String, seconds: float) -> void:
	var t := clampf(seconds,0.,LENGTHS[CLIPS.find(clip)])
	var count := 2 if clip=="load" else int(mother.magazine.initial)
	while rats.size()<count:
		var rat := Rat.new()
		add_child(rat)
		rat.setup()
		rat.scale = Vector3.ONE*_size
		rats.append(rat)
	for rat in rats: rat.hide()
	# Clear any shell, incoming cargo or conversion carried over from the relay.
	mother.shell.hide()
	mother.supply.hide()
	mother.factory.sample(-1.,false,-1.,Vector3.ZERO,Vector3.ZERO)
	mother.state = Mother.Frame.new()
	if clip=="load": _load(t)
	else: _release(t,count)

func _load(t: float) -> void:
	var duration := float(_supply.load_seconds)
	var loaded := t>=DOCK+duration
	var safe := QUIET+float(mother.magazine.safe_seconds)
	var frame := mother.state
	frame.clock = t
	frame.ammo = int(mother.magazine.capacity)-int(not loaded)
	frame.brood = minf(t,DOCK+duration)/float(mother.magazine.production_seconds)
	frame.loading = t-DOCK
	frame.alert = t>=ALERT and t<safe
	frame.guard = clampf(t-ALERT,0.,.18)-clampf(t-safe,0.,.18)
	mother.pose(frame)
	mother.trail.show()
	mother.trail.sample(t+1.2,0.,0.,0.,frame.loading)
	mother.spill.hide()
	status = "接近母体"
	if not loaded:
		# Only one free slot. The second rat stays outside even while the
		# first one is still rolling toward the reservation.
		var first := rats[0]
		first.show()
		first.rotation.y = PI*.5
		var edge := (float(mother.rules.collision_radius)+float(mother.rat.collision_radius))*CELL
		var contact := Vector3(-edge,FLOOR,0.)
		var approach := maxf(0.,DOCK-t)*_speed
		if t<DOCK:
			first.position = contact+Vector3.LEFT*approach
			first.play_state("approach",t,-approach/_size,true)
		else:
			var u := smoothstep(0.,duration,frame.loading)
			var pocket := mother.flank.position+Vector3.RIGHT*.33
			pocket.y -= Rat.RADIUS*_size
			first.position = contact.lerp(pocket,u)
			first.play_state("load",frame.loading,0.,false,duration)
			first.shade.position.y -= (first.position.y-FLOOR)/_size
			status = "侧囊装填   %.1f s"%duration
	else:
		status = "满仓待命"
	_watch(t,safe)

	var close := smoothstep(.07,DOCK,t)
	var pan := smoothstep(DOCK+duration,ALERT+.86,t)
	focus = Vector3(-1.51+.98*close+.72*pan,.58,.11+.78*pan)
	height = 3.45-.84*close+.27*pan
	bearing = -.73-.21*close+.19*pan

func _watch(t: float, safe: float) -> void:
	var guard := rats[1]
	guard.show()
	var gap := float(_supply.standby_distance)*CELL
	var wait := Vector3(-.57,0.,.82).normalized()*gap
	# The charge covers two turns and the return one. Stop on the same
	# underside of the carapace used by the final guard and curl poses.
	var lap := TAU*Rat.RADIUS*_size
	var heading := wait.normalized().rotated(Vector3.UP,acos(clampf((2.*gap-3.*lap)/(4.*gap),-1.,1.)))
	var run := QUIET-2.*lap/_speed
	var distance := clampf(t-run,0.,QUIET-run)*_speed
	var front := wait+heading*distance
	var back := clampf(t-safe-.14,0.,(front.length()-gap)/_speed)*_speed
	var start := atan2(heading.x,heading.z)
	var turn := atan2(-front.x,-front.z)
	guard.position = front-front.normalized()*back+Vector3.UP*FLOOR
	guard.rotation.y = lerp_angle(-.46,start,smoothstep(ALERT,run,t))
	if t<ALERT:
		guard.play_state("standby",t*2.6/ALERT,0.,false,0.,1)
		return
	if t<safe:
		guard.play_state("guard",.9*(t-ALERT)/(run-ALERT),distance/_size,t>=run and t<QUIET,0.,1)
		status = "转身护卫" if t<QUIET else "警戒   %.1f s"%(safe-t)
		return
	var stop := safe+.14+(front.length()-gap)/_speed
	guard.rotation.y = lerp_angle(start,turn,smoothstep(safe,safe+.14,t))
	guard.rotation.y = lerp_angle(guard.rotation.y,-.46,smoothstep(stop,stop+.35,t))
	if t<safe+.14: guard.play_state("roll",0.)
	elif t<stop: guard.play_state("standby",t-safe-.14,back/_size,true,0.,1)
	elif t<stop+.31: guard.sample("curl",.47*(1.-smoothstep(stop,stop+.31,t)))
	else: guard.play_state("standby",t-stop-.31)
	status = "解除警戒" if t<stop else "满仓待命"

func _release(t: float, count: int) -> void:
	# No shot precedes this death. The entire starting magazine survives.
	var frame := mother.state
	frame.clock = minf(t,FATAL)
	frame.death = t-FATAL
	frame.ammo = count if t<FATAL else 0
	mother.pose(frame)
	var age := t-OPEN
	var radius := float(mother.rules.skills.sludge_trail.death_radius)*CELL
	mother.spill.sample(age,radius)
	mother.trail.visible = age<.4
	mother.trail.sample(frame.clock+1.2,0.,0.,0.,-1.)
	status = "弹仓待命" if t<FATAL else "母体阵亡"
	if age>=0.:
		for i in count: _eject(i,count,age,radius)
		status = "爆鼠脱出   × %d"%count if age<.75 else "独立冲锋"
	var expand := smoothstep(.61,2.,age)
	focus = Vector3(0.,.71-.62*smoothstep(.19,1.04,age),0.)
	height = 3.1+.74*smoothstep(FATAL,OPEN+.40,t)+2.20*expand
	bearing = -.57

func _eject(i: int, count: int, age: float, pool: float) -> void:
	var rat := rats[i]
	rat.show()
	var angle := .185+TAU*i/count
	var direction := Vector3(sin(angle),0.,cos(angle))
	rat.rotation.y = angle
	# Example clear landing slots beyond the broken shell. Each rat
	# spins through a different arc, then rolls faster on its own mud.
	var flight := .45+.03*((i*3)%4)
	var landing := CELL*(1.81+.21*(i%2))
	var run := maxf(0.,age-flight-.24)
	var mud_time := maxf(0.,pool-landing)/_fast
	var distance := _fast*minf(run,mud_time)+_speed*maxf(0.,run-mud_time)
	var u := minf(1.,age/flight)
	rat.position = direction*(lerpf(.23,landing,u)+distance)+Vector3.UP*(FLOOR+.68*(1.-u))
	if age<flight+.24:
		rat.play_state("release",age,0.,false,flight,i)
		rat.shade.position.y -= (rat.position.y-FLOOR)/_size
	else:
		rat.play_state("roll",run,distance/_size,true,0.,i)
