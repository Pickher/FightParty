extends "res://tests/cyclone_banshee_visual_smoke.gd"
## Fixed snapshots in the shared presentation host. No battle or simulation.
const KIND := "expedition_flak"
const DATA := "res://data/forces/远征军/攻坚小队/unit.json"

class CameraGame extends Game:
	var area := Rect2(0,0,40,24)
	func _camera_rect() -> Rect2: return area

func _return_to(time: float) -> void:
	var area: Rect2 = game._camera_rect()
	game.area = Rect2(100,100,40,24)
	_sample(time)
	_expect(not host.siege_squads.active(),"Offscreen actors or rounds retained")
	game.area = area
	_sample(time)

func _squad() -> Dictionary:
	var unit := _unit(9,KIND,0,Vector2(12.,8.))
	unit.merge({"siege_state":"mobile","siege_until_tick":0,"attack_phase":"idle",
			"attack_target_id":0,"locked_target_id":0})
	return unit

func _deployment() -> void:
	var squad := _squad()
	squad.prev -= Vector2(.06,.04)
	var saved := squad.duplicate(true)
	_roster([squad])
	_sample(1.025)
	var layer = host.siege_squads
	_expect(host.has_model(9) and host._has_actors(),"Shared battle viewport did not acquire squad")
	if not layer.has_model(9): return
	var actor = layer.entries[9]
	_expect(actor.get_viewport()==host.viewport and actor.crew.size()==3 and actor.spread==0.,"Missing trike or crew")
	var wheel: Transform3D = actor.gear._rollers[0].global_transform
	_return_to(1.025)
	_expect(layer.entries[9].gear._rollers[0].global_transform.is_equal_approx(wheel),"Wheel jumped on camera return")
	_expect(squad==saved,"Visual layer wrote to unit")
	squad.prev = squad.pos
	squad.siege_state = "deploying"
	squad.siege_until_tick = 70
	_sample(2.5)
	_expect(is_equal_approx(layer.entries[9].spread,1./3.),"Wrong partial extension")
	squad.siege_state = "packing"
	squad.siege_until_tick = 71
	_sample(2.55)
	var partial: float = layer.entries[9].spread
	_expect(is_equal_approx(partial,11./30.),"Interrupted deployment jumped to full extension")
	_return_to(3.05)
	_expect(is_equal_approx(layer.entries[9].spread,partial*.5),"Camera restarted folding")
	squad.siege_state = "mobile"
	_sample(3.6)
	_expect(is_zero_approx(layer.entries[9].spread),"Did not fold")
	var before: Dictionary = host.before_tick()
	_roster([])
	host.events([{"type":"death","id":9,"pos":squad.pos,"team":0}],before)
	_sample(4.1)
	_expect(not host.has_model(9) and layer.entries[9].wreck.visible,"Missing trike wreck")
	_clear()

func _artillery() -> void:
	var squad := _squad()
	squad.siege_state = "deployed"
	squad.locked_target_id = 12
	var target := _unit(12,"test_ground",1,Vector2(18.,14.))
	_roster([squad])
	game.sim.by_id[12] = target
	_sample(5.)
	var layer = host.siege_squads
	var shot := _shot(squad,target,0,0,5.)
	game.sim.projectiles.append(shot.native)
	var saved: Dictionary = shot.native.duplicate(true)
	host.events([shot.event],host.before_tick())
	_sample(5.07)
	var actor = layer.entries[9]
	_expect(actor.recoil>.9 and actor.lamp.visible and actor.fx==null,"Missing recoil or duplicate shot")
	_expect(shot.native==saved and layer.owns_projectile(shot.native),"Native projectile changed or not claimed")
	var fx = layer._effects[shot.native.id]
	var start: Vector3 = fx.transform*layer._rounds[shot.native.id].muzzle
	_expect(start.is_equal_approx(actor.transform*actor.muzzle),"Projectile disconnected from muzzle")
	shot.native.goal += Vector2(.65,-.26)
	var due: float = shot.native.impact_time
	var before: Dictionary = host.before_tick()
	_roster([])
	host.events([{"type":"death","id":9,"team":0,"pos":squad.pos,"death_style":"burn"}],before)
	_return_to(5.18)
	_expect(layer.entries[9].fire.visible and layer._effects[shot.native.id].shell_visible,
			"Crew loss cancelled flight or lost burn")
	game.sim.projectiles.clear()
	var hit := {"type":"area_impact","time":due,"kind":KIND,"source_id":9,"team":0,"strike":0,
			"from":shot.native.goal,"to":shot.native.goal,"radius":1.5}
	host.events([hit],{})
	_return_to(due+.06)
	fx = layer._effects[shot.native.id]
	_expect(fx.burst_visible and fx._scorch.visible and layer.owns_impact(hit),"Missing siege explosion or ground scorch mark")
	var end: Vector3 = fx.transform*(fx._scorch.position-Vector3.UP*.018)
	_expect(Vector2(end.x,end.z).is_equal_approx(view.point(hit.to)),"Missed moving target")
	_expect(start.is_equal_approx(fx.transform*layer._rounds[shot.native.id].muzzle),"Impact changed launch point")
	_sample(10.)
	_expect(not layer.active() and layer._fallen.is_empty() and layer._rounds.is_empty(),"Presentation did not expire")
	_clear()

func _visibility() -> void:
	var squad := _squad()
	squad.team = 1
	squad.siege_state = "deployed"
	_roster([squad])
	game.fog = true
	_sample(12.)
	var shot := _shot(squad,_unit(12,"test_ground",0,Vector2(5.,9.)),0,0,12.)
	game.sim.projectiles.append(shot.native)
	host.events([shot.event],host.before_tick())
	_sample(12.04)
	var layer = host.siege_squads
	_expect(not layer.active(),"Unrevealed squad leaked")
	game.fog = false
	squad.cloaked = true
	_sample(12.04)
	_expect(not layer.active(),"Undetected squad leaked")
	game.sim.detected = true
	_sample(12.04)
	_expect(host.has_model(9) and layer.owns_projectile(shot.native),"Revealed squad or round missing")
	host.events([{"type":"point_defense_intercept","projectile_id":shot.native.id,"projectile_kind":KIND}],host.before_tick())
	_sample(12.1)
	_expect(not layer.owns_projectile(shot.native) and layer._rounds.is_empty(),"Intercepted round still visible")
	_clear()
	_expect(not layer.active() and layer._motion.is_empty(),"Match reset retained pose")

func _run() -> void:
	game = CameraGame.new()
	game.paused = true
	game.sim.catalog = {KIND:JSON.parse_string(FileAccess.get_file_as_string(DATA))}
	host.game = game
	root.add_child(host)
	_deployment()
	_artillery()
	_visibility()
	host.free()
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("PASS siege shared viewport, deployment, flight, losses and visibility")
	quit(int(not failures.is_empty()))
