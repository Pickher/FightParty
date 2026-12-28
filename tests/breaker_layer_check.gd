extends SceneTree
## Presentation snapshots and events only. Does not start a battle.
const Layer := preload("res://scripts/visuals/assault/breaker_layer.gd")
const KIND := "expedition_breaker"
const MARK := Vector2(74.,36.)
const GOAL := MARK+Vector2(4.75,0.)

class View:
	var sim := {"tick":0,"rules":{"tick_rate":20.},"catalog":{},"by_id":{},"projectiles":[]}
	var center := MARK
	var hidden := false
	func _hidden_team(_team: int) -> bool: return hidden
	func _unit_visible(_unit: Dictionary, require_revealed := true) -> bool: return not hidden or not require_revealed
	func _camera_rect() -> Rect2: return Rect2(center-Vector2(15,9),Vector2(30,18))
	func point(p: Vector2) -> Vector2: return (p-_camera_rect().position)*32.
	func pixels(n: float) -> float: return n*32.
	func _front_heading(_unit: Dictionary, _pos: Vector2) -> float: return 0.

var scene := Node3D.new()
var view := View.new()
var layer := Layer.new()
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok: failures.append(reason)

func _vehicle() -> Dictionary:
	return {"id":11,"kind":KIND,"team":0,"prev":MARK,"pos":MARK,"hp":220.,
			"attack_phase":"idle","attack_target_id":0,"locked_target_id":0,
			"skill_states":{"alternating_pods":{"ready_at":[0.,0.],"next_pod":0}}}

func _sync(tick: int, units: Array, alpha := 1.) -> void:
	view.sim.tick = tick
	layer.sync(scene,units,view,view,alpha)

func _shot(outcome: String, side: int) -> void:
	layer.reset()
	var unit := _vehicle()
	var target := {"id":12,"team":1,"kind":"expedition_assault","prev":GOAL,"pos":GOAL,"hp":50.}
	view.sim.by_id = {11:unit,12:target}
	var before := {11:unit.duplicate(true)}
	unit.merge({"salvo_side":side,"salvo_heading":Vector2.RIGHT,"attack_phase":"firing",
			"attack_target_id":12,"attack_weapon_id":"storm_missiles","attack_phase_left":.95},true)
	var index := 0 if side<0 else 1
	unit.skill_states.alternating_pods = {"ready_at":[3.,0.] if index==0 else [0.,3.],"next_pod":1-index}
	var origin := MARK+Vector2(.44,.4*side)
	var shot := {"id":22,"kind":KIND,"source_id":11,"team":0,"target_id":12,"strike":0,
			"origin":origin,"pos":origin,"goal":GOAL,"launch_time":1.,"impact_time":1.15,
			"weapon":view.sim.catalog[KIND].attack_modes[0],"flight_distance":origin.distance_to(GOAL)}
	view.sim.projectiles = [shot]
	view.sim.tick = 20
	var original := view.sim.duplicate(true)
	view.hidden = outcome=="reveal"
	layer.observe([{"type":"attack","kind":KIND,"mode":"storm_missiles","team":0,"source_id":11,
			"target_id":12,"projectile":true,"projectile_id":22,"strike":0,"from":origin,"to":GOAL,"time":1.}],before,view)
	_sync(20,[unit])
	_expect(view.sim==original,"Presentation changed the snapshot")
	if view.hidden:
		_expect(not layer.active() and not layer.owns_projectile(shot),"Revealed anonymous volley")
		view.hidden = false
	_sync(21,[unit],.5)
	_expect(layer.owns_projectile(shot),"Duplicate fallback missile")
	_expect(layer.has_model(11) and layer.volleys.has(11),"Missing volley")
	if not layer.has_model(11) or not layer.volleys.has(11): return
	var pods: Array = layer.entries[11].pods
	_expect(pods[index].caps.visible_instance_count==19 and pods[1-index].caps.visible_instance_count==20,"Wrong cell count")
	var volley = layer.volleys[11]
	_expect(volley.flying==1 and volley.count>0 and volley.impacts==0,"Wrong in-flight presentation")
	var units := [unit]
	if outcome=="after_death":
		view.sim.tick = 22
		view.sim.by_id.erase(11)
		layer.observe([{"type":"death","id":11,"pos":MARK,"team":0}],before,view)
		units.clear()
		_sync(22,units)
		_expect(not layer.has_model(11) and layer.owns_projectile(shot) and volley.flying==1,"Lost missile on source death")
	view.sim.projectiles = []
	view.sim.tick = 23
	var events := []
	var hit := outcome in ["hit","after_death","reveal"]
	if hit:
		events.append({"type":"attack_hit","source_id":11,"id":12,"kind":KIND,"team":0,
				"mode":"storm_missiles","strike":0,"time":1.15,"amount":6.})
	elif outcome=="intercept":
		events.append({"type":"point_defense_intercept","team":1,"projectile_id":22,
				"projectile_kind":KIND,"from":GOAL,"to":MARK+Vector2(2,0)})
	layer.observe(events,{11:unit},view)
	_sync(24,units,.5)
	var active = layer.volleys.get(11)
	var flashes := 0 if active==null else int(active.impacts)
	_expect(flashes==(1 if hit else 0),"Wrong impact on "+outcome)
	_sync(35,units)
	_expect(not layer.owns_projectile(shot),"Stale projectile ownership")

