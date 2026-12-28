extends Node3D
## Reversible visual actor in metres. The caller supplies distance, heading
## change and both salvo ages. This rig has no combat clock or targeting.
const Model := preload("res://assets/models/expedition_breaker/expedition_breaker.glb")
const Pod := preload("res://scripts/visuals/assault/breaker_pod.gd")
const Salvo := preload("res://scripts/visuals/assault/breaker_salvo.gd")
const Tracks := preload("res://scripts/visuals/assault/breaker_tracks.gd")
const Wreck := preload("res://scripts/visuals/assault/breaker_wreck.gd")
const DATA := "res://data/forces/远征军/破阵战车/unit.json"
var body := Node3D.new()
var tracks := Tracks.new()
var pods: Array[Pod] = []
var banks: Array[Salvo] = []
var wreck: Wreck
var metres_per_cell: float
var weapon: Dictionary
var reload_seconds: float
var cruise: float
var interval: float
var shots: int

func setup(stats: Dictionary = {}, local_salvos := true) -> void:
	if stats.is_empty():
		stats = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	weapon = stats.attack_modes[0]
	shots = int(weapon.hit_count)
	interval = float(weapon.attack_duration)/shots
	reload_seconds = float(stats.skills.alternating_pods.reload_seconds)
	metres_per_cell = 4./float(stats.size[0])
	cruise = float(stats.speed)*metres_per_cell
	add_child(body)
	body.add_child(Model.instantiate())
	body.add_child(tracks)
	tracks.setup()
	for sign_x in [1.,-1.]:
		var pod := Pod.new()
		body.add_child(pod)
		pod.setup(sign_x)
		pods.append(pod)
		# Battlefield rounds live independently of their launcher.
		if not local_salvos: continue
		var salvo := Salvo.new()
		add_child(salvo)
		salvo.setup(weapon,reload_seconds,metres_per_cell)
		banks.append(salvo)
	sample(0.)

## ages.x = left (+X), ages.y = right (-X). Negative means full and idle.
## goal is local. For a distant camera the caller can draw projectiles
## separately by leaving goal infinite, while the launcher still cycles.
func sample(time: float, distance := 0., speed := 0., turn := 0., ages := Vector2(-1.,-1.),
		goal := Vector3.INF, brake_age := -1., death_age := -1.) -> void:
	var intact := death_age<0.
	body.visible = intact
	for bank in banks: bank.visible = intact
	if not intact:
		if not wreck:
			wreck = Wreck.new()
			add_child(wreck)
			wreck.setup()
		wreck.show()
		wreck.sample(death_age)
		return
	if wreck: wreck.hide()
	tracks.sample(distance,speed,turn,time)
	# The mass settles over the front bogies on braking. During fire keep
	# the hull planted and let the motor impulse act on just the tube face.
	var drive := smoothstep(.1,cruise,absf(speed))
	var settle := 0.
	if brake_age>=0.: settle = .024*sin(brake_age*17.)*exp(-6.3*brake_age)
	var pitch := drive*(.005*sin(3.3*distance)-.006)+settle
	var roll := drive*.0065*sin(4.6*distance+.35)
	body.basis = Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,roll)
	body.position.y = 1.6*absf(pitch)+1.23*absf(roll)
	for i in 2:
		var pod := pods[i]
		var age := ages[i]
		var impulse := 0.
		if age>=interval and age<=shots*interval+.049:
			impulse = 1.-smoothstep(0.,interval,fposmod(age,interval))
		pod.position.z = -.019*impulse
		if banks.is_empty():
			pod.sample(age,interval,shots,reload_seconds)
		else:
			banks[i].sample(pod,body.transform*pod.transform,goal,age)
