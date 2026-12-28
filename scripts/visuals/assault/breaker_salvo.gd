extends Node3D
## One bank in the vehicle's firing frame. The small impact bursts share
## the muzzle and exhaust batch. No per-hit actors, lamps or damage events.
const Pod := preload("res://scripts/visuals/assault/breaker_pod.gd")
const Light := preload("res://scripts/visuals/ground_trails.gd")
const MAX_CLOUDS := 148
const TAIL := .36
const IMPACT_DURATION := .083
const MISSILE_LENGTH := Pod.TIP+Pod.TAIL
static var _plume: QuadMesh
static var _rocket: ArrayMesh
var smoke := MultiMesh.new()
var missiles := MultiMesh.new()
var fire := Light.new()
var interval: float
var shots: int
var speed: float
var accel: float
var max_speed: float
var reload_time: float
var count := 0
var flying := 0
var impacts := 0
var pulse := 0.
var _nozzle := OmniLight3D.new()

func setup(weapon: Dictionary, reload_seconds: float, cell: float) -> void:
	shots = int(weapon.hit_count)
	interval = float(weapon.attack_duration)/shots
	reload_time = reload_seconds
	speed = float(weapon.delivery.speed)*cell
	accel = float(weapon.delivery.acceleration)*cell
	max_speed = float(weapon.delivery.max_speed)*cell
	if not _rocket: _rocket = Pod.make_missile()
	if not _plume:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = .068
		noise.fractal_octaves = 4
		var image := noise.get_image(192,192)
		image.generate_mipmaps()
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://scripts/visuals/assault/breaker_smoke.gdshader")
		mat.render_priority = -1 # Keep the last puff behind the impact flash.
		mat.set_shader_parameter("noise_map",ImageTexture.create_from_image(image))
		_plume = QuadMesh.new()
		_plume.size = Vector2(2.,2.)
		_plume.material = mat
	_batch(missiles,_rocket,shots,false)
	_batch(smoke,_plume,MAX_CLOUDS,true)
	add_child(fire)
	# Allow simultaneous contacts when several projectiles catch up.
	fire.setup(shots*9+6)
	_nozzle.light_color = Color("ff9844")
	_nozzle.omni_range = .93
	_nozzle.omni_attenuation = 1.34
	_nozzle.shadow_enabled = false
	add_child(_nozzle)

func _batch(m: MultiMesh, shape: Mesh, size: int, use_data: bool) -> void:
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_custom_data = use_data
	m.mesh = shape
	m.instance_count = size
	m.visible_instance_count = 0
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = m
	batch.custom_aabb = AABB(Vector3(-24.,-4.,-24.),Vector3(48.,14.,48.))
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)

func flight(distance: float) -> float:
	var limit := (max_speed-speed)/accel
	var t := (sqrt(speed*speed+2.*accel*distance)-speed)/accel
	if t<=limit: return t
	return limit+(distance-(speed+.5*accel*limit)*limit)/max_speed

func _distance(t: float) -> float:
	var ramp := minf(t,(max_speed-speed)/accel)
	return speed*ramp+.5*accel*ramp*ramp+max_speed*(t-ramp)

func _cloud(p: Vector3,r: float, seed: float, age: float, heat: float, weight: float) -> void:
	if count>=MAX_CLOUDS or weight<.002: return
	smoke.set_instance_transform(count,Transform3D(Basis.from_scale(Vector3.ONE*r),p))
	smoke.set_instance_custom_data(count,Color(seed,age,heat,weight))
	count+=1

# Sample the wake by distance along the shared trajectory, not in frame
# time. Every point goes live only after the first motor has passed it.
func _wake(pod: Pod, frame: Transform3D, origin: Vector3, goal: Vector3, t: float, length: float,
		span: float, travel_scale := 1.) -> void:
	var samples := clampi(ceili(length/.092),6,MAX_CLOUDS)
	for i in samples:
		var u := (i+.5)/samples
		var s := length*u
		var since := t-interval-flight((s+MISSILE_LENGTH)*travel_scale)
		if since<0.: break
		var fade := maxf(0.,since-span)
		if fade>=TAIL: continue
		var age := fade/TAIL
		var phase := fposmod(since,interval)/interval
		var seed := i*2.39996
		var swirl := s*3.1-t*6.05
		var p := origin.lerp(goal,u)
		# Trail the active cell at the mouth, then merge into one thin wake.
		if pod and s<2.6:
			var cursor := clampf(since/interval-.6,0.,shots-1.)
			var n := floori(cursor)
			var mouth := pod.bore(n).lerp(pod.bore(mini(n+1,shots-1)),cursor-n)
			p += (frame*mouth-origin)*(1.-smoothstep(0.,minf(length,2.6),s))
		var flow := .52*age*age+.013*(1.+sin(seed))
		p.x += (.015+.18*age)*sin(swirl)+flow*.23
		p.y += (.018+.12*age)*cos(swirl*.87)+flow
		var growth := smoothstep(.0,2.1,s)
		var width := (.092+.035*growth+.009*sin(seed)+.013*phase)*(1.+2.55*age)
		var opacity := (1.-smoothstep(.01,1.,age))*smoothstep(.035,.44,length-s)
		_cloud(p,width,seed,age,(1.-phase)*maxf(0.,1.-s),opacity*.72)

