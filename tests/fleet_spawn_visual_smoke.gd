extends SceneTree
## Hand-authored display poses only. This scene does not load the battle simulator.
const Layer = preload("res://scripts/visuals/fleet_spawn_layer.gd")

class Picture:
	var sim := {"rules":{"tick_rate":20},"tick":0,"by_id":{},"projectiles":[],
			"catalog":JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")).units}
	var area := Rect2(0,0,32,32)
	var hidden := false
	func _camera_rect() -> Rect2: return area
	func _hidden_team(team: int) -> bool: return hidden and team == 1
	func _unit_visible(unit: Dictionary) -> bool: return not _hidden_team(unit.team)
	func pixels(d: float) -> float: return 20.*d
	func point(p: Vector2) -> Vector2: return p*20.

var view := Picture.new()
var layer := Layer.new()
var problems := 0
var before := {}

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: ",message)
		problems += 1


func _unit(id: int, kind: String, pos: Vector2, owner := 0) -> void:
	view.sim.by_id[id] = {"id":id,"kind":kind,"team":0,"pos":pos,"prev":pos,"born":10,"owner_id":owner}


func _frame(tick: int, events := [], alpha := 1.) -> void:
	view.sim.tick = tick
	var units: Array = view.sim.by_id.values()
	var copy := units.duplicate(true)
	var original: Array = events.duplicate(true)
	layer.observe(events,before,view)
	layer.sync(units,view,view,.05,alpha)
	_check(original == events and copy == units,"Animation may not edit input snapshots")
	before = view.sim.by_id.duplicate(true)


func _attack(id: int, mode: String, target: int, strike: int, time: float) -> Dictionary:
	var source: int = 3 if mode == "locust_spit" else 1
	var unit: Dictionary = view.sim.by_id[source]
	return {"type":"attack","time":time,"projectile_id":id,"mode":mode,"kind":unit.kind,
			"projectile":mode!="purifier_beams","source_id":source,"target_id":target,
			"strike":strike,"team":0,"from":unit.pos,"to":unit.pos+Vector2(5.,target*.1)}


func _initialize() -> void:
	call_deferred("_poses")


func _poses() -> void:
	layer.scene = Node3D.new()
	root.add_child(layer.scene)
	# Deliberately submit the younger actors first. Keep the launch symmetric.
	_unit(3,"locust",Vector2(9.2,10),2)
	_unit(4,"locust",Vector2(10.8,10),2)
	_unit(2,"tunneler",Vector2(10,10))
	view.sim.by_id[2].prev.y -= .1
	_unit(1,"mothership",Vector2(7,6))
	_frame(10)
	var left: Dictionary = layer.entries[3]
	var right: Dictionary = layer.entries[4]
	var ship: Dictionary = layer.entries[1]
	_check(ship.field.visible and is_equal_approx(ship.field.scale.x,6.5),"Cloak follows configured radius")
	_check(left.side == -right.side and not left.actor.visible and not right.actor.visible,"Both locusts stowed")
	_frame(13,[],.99)
	_check(not left.actor.visible,"No pop before the release frame")
	_frame(14,[],.5)
	_check(left.actor.visible and not right.actor.visible,"Different dorsal vent release frames")
	_frame(17)
	_check(left.actor.position.y > .64 and right.actor.position.y > .64,"Both locusts jump above the shell")
	_check(left.actor.position.x < 10. and right.actor.position.x > 10.,"Independent paths")
	_frame(22)
	_check(left.actor.position.is_equal_approx(Vector3(9.2,0.,10.)),"Landing matches game position")
	_check(right.actor.transform.basis.is_equal_approx(Basis.IDENTITY),"Landing restores upright scale")
	var salvo := _attack(9,"purifier_salvo",7,5,1.13)
	var spit := _attack(10,"locust_spit",8,0,1.14)
	var events := [salvo,spit]
	view.sim.projectiles = [{"id":9,"kind":"mothership","impact_time":1.36,"goal":salvo.to}]
	for target in range(10,14):
		events.append(_attack(target+1,"purifier_beams",target,0,1.13))
		events.append({"type":"attack_hit","source_id":1,"id":target,"strike":0,"mode":"purifier_beams","time":1.13})
	_frame(23,events)
	_check(ship.index==5 and ship.fire==ship.beam and layer.shots.size()==6,"All four rays, salvo and spit coexist")
	_check(layer.owns_effect(salvo) and layer.owns_projectile(view.sim.projectiles[0]),"No duplicate fallback")
	_check(layer._fx.multimesh.visible_instance_count >= 44,"Dual weapon output")
	_frame(24,[{"type":"point_defense_intercept","projectile_id":9}])
	_check(not layer.shots.has(9),"Intercept retires the gold bolt")
	view.sim.by_id.erase(3)
	view.sim.by_id.erase(4)
	_frame(28,[{"type":"expired","id":3},{"type":"death","id":4,"pos":right.pos}])
	_check(left.expired and not right.expired and not layer.has_model(3),"Wilt and shatter are separate poses")
	_check(layer.shots.is_empty(),"No phantom contact on a lost target")
	_unit(5,"locust",Vector2(10,10),2)
	_frame(47)
	_check(not layer.entries.has(3) and not layer.entries.has(4),"Both corpses released")
	view.area.position = Vector2(55,55)
	_frame(48)
	_check(not layer.active(),"Camera culling")
	view.area.position = Vector2.ZERO
	_frame(49)
	_check(layer.entries[5].actor.visible and layer.entries[2].summon == -INF,"No hatch replay on re-entry")
	view.hidden = true
	view.sim.by_id[1].team = 1
	_frame(50)
	_check(not layer.has_model(1),"Hidden ship and field culled")
	view.sim.by_id.erase(1)
	_unit(3,"locust",Vector2(9.2,10),2)
	view.sim.by_id[3].born = 51
	_frame(51)
	var close := _attack(41,"locust_spit",8,0,2.64)
	close.to = close.from + Vector2(.88,0.)
	_frame(53,[close])
	_check(layer.entries[3].actor.visible and layer.shots[41].origin.y > .5,"First spit leaves the opening vent")
	_frame(55)
	_check(layer.entries[3].actor.position.y > .5,"An early attack does not cancel the jump")
	layer.reset()
	_check(not layer.active(),"Empty on reset")
	await process_frame
	print("Fleet and host visual checks: ",problems," problems")
	quit(0 if problems==0 else 1)
