extends "res://tests/cyclone_banshee_visual_smoke.gd"
## Synthetic poses and events in the shared viewport. No battle simulation.
const KIND := "expedition_demolisher"
const DATA := "res://data/forces/远征军/爆破手/unit.json"

class Recovery extends Snapshot:
	var assimilation := {"corpses":{}}

class CameraGame extends Game:
	var area := Rect2(0,0,40,24)
	func _camera_rect() -> Rect2: return area

func _return_to(time: float) -> void:
	var area: Rect2 = game._camera_rect()
	game.area = Rect2(100,100,40,24)
	_sample(time)
	_expect(not host.demolishers.active(),"Camera retained offscreen models or effects")
	game.area = area
	_sample(time)

func _trooper(team := 0) -> Dictionary:
	var soldier := _unit(7,KIND,team,Vector2(6.,9.))
	soldier.merge({"attack_phase":"idle","attack_emitted":false,"attack_rate":1.,
			"attack_target_id":0,"locked_target_id":0})
	_roster([soldier])
	return soldier

func _motion() -> void:
	var soldier := _trooper()
	soldier.prev -= Vector2(.085,.067)
	var saved := soldier.duplicate(true)
	_sample(1.025)
	var layer = host.demolishers
	_expect(host.has_model(7) and host._has_actors(),"Missing demolisher in shared viewport")
	if not layer.has_model(7): return
	var actor = layer.entries[7]
	_expect(actor.get_viewport()==host.viewport,"Wrong viewport")
	var port: Vector3 = actor.transform*actor.muzzle(1)
	_return_to(1.025)
	actor = layer.entries[7]
	_expect(port.is_equal_approx(actor.transform*actor.muzzle(1)),"Stride jumped after camera return")
	_expect(soldier==saved,"Presentation modified soldier")
	_clear()

func _turn() -> void:
	var soldier := _trooper()
	_sample(1.40)
	soldier.prev = soldier.pos
	soldier.pos += Vector2(0.,.1)
	_sample(1.525)
	var layer = host.demolishers
	var actor = layer.entries[7]
	var midway: Transform3D = actor.transform
	var muzzle: Vector3 = midway*actor.muzzle(-1)
	_expect(midway.basis.x.x>0. and midway.basis.x.z>0.,"Turn snapped to cardinal direction")
	_return_to(1.525)
	actor = layer.entries[7]
	_expect(muzzle.is_equal_approx(actor.transform*actor.muzzle(-1)),"Turn changed during camera cut")
	_sample(1.71)
	var facing: Basis = layer.entries[7].transform.basis
	_expect(absf(facing.x.x)<.0001,"Turn failed to reach travel direction")
	var before: Dictionary = host.before_tick()
	_roster([])
	host.events([{"type":"death","id":7,"team":0,"pos":soldier.pos}],before)
	_return_to(1.85)
	_expect(facing.is_equal_approx(layer.entries[7].transform.basis),"Fall discarded facing")
	_clear()