func _launch(at: Vector3, direction: Vector3, t: float) -> void:
	var energy := 1.-smoothstep(.002,.043,t)
	fire.glow(at+direction*.058,Vector3.ONE*.186,Color(1.,.37,.055,.87*energy))
	fire.streak(at,at+direction*(.24+energy*.16),.073,Color(1.,.61,.19,energy))
	fire.streak(at,at+direction*.23,.047,Color(1.,.96,.74,energy))
	if energy>pulse:
		pulse = energy
		_nozzle.position = at+direction*.14

func _impact(goal: Vector3, dir: Vector3, age: float, index: int) -> void:
	impacts += 1
	var u := age/IMPACT_DURATION
	var ember := 1.-smoothstep(.11,.85,u)
	var hot := 1.-smoothstep(.075,.46,u)
	var at := goal-dir*(.045+.03*u)
	var radius := .22+.21*smoothstep(0.,.45,u)
	fire.glow(at,Vector3.ONE*radius,Color(1.,.21,.012,.94*ember))
	fire.glow(at,Vector3.ONE*(.14+.12*u),Color(1.,.91,.68,hot))
	var plane := Basis(Quaternion(Vector3.BACK,dir))
	for k in 4:
		var angle := index*2.39996+k*1.77
		var ray := plane*Vector3(cos(angle),sin(angle),-.67)
		var reach := (.385+.088*cos(angle*3.+k))*(1.-(1.-u)*(1.-u))
		if k<3:
			var size := .096+.057*sin(PI*u)
			fire.glow(at+ray*(.046+.38*reach),Vector3.ONE*size,Color(1.,.4,.034,ember))
		var end := at+ray*reach
		fire.streak(end-ray*(.164-.094*u),end,.04,Color(1.,.71,.18,1.-u*u))

func _round(start: Vector3,goal: Vector3,t: float, index: int, duration := -1., hit := true) -> void:
	var dir := start.direction_to(goal)
	if t<.043: _launch(start,dir,t)
	var tip := _distance(t)
	var distance := start.distance_to(goal)
	if duration<0.: duration = flight(distance)
	if t>=duration:
		var age := t-duration
		if hit and age<IMPACT_DURATION: _impact(goal,dir,age,index)
		return
	tip *= distance/maxf(.00001,_distance(duration))
	var pos := start+dir*(tip-Pod.TIP)
	var frame := Basis(Quaternion(Vector3.BACK,dir))
	missiles.set_instance_transform(flying,Transform3D(frame,pos))
	flying+=1
	if tip<MISSILE_LENGTH: return
	var jet := pos-dir*Pod.TAIL
	fire.glow(jet,Vector3.ONE*.124,Color(1.,.47,.08,.94))
	fire.streak(jet,jet-dir*minf(tip-MISSILE_LENGTH,.39),.066,Color(1.,.36,.014,.97))
	fire.streak(jet,jet-dir*minf(tip-MISSILE_LENGTH,.24),.035,Color(1.,.9,.58,1.))

func _begin() -> void:
	count = 0
	flying = 0
	impacts = 0
	pulse = 0.
	fire.begin()

func sample(pod: Pod, frame: Transform3D, goal: Vector3, t: float) -> void:
	pod.sample(t,interval,shots,reload_time)
	_begin()
	if t>=interval and goal.is_finite():
		var origin := frame*Vector3(0.,0.,.14)
		var dist := origin.distance_to(goal)
		var elapsed := flight(dist)
		if t<=shots*interval+elapsed+TAIL:
			_wake(pod,frame,origin,goal,t,dist,(shots-1)*interval)
			# Include just-landed rounds and allow for the outer cells' offset.
			var first := maxi(0,floori((t-elapsed-IMPACT_DURATION-.012)/interval))
			for j in range(first,pod.rounds):
				var age := maxf(0.,t-(j+1)*interval)
				_round(frame*pod.bore(j),goal,age,j)
	_finish()

## Only confirmed releases are drawn in battle. Native times take priority
## over perspective-corrected distances between the pod and a moving target.
func sample_live(rounds: Array, now: float) -> void:
	_begin()
	var first := INF
	var last: Dictionary = {}
	for shot in rounds:
		if shot.blocked or now<shot.at or now>shot.due+TAIL: continue
		first = minf(first,shot.at)
		last = shot
		_round(shot.start,shot.end_point,now-shot.at,shot.strike,shot.due-shot.at,shot.hit)
	if not last.is_empty():
		var length: float = last.start.distance_to(last.end_point)
		var scale_factor := _distance(last.due-last.at)/maxf(length,.001)
		_wake(null,Transform3D.IDENTITY,last.start,last.end_point,now-first+interval,length,last.at-first,scale_factor)
	_finish()

func _finish() -> void:
	fire.finish()
	missiles.visible_instance_count = flying
	smoke.visible_instance_count = count
	_nozzle.visible = pulse>.005
	_nozzle.light_energy = pulse*1.32
