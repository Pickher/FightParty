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
	for i in 90:
		a.advance(1./60.,PI*.5,1./60.)
	_check(absf(a.heading-PI*.5)<0.01,"Bank and recover toward the new heading")
	var port := a.launch_pose(0)
	a.advance(0,PI,0.2)
	_check(port.is_equal_approx(a.launch_pose(0)),"Pause")
	a.prepare(0,.14)
	a.prepare(1,.29)
	a.advance(.1,a.heading,0.)
	_check(a._clutches[0].visible and not a._clutches[1].visible,"Left clutch opens first")
	var goal := Vector3(0,0,6)
	var shots: Array[Flight] = []
	for side in 2:
		a.advance(.05 if side==0 else .15,a.heading,0.)
		a.fire_at("broodling_strike",Vector2(0,2.4),0.0,side)
		var start := a.launch_pose(side)
		start.origin *= Actor.DIAMETER
		var shot := Flight.new()
		root.add_child(shot)
		shot.launch(start,goal,0.30,side)
		_check(shot.larva.position.is_equal_approx(start.origin),"Clutch to flight continuity")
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
	a.advance(Actor.FALL_TIME-age+.06,0,0)
	_check(a._crash.visible and a.visible, "Ichor at ground contact")
	a.advance(1.5,0,0)
	_check(a.is_finished() and not a.visible and b.visible,"Fragments disappear independently")
	print("Brood lord art failures: ",failures)
	quit(1 if failures else 0)
