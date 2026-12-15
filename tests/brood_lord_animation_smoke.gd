extends SceneTree
## Art only. Supply poses, explicit strikes and sample times without a match.
const Actor = preload("res://scripts/visuals/brood_lord_actor.gd")
const Flight = preload("res://scripts/visuals/brood_lord_flight.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",message)

func _check_pair(actor: Actor) -> void:
	var front := Vector3(cos(actor.heading),0,sin(actor.heading))
	_check(actor.reserve_count()==2 and actor._clutches.size()==2,"Exactly two ready broodlings")
	for larva in actor._clutches:
		_check(larva.visible and larva.position.dot(front)<-0.2,"Ready broodling stays behind the body")

func _reload(actor: Actor) -> void:
	var spared := actor._clutches[1]
	actor.prepare(0,.15)
	actor.prepare(1,.30)
	_check(actor.reserve_count()==2,"Anticipation consumes nothing")
	actor.advance(.15,actor.heading,0)
	_check(actor.fire_at("broodling_strike",Vector2.LEFT,0,0),"Single release")
	actor.cancel_preparation()
	_check(actor.reserve_count()==1 and spared.visible,"Cancelled second release keeps its reserve")
	actor.advance(.70,actor.heading,0)
	var hatch := actor._clutches[0]
	var pose := hatch.transform
	actor.advance(0,actor.heading,0)
	_check(hatch.visible and pose.is_equal_approx(hatch.transform) and actor.reserve_count()==1,"Pause mid-hatch")
	_check(not actor.fire_at("broodling_strike",Vector2.LEFT,0,0),"Cannot release an immature broodling")
	actor.advance(Actor.RELOAD_TIME-.70+.01,actor.heading,0)
	_check(actor._clutches[1]==spared and hatch.position.distance_to(pose.origin)>.1,"Only the spent side refills")
	_check_pair(actor)
	actor.fire_at("broodling_strike",Vector2.LEFT,0,0)
	actor.advance(.15,actor.heading,0)
	actor.fire_at("broodling_strike",Vector2.LEFT,0,1)
	_check(actor.reserve_count()==0,"Both reserves spent")
	actor.advance(Actor.RELOAD_TIME-.08,actor.heading,0)
	_check(actor.reserve_count()==1,"Refills preserve the interval between launches")
	actor.advance(.10,actor.heading,0)
	_check_pair(actor)
	for i in 120:
		actor.advance(1./30.,actor.heading,0)
	_check_pair(actor)

func _check_from_empty(model: PackedScene) -> void:
	var parent := Actor.new()
	root.add_child(parent)
	_check(parent.setup(model,AABB(),0,3,false),"Start with empty reserves")
	_check(parent.reserve_count()==0,"No ammunition before hatching")
	parent.advance(Actor.RELOAD_TIME-.08,0,0)
	_check(parent.reserve_count()==1,"First reserve ready before second")
	parent.advance(.09,0,0)
	_check_pair(parent)
	parent.free()

func _check_handoff(shot: Flight, goal: Vector3) -> void:
	shot.invalidate()
	var feet := goal + Vector3.RIGHT*.9
	shot.larva.ground_pose(feet,0,.9,.15,INF,1.0)
	var bite := shot.larva.transform
	shot.sample(.92,goal+Vector3.FORWARD,false)
	_check(shot.visible and shot.landed and shot.larva.position.x>feet.x,"A landed broodling can pursue and bite after target loss")
	_check(shot.larva.transform.is_equal_approx(bite),"Flight cannot pull the ground unit back")
	shot.larva.ground_pose(feet,0,.9,INF,.045,.5)
	_check(shot.larva.position.x<feet.x,"Recoil on a return hit")
	shot.larva.ground_pose(feet,0,.9,INF,INF,0)
	_check(not shot.larva.visible,"Hide when the summon expires")

func _check_lost_target(goal: Vector3) -> void:
	var lost := Flight.new()
	root.add_child(lost)
	var start := Transform3D(Basis.IDENTITY,Vector3(0,1.5,0))
	lost.launch(start,goal,.30,0)
	lost.sample(.14,goal,false)
	_check(lost.visible and not lost.landed,"Projectile still airborne")
	lost.invalidate()
	lost.sample(.32,goal,true)
	_check(not lost.visible and not lost.splash.visible and not lost.landed,"A lost target cancels the flight even if a late hit arrives")
	lost.launch(start,goal,.30,1)
	lost.sample(.30,goal,true)
	_check(lost.visible and lost.landed,"A reused flight can hit a new target")
	lost.free()