func _shoot() -> void:
	var soldier := _trooper()
	var victim := _unit(9,"test_heavy",1,Vector2(9.,13.))
	game.sim.by_id[9] = victim
	soldier.attack_phase = "firing"
	soldier.attack_target_id = 9
	soldier.attack_phase_left = .05
	soldier.stim_until_tick = 341
	soldier.attack_rate = 1.5
	_sample(2.01)
	var layer = host.demolishers
	_expect(layer._rounds.is_empty(),"Windup fired a grenade")
	var arm: Vector3 = layer.entries[7].muzzle(1)
	_return_to(2.01)
	_expect(arm.is_equal_approx(layer.entries[7].muzzle(1)),"Overloaded windup jumped after camera cut")
	soldier.attack_phase = "idle"
	soldier.attack_emitted = true
	soldier.locked_target_id = 9
	var shot := _shot(soldier,victim,0,0,2.125)
	var saved: Dictionary = shot.native.duplicate(true)
	game.sim.projectiles.append(shot.native)
	host.events([shot.event,shot.event],host.before_tick())
	_sample(2.125)
	var id: int = shot.native.id
	_expect(layer.owns_projectile(shot.native) and layer._rounds.size()==1,"Repeated release duplicated or lost the projectile")
	var fx = layer._effects[id]
	var actor = layer.entries[7]
	var start: Vector3 = fx.transform*fx._shell.position
	_expect(fx.shell_visible and start.distance_to(actor.transform*actor.muzzle(1))<1.1,"Right shot missed muzzle")
	_expect(is_equal_approx(layer._motion[7].rate,1.5) and shot.native==saved,"Overload changed flight data or used wrong recoil rate")
	shot.native.goal += Vector2(-.54,.26)
	_sample(2.25)
	var mid: Vector3 = fx._shell.position
	_return_to(2.25)
	fx = layer._effects[id]
	_expect(mid.is_equal_approx(fx._shell.position),"Flight jumped on camera return")
	# At half flight only altitude can shift the projected shell up. Its
	# horizontal coordinate must still bisect the muzzle and moving target.
	var center: Vector3 = fx.transform*mid
	_expect(absf(2.*center.x-start.x-view.point(shot.native.goal).x)<.01,"Grenade missed tracked target")
	_expect(start.is_equal_approx(layer._effects[id].transform*layer._rounds[id].start),"Moving target dragged muzzle")
	game.sim.projectiles.clear()
	victim.slow_until_tick = game.sim.tick+41
	var hit := {"type":"attack_hit","kind":KIND,"team":0,"mode":shot.event.mode,
			"id":9,"source_id":7,"time":shot.native.impact_time,"strike":0,"amount":20}
	host.events([hit],host.before_tick())
	_return_to(shot.native.impact_time+.03)
	_expect(layer._effects[id].burst_visible and layer._rounds[id].slow,"Missing concussive hit on slowed unit")
	_expect(layer._rounds[id].goal==shot.native.goal,"Impact lost the tracked position")

	_sample(3.25)
	shot = _shot(soldier,victim,0,0,3.25)
	game.sim.projectiles.append(shot.native)
	var before: Dictionary = host.before_tick()
	host.events([shot.event],before)
	_sample(3.25)
	id = shot.native.id
	fx = layer._effects[id]
	actor = layer.entries[7]
	start = fx.transform*fx._shell.position
	_expect(layer._rounds[id].side==-1 and start.distance_to(actor.transform*actor.muzzle(-1))<1.1,"Second shot missed left muzzle")
	_roster([])
	host.events([{"type":"death","id":7,"team":0,"pos":soldier.pos,"death_style":"burn"}],before)
	_return_to(3.32)
	_expect(not host.has_model(7) and not layer._fallen[7].corrode and layer.entries.has(7),"Fire did not use rupture")
	_expect(layer._effects[id].shell_visible,"Killing shooter cancelled the grenade")
	game.sim.projectiles.clear()
	_sample(shot.native.impact_time+.01)
	_expect(layer._effects.is_empty(),"Lost target produced an unconfirmed hit")
	_sample(6.6)
	_expect(not layer.active() and layer._fallen.is_empty(),"Body did not expire")
	_clear()

func _hidden() -> void:
	var soldier := _trooper(1)
	game.fog = true
	_sample(8.)
	var shot := _shot(soldier,_unit(9,"test_heavy",0,Vector2(10.,8.)),0,0,8.)
	game.sim.projectiles.append(shot.native)
	host.events([shot.event],host.before_tick())
	_sample(8.02)
	var layer = host.demolishers
	_expect(not layer.active() and not layer.owns_projectile(shot.native),"Leaked unrevealed unit or replaced anonymous shot")
	soldier.cloaked = true
	game.fog = false
	_sample(8.04)
	_expect(not layer.active(),"Cloaked trooper visible before detection")
	game.sim.detected = true
	_sample(8.04)
	_expect(host.has_model(7) and layer.owns_projectile(shot.native),"Detected unit did not regain model and shot")
	host.events([{"type":"point_defense_intercept","projectile_id":shot.native.id,"projectile_kind":KIND}],host.before_tick())
	_sample(8.08)
	_expect(layer._rounds.is_empty() and layer._effects.is_empty(),"Intercepted grenade remained")
	_clear()
	_expect(not layer.active() and layer._motion.is_empty(),"Reset retained poses")

