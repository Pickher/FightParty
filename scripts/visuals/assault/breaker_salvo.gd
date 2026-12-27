extends Node3D
## A single bank's exhaust in the vehicle's firing frame. The missile path
## terminates at the target, with no impact actor, light or damage event.
const Pod := preload("res://scripts/visuals/assault/breaker_pod.gd")
const Light := preload("res://scripts/visuals/ground_trails.gd")
const MAX_CLOUDS := 196
const TAIL := .36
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
		mat.set_shader_parameter("noise_map",ImageTexture.create_from_image(image))
		_plume = QuadMesh.new()
		_plume.size = Vector2(2.,2.)
		_plume.material = mat
	_batch(missiles,_rocket,shots,false)
	_batch(smoke,_plume,MAX_CLOUDS,true)
	add_child(fire)
	fire.setup(shots*5+12)
	_nozzle.light_color = Color("ff9844")
	_nozzle.omni_range = 1.44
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
	batch.custom_aabb = AABB(Vector3(-24.,-4.,-4.),Vector3(48.,14.,32.))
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
func _wake(origin: Vector3, goal: Vector3, t: float, length: float) -> void:
	var samples := clampi(ceili(length/.113),6,MAX_CLOUDS/2)
	for i in samples:
		var u := (i+.5)/samples
		var s := length*u
		var since := t-interval-flight(s+.33)
		if since<0.: break
		var fade := maxf(0.,since-(shots-1)*interval)
		if fade>=TAIL: continue
		var age := fade/TAIL
		var phase := fposmod(since,interval)/interval
		var seed := i*2.39996
		var swirl := s*3.1-t*6.05
		var p := origin.lerp(goal,u)
		var flow := .68*age*age+.028*(1.+sin(seed))
		p.x += (.024+.23*age)*sin(swirl)+flow*.23
		p.y += (.029+.14*age)*cos(swirl*.87)+flow
		var growth := smoothstep(.0,2.1,s)
		var width := (.148+.048*growth+.019*sin(seed)+.029*phase)*(1.+2.45*age)
		var opacity := (1.-smoothstep(.01,1.,age))*smoothstep(0.,.24,length-s)
		_cloud(p,width,seed,age,(1.-phase)*maxf(0.,1.-s),opacity*.8)
		var offset := Vector3(sin(seed),cos(seed*1.3),0.)*width*.54
		_cloud(p+offset,width*1.12,seed+.91,age,.0,opacity*.37)

func _launch(at: Vector3, direction: Vector3, t: float) -> void:
	var energy := 1.-smoothstep(.002,.058,t)
	fire.glow(at+direction*.103,Vector3.ONE*.38,Color(1.,.37,.055,.87*energy))
	fire.streak(at,at+direction*(.53+energy*.31),.144,Color(1.,.61,.19,energy))
	fire.streak(at,at+direction*.46,.088,Color(1.,.96,.74,energy))
	if energy>pulse:
		pulse = energy
		_nozzle.position = at+direction*.27

func _round(start: Vector3,goal: Vector3,t: float) -> void:
	var dir := start.direction_to(goal)
	if t<.058: _launch(start,dir,t)
	var tip := _distance(t)
	if tip>=start.distance_to(goal): return
	var pos := start+dir*(tip-.309)
	var frame := Basis(Quaternion(Vector3.BACK,dir))
	missiles.set_instance_transform(flying,Transform3D(frame,pos))
	flying+=1
	if tip<.56: return
	var jet := pos-dir*.27
	fire.glow(jet,Vector3.ONE*.22,Color(1.,.47,.08,.94))
	fire.streak(jet,jet-dir*minf(tip-.54,.65),.119,Color(1.,.36,.014,.97))
	fire.streak(jet,jet-dir*minf(tip-.54,.415),.062,Color(1.,.9,.58,1.))

func sample(pod: Pod, frame: Transform3D, goal: Vector3, t: float) -> void:
	pod.sample(t,interval,shots,reload_time)
	count = 0
	flying = 0
	pulse = 0.
	fire.begin()
	if t>=interval and goal.is_finite():
		var origin := frame*Vector3(0.,0.,.14)
		var dist := origin.distance_to(goal)
		var elapsed := flight(dist)
		if t<=shots*interval+elapsed+TAIL:
			_wake(origin,goal,t,dist)
			for j in range(maxi(0,floori((t-elapsed-.012)/interval)),pod.rounds):
				var age := maxf(0.,t-(j+1)*interval)
				_round(frame*pod.bore(j),goal,age)
	fire.finish()
	missiles.visible_instance_count = flying
	smoke.visible_instance_count = count
	_nozzle.visible = pulse>.005
	_nozzle.light_energy = pulse*1.32