func _run() -> void:
	var model := load(Actor.MODEL_PATH) as PackedScene
	var a := Actor.new()
	var b := Actor.new()
	root.add_child(a)
	root.add_child(b)
	if not a.setup(model,AABB(),0,5) or not b.setup(model,AABB(),PI,11):
		printerr("No brood lord model")
		quit(1)
		return
	_check_from_empty(model)
	var rig := a.rig
	_check(rig.get_bone_count()==28 and rig.surface.mesh==b.rig.surface.mesh, "Shared shell, independent poses")
	_check(rig.shell!=b.rig.shell and rig.surface.skin.get_bind_count()==28,"Independent pulses, shared bind layout")
	var arrays := rig.surface.mesh.surface_get_arrays(0)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var plates: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	_check(indices.size()==7878*3,"Retain every source triangle")
	# ArrayMesh packs each of the four influences independently as UNORM16.
	for i in range(0,weights.size(),4):
		if absf(weights[i]+weights[i+1]+weights[i+2]+weights[i+3]-1.0) > 4.0/65535.0:
			_check(false,"Non-normalized bone weights")
			break
	for i in range(0,indices.size(),3):
		if plates[indices[i]]!=plates[indices[i+1]] or plates[indices[i]]!=plates[indices[i+2]]:
			_check(false,"A triangle spans two fracture pivots")
			break
	var sting := rig.get_bone_global_pose(4)
	var level := a.height
	a.advance(.27,0,0)
	_check(not rig.get_bone_global_pose(4).is_equal_approx(sting) and level!=a.height,"Breathing and articulated tail")
	_check(a.launch_pose(0).origin.z>a.launch_pose(1).origin.z and b.launch_pose(0).origin.z<b.launch_pose(1).origin.z,"Team orientation")
	_check_pair(a)
	_reload(b)
	for i in 90:
		a.advance(1./60.,PI*.5,1./60.)
	_check(absf(a.heading-PI*.5)<0.01,"Bank and recover toward the new heading")
	_check_pair(a)
	var port := a.launch_pose(0)
	a.advance(0,PI,0.2)
	_check(port.is_equal_approx(a.launch_pose(0)),"Pause")
	a.prepare(0,.14)
	a.prepare(1,.29)
	a.advance(.1,a.heading,0.)
	_check_pair(a)
	var goal := Vector3(0,0,6)
	var shots: Array[Flight] = []
	for side in 2:
		a.advance(.05 if side==0 else .15,a.heading,0.)
		var reserved := a._clutches[side]
		var origin := reserved.position
		var shot := Flight.new()
		root.add_child(shot)
		_check(a.fire_at("broodling_strike",Vector2(0,2.4),0.0,side,shot),"Release ready broodling")
		_check(a.reserve_count()==1-side,"Only one reserve spent per strike")
		var start := a.launch_pose(side)
		_check(start.origin.is_equal_approx(origin),"Launch from the last hover position")
		start.origin *= Actor.DIAMETER
		shot.launch(start,goal,0.30,side)
		_check(shot.larva==reserved and shot.larva.position.is_equal_approx(start.origin),"Same broodling enters flight")
		shots.append(shot)
	a.destroy()
	for i in 12:
		a.advance(1./60.,0,0)
	var age := a.wreck_age
	a.destroy()
	a.advance(0,0,0)
	_check(a.wreck_age==age and not a.is_finished(),"Pause and repeated destroy")
	goal.x+=0.32
	shots[0].sample(.3,goal,true)
	shots[1].sample(.3,goal,false)
	_check(shots[0].visible and shots[0].splash.visible and not shots[1].visible, "Hit and miss remain independent after death")
	shots[0].sample(.66,goal,true)
	_check(shots[0].larva.position.is_equal_approx(goal+Vector3.UP*.12),"Land at updated position and unfold")
	_check_handoff(shots[0],goal)
	_check_lost_target(goal)
	a.advance(Actor.FALL_TIME-age+.06,0,0)
	_check(a._crash.visible and a.visible, "Ichor at ground contact")
	a.advance(1.5,0,0)
	_check(a.is_finished() and not a.visible and b.visible,"Fragments disappear independently")
	_check(a.reserve_count()==0,"No new reserves on a fallen brood lord")
	print("Brood lord art failures: ",failures)
	quit(1 if failures else 0)
