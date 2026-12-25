extends SceneTree
## Native battle ticks drive the same heavy actor layer used by BattleView.
## The stationary training unit isolates visibility and damage timing; no production stats change.
const Sim = preload("res://scripts/battle_sim.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Layer = preload("res://scripts/visuals/heavy_ground_layer.gd")
const CENTER := Vector2(98,59)
const DUMMY := {"name":"Training","symbol":"?","race":"terran","status":"ready","cost":100,"hp":2500,"armor_type":"heavy","armor":0,"damage":0,"interval":0.4,"range":5.0,"speed":0,"splash":0,"size":[1.0,1.0],"collision_radius":0.5,"color":"7ed8ed","role":"test","counter":"test","layer":"ground","target_layers":["ground"],"sc2":"test","attack_duration":0.1}

class Display:
	var sim
	func _hidden_team(team: int) -> bool:
		return team != 0 and not sim.revealed
	func _unit_visible(unit: Dictionary) -> bool:
		return not _hidden_team(unit.team) and sim.is_visible_to(0,unit)
	func _camera_rect() -> Rect2:
		return Rect2(78,39,40,40)
	func point(p: Vector2) -> Vector2:
		return p * 20.0
	func pixels(distance: float) -> float:
		return distance * 20.0

var view := Display.new()
var layer
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ",label)

func setup() -> void:
	view.sim = Sim.new(42,{"structures":false})
	view.sim.revealed = true
	layer = Layer.new()
	layer.scene = Node3D.new()
	root.add_child(layer.scene)
func teardown() -> void:
	layer.reset()
	layer.scene.free()
func step() -> Array:
	var before: Dictionary = view.sim.by_id.duplicate(true)
	var events: Array = view.sim.step()
	layer.observe(events,before,view)
	layer.sync(view.sim.units.filter(func(u): return u.kind in Layer.KINDS),view,view,0.05,1.0)
	return events
func laser_on(id: int) -> bool:
	var e: Dictionary = layer.entries.get(id,{})
	return not e.is_empty() and e.laser != null and e.laser.visible
func test_mine(team: int) -> void:
	setup()
	var sim = view.sim
	var mine: Dictionary = sim.spawn_unit(team,"widow_mine",CENTER)
	var direction := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var target: Dictionary = sim.spawn_unit(1-team,"dummy",CENTER + direction * 3.0)
	var cancel_tick := -1
	var launch_tick := -1
	var hit_tick := -1
	var ready_tick := -1
	var shot_id := -1
	var lock_seen := false
	for i in range(600):
		var events := step()
		if mine.get("siege_state") == "deployed" and not mine.get("attack_emitted",false) and launch_tick < 0:
			if team == 1:
				check(not sim.is_visible_to(0,mine) and not layer.has_model(mine.id) and not laser_on(mine.id),"undetected mine/lock hidden at native tick %d" % sim.tick)
			if mine.get("attack_phase") == "firing" and cancel_tick < 0:
				lock_seen = true
				if team == 0:
					check(laser_on(mine.id),"friendly windup shows lock")
				# The simulation processes actual interruption on the next tick.
				mine.interference_until_tick = sim.tick + 2
				cancel_tick = sim.tick + 1
		if sim.tick == cancel_tick:
			check(not mine.get("attack_emitted",false) and sim.projectiles.is_empty() and not laser_on(mine.id),"native canceled windup leaves no laser or projectile")
		for e in events:
			if e.type == "attack" and e.get("source_id") == mine.id:
				launch_tick = sim.tick
				shot_id = e.projectile_id
				check(sim.is_visible_to(0,mine) and layer.has_model(mine.id),"actual launch reveals enemy mine and creates actor")
				check(layer.shots.has(shot_id) and layer.owns_effect(e),"native attack owned by model layer")
				check(not laser_on(mine.id),"launch extinguishes lock")
			elif e.type == "area_impact" and e.get("source_id") == mine.id:
				hit_tick = sim.tick
				check(layer.owns_effect(e) and layer.shots.has(shot_id) and layer.shots[shot_id].hit,"native impact claimed by matching flight")
		if hit_tick > 0 and mine.get("siege_state") == "deployed" and sim.is_cloaked(mine):
			ready_tick = sim.tick
			check(team == 0 or not layer.has_model(mine.id),"enemy ready cloak retires actor")
			break
	check(lock_seen and cancel_tick>0 and launch_tick>cancel_tick and hit_tick>=launch_tick and ready_tick>hit_tick,"native mine lifecycle completes")
	print("MINE team=",team," cancel=",cancel_tick," launch=",launch_tick," hit=",hit_tick," ready=",ready_tick)
	teardown()

func test_herc(team: int) -> void:
	var dummy := DUMMY.duplicate(true)
	dummy.damage = 40
	Catalog.extra_units = {"dummy":dummy}
	setup()
	var sim = view.sim
	var direction := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var herc: Dictionary = sim.spawn_unit(team,"herc",CENTER)
	var target: Dictionary = sim.spawn_unit(1-team,"dummy",CENTER+direction*3.5)
	var nonlethal_tick := -1
	var guard_tick := -1
	var expiry_tick := -1
	var cleared := false
	for i in range(160):
		var old_hp: float = herc.hp
		var events := step()
		var incoming := events.filter(func(e): return e.type == "attack_hit" and e.get("id") == herc.id and e.get("source_id") == target.id)
		var state: Dictionary = herc.get("skill_states",{}).get("fatal_guard",{})
		var entry: Dictionary = layer.entries.get(herc.id,{})
		var recovery_visible: bool = not entry.is_empty() and entry.recovery != null and entry.recovery.visible
		if not state.get("spent",false):
			check(not recovery_visible,"no guard effect before first lethal hit")
			if herc.hp < old_hp and herc.hp > 0:
				check(not incoming.is_empty(), "HP loss came from real hit event")
				nonlethal_tick = sim.tick
		elif guard_tick < 0:
			guard_tick = sim.tick
			expiry_tick = state.protected_until
			check(nonlethal_tick>0 and herc.hp>0 and recovery_visible and incoming.any(func(e): return float(e.amount) >= old_hp),"real lethal hit triggers guard presentation")
		elif sim.tick > expiry_tick + 6:
			check(not recovery_visible,"guard visual clears after protected interval")
			cleared = true
			break
	check(nonlethal_tick>0 and guard_tick>nonlethal_tick and expiry_tick>guard_tick and cleared,"native HERC guard lifecycle completes")
	print("HERC team=",team," nonlethal=",nonlethal_tick," guard=",guard_tick," expires=",expiry_tick," hp=",herc.hp)
	teardown()

## Real cone strike against a stationary small body near the legal edge reach.
## Static blade geometry at the exact contact frame lives in heavy_ground_smoke.
func test_ultra(team: int) -> void:
	var dummy := DUMMY.duplicate(true)
	dummy.collision_radius = .375
	dummy.armor_type = "light"
	Catalog.extra_units = {"dummy":dummy}
	setup()
	var sim = view.sim
	var beast: Dictionary = sim.spawn_unit(team,"ultralisk",CENTER)
	var mode: Dictionary = sim.catalog.ultralisk.attack_modes[0]
	var direction := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var limit: float = sim.body_radius(beast) + float(mode.range) + .375
	var target: Dictionary = sim.spawn_unit(1-team,"dummy",CENTER + direction * (limit - .03))
	var landed := false
	var prior: float = target.hp
	for i in range(100):
		var events := step()
		for e in events:
			if e.type != "cone_attack" or e.source_id != beast.id:continue
			var actor: Dictionary = layer.entries.get(beast.id,{})
			check(not actor.is_empty() and layer.owns_effect(e),"Real cone routed to Ultralisk actor")
			check(is_equal_approx(float(actor.get("target_edge",-1.)),float(e.target_edge)),"Actor consumes native near-edge measurement")
			check(e.target_edge <= sim.body_radius(beast)+float(mode.range)+.001 and e.target_edge > sim.body_radius(beast)+float(mode.range)-.15,"Strike near upper legal edge")
			check(absf(float(actor.get("attack_age",INF))) <= .051,"Native contact age matches strike tick")
			check(target.hp < prior and events.any(func(x):return x.type == "damage" and x.id == target.id),"Native primary strike deals actual damage")
			print("ULTRA team=",team," hit=",sim.tick," target edge=",e.target_edge," hp delta=",prior-target.hp)
			landed = true
			break
		if landed:break
		prior = target.hp
	check(landed,"Native Ultralisk strike completes")
	teardown()

func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	Catalog.extra_units = {"dummy":DUMMY}
	test_mine(0)
	test_mine(1)
	test_herc(0)
	test_herc(1)
	test_ultra(0)
	test_ultra(1)
	print("RESULT heavy ground native ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
