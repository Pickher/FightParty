extends SceneTree
## Hand-authored display poses only. This scene does not load the battle simulator.
const Layer = preload("res://scripts/visuals/fleet_spawn_layer.gd")

# The headless renderer does not retain per-instance transforms or colors.
# Record the same inputs that the live renderer receives, before submission.
class ClutchProbe:
	extends "res://scripts/visuals/tunneler_clutch.gd"
	var poses := {}
	var states := {}
	func _shell(at: Vector3, frame: Basis, state: Color) -> void:
		poses[_count] = Transform3D(frame,at)
		states[_count] = state
		super._shell(at,frame,state)


class Picture:
	var sim := {"rules":{"tick_rate":20},"tick":0,"by_id":{},"projectiles":[],"attack_sequences":[],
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


func _adult(entry: Dictionary) -> bool:
	return entry.actor.visible and entry.actor.transform.basis.is_equal_approx(Basis.IDENTITY) \
			and entry.actor._model.scale.is_equal_approx(Vector3.ONE * Layer.Bug.SCALE)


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
	var host: Dictionary = layer.entries[2]
	_check(left.slot != right.slot and layer.inside_egg(3) and layer.inside_egg(4),"Two intact large eggs")
	_check(layer._clutches.size()==1 and host.clutch.sites.size()==6,"One six-sac clutch per spawn")
	var pose: Transform3D = ship.actor._model.transform
	ship.actor.sample(.5,2.8,1.,-1.)
	_check(pose.is_equal_approx(ship.actor._model.transform),"Independent of heading and bank")
	var probe := ClutchProbe.new()
	probe.setup(view.sim.by_id[3].born+host.clutch.owner)
	host.clutch.node.add_sibling(probe)
	host.clutch.node.free()
	host.clutch.node = probe
	_frame(16)
	_check(host.clutch.frozen==63 and host.clutch.node._sacs.visible_instance_count==6,"Detached six sacs")
	var frozen: Array = host.clutch.ports.duplicate()
	view.sim.by_id[2].pos += Vector2(.0,.21)
	_frame(20)
	var landed: Transform3D = probe.poses[0]
	_check(landed.basis.y.normalized().dot(Vector3.UP) > .98,"First sac lands upright")
	_frame(22)
	var falling: Transform3D = probe.poses[0]
	var tilt := falling.basis.y.normalized().dot(Vector3.UP)
	_check(tilt > .35 and tilt < .93,"Tip falls forward between contact and filling")
	_frame(24)
	var prone: Transform3D = probe.poses[0]
	_check(absf(prone.basis.y.y) < .001 and prone.basis.y.length() < .27,"Lying down before fully stretched")
	_check(frozen==host.clutch.ports,"Detached sacs stay on their own path")
	_check(layer.inside_egg(3) and layer.inside_egg(4),"Both large sacs on ground before hatch")
	for i in 2:
		var shell: Transform3D = probe.poses[i]
		_check(shell.origin.y < .36,"Incubation occurs at ground level")
	# Sample on both sides of each burst, with no intervening growth frame.
	for i in 2:
		var tick: float = 10. + Layer.Clutch.HATCH[i]*20.
		var entry: Dictionary = [left,right][i]
		_frame(ceili(tick),[],fposmod(tick,1.)-.001)
		var full: Transform3D = probe.poses[i]
		_check(is_zero_approx(probe.states[i].a),"Closed before hatch")
		_check(full.basis.y.length() > .29 and full.basis.y.length() < .32 and
				absf(full.basis.y.y) < .001 and absf(full.origin.y-full.basis.z.length()) < .001,
				"Grounded membrane spans the adult body length")
		if DisplayServer.get_name() != "headless":
			_check(probe._sacs.get_instance_transform(i).is_equal_approx(full),"Drawn sac matches input pose")
		_check(layer.inside_egg(3+i),"Still hidden immediately before rupture")
		_frame(ceili(tick),[],fposmod(tick,1.)+.001)
		_check(probe.states[i].a < 0.,"Skin ruptures on the first visible frame")
		var forward: Vector3 = entry.actor._model.basis.z.normalized()
		_check(forward.dot(full.basis.y.normalized()) > .999 and
				entry.actor.position.distance_to(full.origin-Vector3.UP*full.origin.y) < .001,
				"First pose matches the fallen egg's axis and center")
		_check(_adult(entry) and is_zero_approx(entry.actor.position.y),"First visible pose is full sized and grounded")
		_check(right.actor.visible == (i==1),"Only the occupants of ruptured sacs appear")
	_check(left.actor.position.x < 10. and right.actor.position.x > 10.,"Hatch on opposite sides")
	_frame(41)
	_check(left.actor.position.is_equal_approx(Vector3(9.2,0.,10.)),"Joins current game position")
	_check(right.actor.transform.basis.is_equal_approx(Basis.IDENTITY),"Upright and full sized")
	_check(not ship.actor._model.transform.is_equal_approx(pose),"Continuous idle spin")
	_check(ship.actor._model.basis.y.normalized().is_equal_approx(Vector3.UP),"No banking")
	view.sim.attack_sequences = [{"kind":"mothership","source_id":1,"serial":1,"next_strike":0,
			"elapsed":.14,"weapon":view.sim.catalog.mothership.attack_modes[0]}]
	_frame(42)
	_check(ship.charge > -.27 and ship.charge < 0.,"Windup reads first actual strike offset")
	view.sim.attack_sequences.clear()
	_frame(43)
	_check(ship.charge == INF,"Cancelled sequence uncharges")
	var salvo := _attack(9,"purifier_salvo",7,5,2.18)
	var spit := _attack(10,"locust_spit",8,0,2.19)
	var events := [salvo,spit]
	view.sim.projectiles = [{"id":9,"kind":"mothership","impact_time":2.41,"goal":salvo.to}]
	for target in range(10,14):
		events.append(_attack(target+1,"purifier_beams",target,0,2.18))
		events.append({"type":"attack_hit","source_id":1,"id":target,"strike":0,"mode":"purifier_beams","time":2.18})
	_frame(44,events)
	_check(ship.index==5 and ship.fire==ship.beam and layer.shots.size()==6,"All four rays, salvo and spit coexist")
	_check(layer.owns_effect(salvo) and layer.owns_projectile(view.sim.projectiles[0]),"No duplicate fallback")
	_check(layer._fx._ribbons.visible_instance_count==9,"Four columns, four contacts and one lance")
	_frame(45,[{"type":"point_defense_intercept","projectile_id":9}])
	_check(not layer.shots.has(9),"Intercept retires the gold bolt")
	view.sim.by_id.erase(3)
	view.sim.by_id.erase(4)
	_frame(49,[{"type":"expired","id":3},{"type":"death","id":4,"pos":right.pos}])
	_check(left.expired and not right.expired and not layer.has_model(3),"Wilt and shatter are separate poses")
	_check(layer.shots.is_empty() and layer._clutches.is_empty(),"No phantom contacts or discarded sacs")
	_unit(5,"locust",Vector2(10,10),2)
	_frame(68)
	_check(not layer.entries.has(3) and not layer.entries.has(4),"Both corpses released")
	view.area.position = Vector2(55,55)
	_frame(69)
	_check(not layer.active(),"Camera culling")
	view.area.position = Vector2.ZERO
	_frame(70)
	_check(layer.entries[5].actor.visible and layer.entries[2].summon == -INF,"No hatch replay on re-entry")
	view.hidden = true
	view.sim.by_id[1].team = 1
	_frame(71)
	_check(not layer.has_model(1),"Hidden ship and field culled")
	view.sim.by_id.erase(1)
	view.sim.by_id[2].burrowed = true
	_frame(81)
	host = layer.entries[2]
	_check(host.digging==1. and host.depth>0. and host.depth<1.,"Foreclaws dig before full cover")
	_frame(96)
	_check(host.depth==1. and host.actor.cyst_port(0).y > .1,"Buried back above ground")
	_unit(3,"locust",Vector2(9.2,10),2)
	_unit(4,"locust",Vector2(10.8,10),2)
	for id in [3,4]:
		view.sim.by_id[id].born = 97
	_frame(97)
	_frame(104)
	_check(host.clutch.frozen==63 and host.clutch.ports[0].y<.5,"Low release while buried")
	_frame(117)
	_check(_adult(layer.entries[3]) and _adult(layer.entries[4]),"Full-sized hatch above the buried shell")
	view.sim.by_id[2].burrowed = false
	_frame(126)
	_check(host.digging == -1.,"Foreclaws lift the host")
	_frame(142)
	_check(host.depth==0. and host.actor.cyst_port(0).y > .55,"Fully surfaced")
	_unit(8,"tunneler",Vector2(17,10))
	_unit(9,"locust",Vector2(17.8,10),8)
	view.sim.by_id[9].born=145
	_frame(145)
	var close := _attack(41,"locust_spit",8,0,7.34)
	close.source_id=9
	close.from=view.sim.by_id[9].pos
	close.to=close.from+Vector2(.88,0.)
	_frame(147,[close])
	_check(_adult(layer.entries[9]) and layer.shots[41].origin.y < .45,"Close spit from an opened ground egg")
	layer.reset()
	_check(not layer.active(),"Empty on reset")
	await process_frame
	print("Fleet and host visual checks: ",problems," problems")
	quit(0 if problems==0 else 1)
