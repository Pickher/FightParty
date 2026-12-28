extends SceneTree
## Fixed local poses only. No battle scene, simulation, or gameplay clock.
const Breaker := preload("res://scripts/visuals/assault/breaker.gd")
const GOAL := Vector3(.45,.74,11.5)
var tank := Breaker.new()
var failures: Array[String] = []
# Godot's headless rendering server does not retain per-instance transforms.
var inspect_meshes := DisplayServer.get_name()!="headless"

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok and not failures.has(reason): failures.append(reason)

func _lamp(index: int, ready: bool) -> void:
	var pod := tank.pods[index]
	var lamp := pod.lamp.material_override as StandardMaterial3D
	_expect(pod.loaded==ready and lamp!=null,"Wrong readiness")
	if lamp:
		var c := lamp.emission if lamp.emission_enabled else lamp.albedo_color
		_expect(c.g>c.r if ready else c.r>c.g,"Wrong pod lamp color")

func _fire(t: float) -> void:
	# Left starts at 0, right at 1.5. Left repeats at 3.
	tank.sample(t,0.,0.,0.,Vector2(t if t<=3. else t-3.,t-1.5),GOAL)

func _check_impacts(i: int) -> void:
	var pod := tank.pods[i]
	var bank := tank.banks[i]
	var size := bank.missiles.mesh.get_aabb().size
	_expect(size.z>0. and size.z<.36 and maxf(size.x,size.y)<.15,"Oversized missile")
	var columns := {}
	var rows := {}
	var cells := {}
	var frame := pod.transform
	var child_count := bank.get_child_count()
	var hit := 0.
	for j in 20:
		var port := pod.bore(j)
		if inspect_meshes:
			var cap := pod.caps.get_instance_transform(19-j)
			_expect(cap.origin.is_equal_approx(port),"Missile and tube misaligned at cell %d"%j)
		columns[port.x] = true
		rows[port.y] = true
		cells[Vector2(port.x,port.y)] = true
		hit = (j+1)*.05+bank.flight((frame*port).distance_to(GOAL))
		# The previous flash is still fading when its successor arrives.
		var prior := 0 if j==0 else 1
		bank.sample(pod,frame,GOAL,hit-.001)
		_expect(bank.impacts==prior,"Early impact at cell %d"%j)
		bank.sample(pod,frame,GOAL,hit+.001)
		_expect(bank.impacts==prior+1,"Missing impact at cell %d"%j)
		_expect(bank.get_child_count()==child_count,"New effect node on impact")
	_expect(columns.size()==4 and rows.size()==5 and cells.size()==20,"Expected 4 x 5 distinct bores")
	bank.sample(pod,frame,GOAL,hit+.084)
	_expect(bank.impacts==0 and bank.fire.multimesh.visible_instance_count==0,"Last flash did not clear")
	bank.sample(pod,frame,GOAL,hit+.04)
	_expect(bank.impacts==1 and bank.fire.multimesh.visible_instance_count>0,"Last flash lost on rewind")
	bank.sample(pod,frame,Vector3.INF,hit+.04)
	_expect(bank.impacts==0 and bank.flying==0,"Hidden goal still has effects")