func _lifetime() -> void:
	layer.reset()
	var unit := _vehicle()
	view.sim.by_id = {11:unit}
	unit.prev -= Vector2(.15,0.)
	_sync(5,[unit],.5)
	_expect(layer.has_model(11),"Missing moving vehicle")
	if not layer.has_model(11): return
	var actor = layer.entries[11]
	var screen := view.point(unit.prev.lerp(unit.pos,.5))
	_expect(Vector2(actor.position.x,actor.position.z).is_equal_approx(screen),"Vehicle interpolation")
	view.hidden = true
	_sync(6,[unit])
	_expect(not layer.has_model(11),"Hidden vehicle")
	view.hidden = false
	view.center = MARK+Vector2(80,0)
	unit.prev = MARK
	unit.skill_states.alternating_pods.ready_at = [3.,0.]
	_sync(21,[unit])
	_expect(not layer.has_model(11),"Offscreen vehicle")
	view.center = MARK
	_sync(30,[unit])
	_expect(layer.has_model(11) and not layer.entries[11].pods[0].loaded,"Camera reset the reload")
	_sync(61,[unit])
	_expect(layer.has_model(11) and layer.entries[11].pods[0].loaded,"Reload did not finish")
	view.sim.by_id = {}
	_sync(62,[])
	_expect(not layer.active(),"Loading cargo created a wreck")
	view.sim.by_id = {11:unit}
	_sync(63,[unit])
	view.sim.by_id = {}
	view.sim.tick = 64
	layer.observe([{"type":"death","id":11,"pos":MARK,"team":0}],{11:unit},view)
	_sync(65,[])
	_expect(not layer.has_model(11) and layer.active(),"Missing ground wreck")
	_sync(132,[])
	_expect(not layer.active(),"Wreck did not clear")

func _check() -> void:
	root.add_child(scene)
	view.sim.catalog[KIND] = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/远征军/破阵战车/unit.json"))
	_lifetime()
	_shot("hit",-1)
	_shot("miss",1)
	_shot("intercept",-1)
	_shot("reveal",1)
	_shot("after_death",-1)
	layer.reset()
	_expect(not layer.active() and layer.volleys.is_empty() and layer.entries.is_empty(),"Incomplete reset")
	scene.free()
	for reason in failures: push_error(reason)
	print("Breaker battle presentation: ",failures.size()," failures")
	quit(int(not failures.is_empty()))