func _casualty(style: String, on_sludge: bool) -> void:
	var soldier := _trooper()
	game.sim.assimilation.corpses.clear()
	_sample(10.)
	var before: Dictionary = host.before_tick()
	var event := {"type":"death","id":7,"team":0,"pos":soldier.pos}
	if style: event.death_style = style
	if on_sludge:
		game.sim.assimilation.corpses[7] = {"id":7,"kind":KIND,"pos":soldier.pos,"carrier_id":0}
		event.merge({"kind":KIND,"biological":true,"tick":game.sim.tick,"sludge_team":1})
	_roster([])
	host.events([event],before)
	_sample(10.73)

func _deaths() -> void:
	var layer = host.demolishers
	_casualty("",false)
	var blast: Transform3D = layer.entries[7].pose.chest
	_clear()
	_casualty("burn",true)
	_expect(blast.is_equal_approx(layer.entries[7].pose.chest),"Fire and impact used different falls")
	_sample(13.3)
	var roster: Dictionary = game.sim.assimilation.corpses
	_expect(layer.entries.has(7),"Recoverable blast body lost")
	roster[7].remaining_ticks = 40
	_sample(13.35)
	_expect(not layer.active(),"Pickup left a second body")
	roster[7].erase("remaining_ticks")
	roster[7].pos = Vector2(10.,6.)
	_sample(13.4)
	_expect(layer.entries.has(7) and layer._fallen[7].pos==roster[7].pos,"Drop did not move wreck")
	roster.clear()
	_sample(13.45)
	_expect(layer._fallen.is_empty() and not layer.active(),"Collected or expired wreck remained visible")
	_clear()
	_casualty("corrode",false)
	_expect(not blast.is_equal_approx(layer.entries[7].pose.chest),"Acid reused explosion")
	_sample(12.8)
	_expect(layer.take_corroded(7).is_empty(),"Acid away from sludge became convertible")
	_sample(13.3)
	_expect(layer._fallen.is_empty() and not layer.active(),"Ineligible acid corpse did not expire")
	_clear()
	_casualty("corrode",true)
	_sample(12.59)
	_expect(layer.take_corroded(7).is_empty(),"Early handoff during corrosion")
	_sample(12.6)
	var settled: Transform3D = layer.entries[7].pose.chest
	_sample(25.)
	_expect(layer.entries.has(7) and not layer.has_model(7),"Lost held corpse or counted it as living")
	_return_to(25.)
	_expect(settled.is_equal_approx(layer.entries[7].pose.chest),"Offscreen corpse missed settled pose")
	_expect(layer.take_corroded(8).is_empty(),"Wrong body transferred")
	var body: Dictionary = layer.take_corroded(7)
	_expect(body.get("id")==7 and body.pos==Vector2(6.,9.) and body.heading==0. and body.sludge_team==1,
			"Missing conversion location or team")
	_expect(layer.take_corroded(7).is_empty() and not layer.active(),"Handoff did not consume body once")
	_clear()
	_casualty("corrode",true)
	var area: Rect2 = game.area
	game.area = Rect2(100,100,40,24)
	_sample(12.7)
	_expect(not layer.active() and not layer.take_corroded(7).is_empty(),"Offscreen handoff required a model")
	game.area = area
	_clear()
	_casualty("corrode",true)
	_sample(14.)
	_clear()
	_expect(layer._fallen.is_empty() and not layer.active(),"Reset retained a held corpse")

func _run() -> void:
	game = CameraGame.new()
	game.sim = Recovery.new()
	game.paused = true
	game.sim.catalog = {KIND:JSON.parse_string(FileAccess.get_file_as_string(DATA))}
	host.game = game
	root.add_child(host)
	_motion()
	if failures.is_empty():
		_turn()
		_shoot()
		_hidden()
		_deaths()
	host.free()
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("PASS demolisher stride, alternating launch, overload, visibility, rupture, acid and handoff")
	quit(int(not failures.is_empty()))