func _check_salvos() -> void:
	_fire(-.1)
	_expect(tank.pods[0].position.x>0. and tank.pods[1].position.x<0.,"Reversed pods")
	for i in 2:
		_lamp(i,true)
		_expect(tank.pods[i].open>.99,"Ready cover closed")
	for i in 2:
		var start := 1.5*i
		var pod := tank.pods[i]
		var bank := tank.banks[i]
		_check_impacts(i)
		_fire(start)
		_expect(pod.caps.visible_instance_count==20,"Pod not fully loaded")
		var raised := pod.panels.get_instance_transform(0)
		for n in range(1,21):
			var t := start+n*.05
			_fire(t-.001)
			_expect(pod.rounds==n-1 and pod.open>.99,"Early launch or closed while firing")
			_lamp(i,true)
			_fire(t)
			_expect(pod.rounds==n and bank.pulse>.9 and bank.flying>0,"Missing launch at %.2f"%t)
			_expect(pod.caps.visible_instance_count==20-n,"Incorrect remaining missiles at %.2f"%t)
			_expect(tank.banks[1-i].flying==0,"Other bank fired during salvo")
		_lamp(i,false)
		# Sweep across the gaps between individual rounds, not just muzzle flashes.
		for tick in range(10,101):
			_fire(start+tick*.01)
			_expect(bank.count>4 and bank.smoke.visible_instance_count==bank.count,"Broken exhaust trail")
		_fire(start+1.35)
		_expect(pod.open<.01 and bank.flying==0,"Empty bank still open or firing")
		_expect(pod.caps.visible_instance_count==0 and bank.impacts==0,"Stale missile or impact")
		_lamp(i,false)
		if inspect_meshes:
			_expect(not raised.is_equal_approx(pod.panels.get_instance_transform(0)),"Cover did not move")
		_fire(start+1.75)
		_expect(bank.count==0 and bank.smoke.visible_instance_count==0,"Stale exhaust after firing")
		_lamp(i,false)
		_fire(start+2.99)
		_lamp(i,false)
		_fire(start+3.)
		_lamp(i,true)
		_expect(pod.open>.99,"Not open two seconds after final round")
		_expect(pod.caps.visible_instance_count==20,"Not all cells reloaded")
		if inspect_meshes:
			_expect(raised.is_equal_approx(pod.panels.get_instance_transform(0)),"Panel still down")
	_fire(3.05)
	_expect(tank.pods[0].rounds==1 and tank.banks[0].flying>0,"Left bank failed to restart")
	_lamp(1,false)
	_fire(1.88)
	var smoke := tank.banks[1].count
	var frame := tank.pods[1].transform
	_fire(.7)
	_fire(1.88)
	_expect(tank.banks[1].count==smoke and tank.pods[1].transform.is_equal_approx(frame),"Salvo seek drift")

func _check_motion() -> void:
	tank.sample(0.)
	var standing := tank.body.transform
	var belt := tank.tracks._belts
	tank.sample(.25,1.,4.,.28)
	var moving := tank.body.transform
	var shoe := belt.get_instance_transform(0)
	_expect(not standing.is_equal_approx(moving),"Suspension did not move")
	_expect(tank.tracks._dust.visible_instance_count>0,"No track dust")
	tank.sample(.55,2.2,4.,.55)
	if inspect_meshes: _expect(not shoe.is_equal_approx(belt.get_instance_transform(0)),"Track stationary in motion")
	tank.sample(.25,1.,4.,.28)
	if inspect_meshes: _expect(shoe.is_equal_approx(belt.get_instance_transform(0)),"Track seek drift")
	_expect(moving.is_equal_approx(tank.body.transform),"Suspension seek drift")
	tank.sample(0.)
	_expect(tank.tracks._dust.visible_instance_count==0,"Track dust while stationary")

func _wreck(age: float) -> void:
	tank.sample(age,0.,0.,0.,Vector2(-1.,-1.),GOAL,-1.,age)

func _check_wreck() -> void:
	_fire(.5)
	_wreck(.39)
	_expect(tank.wreck.visible and not tank.body.visible,"Intact body during destruction")
	for bank in tank.banks: _expect(not bank.visible,"Missiles on wreck")
	var frame := tank.wreck.vehicle.transform
	var pieces: Array[Transform3D] = []
	for part in tank.wreck.fracture._debris: pieces.append(part.global_transform)
	_wreck(2.8)
	_expect(not frame.is_equal_approx(tank.wreck.vehicle.transform),"Wreck did not settle")
	_wreck(.39)
	_expect(frame.is_equal_approx(tank.wreck.vehicle.transform),"Wreck seek drift")
	for i in pieces.size():
		_expect(pieces[i].is_equal_approx(tank.wreck.fracture._debris[i].global_transform),"Debris seek drift")
	_fire(-.1)
	_expect(tank.body.visible and not tank.wreck.visible,"Wreck persisted on rewind")

func _check() -> void:
	root.add_child(tank)
	tank.setup()
	_check_salvos()
	_check_motion()
	_check_wreck()
	tank.free()
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS Breaker: 4 x 5 pods, 2 x 20 launches and impacts, reload, smoke, motion, wreck and reverse seeks")
	quit(int(not failures.is_empty()))
