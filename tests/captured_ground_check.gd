extends SceneTree
## 多个目标共用真实战场视口；只用固定的命中计时，便于重采样和检查回收。
const Host := preload("res://scripts/visuals/medivac_3d.gd")
const Motion := preload("res://scripts/visuals/capture_motion.gd")
const Sim := preload("res://scripts/battle_sim.gd")
const Tongue := preload("res://scripts/skills/capture_tongue.gd")
const Pull := preload("res://scripts/skills/services/zerg_support_effects.gd")
const HIT := 12

class Game:
	var sim = Sim.new(42,{"frontier":true,"structures":false})
	var started := true
	var paused := true
	var backgrounded := false
	var help_open := false
	var setup_open := false
	var economy_open := false
	var accumulator := 0.
	var hidden := false
	var bounds := Rect2(0.,0.,60.,40.)
	func _hidden_team(team: int) -> bool:return team==1 and hidden
	func _unit_visible(unit: Dictionary, revealed := true) -> bool:
		return (not revealed or not _hidden_team(unit.team)) and sim.is_visible_to(0,unit)
	func _camera_rect() -> Rect2:return bounds
	func viewport_size() -> Vector2:return Vector2(960,640)
	func point(p: Vector2) -> Vector2:return p*16.
	func pixels(distance: float) -> float:return distance*16.
	func _front_heading(_unit: Dictionary,_pos: Vector2) -> float:return PI

var game := Game.new()
var host := Host.new()
var bodies: Array[Dictionary] = []
var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, message: String) -> void:
	if not ok and not errors.has(message):errors.append(message)

func _sample(elapsed: float) -> void:
	game.sim.tick = HIT+floori(elapsed)
	game.accumulator = fposmod(elapsed,1.)/game.sim.rules.tick_rate
	host.sync(game,0.)

func _contact() -> void:
	host.reset()
	game = Game.new()
	host.game = game
	var sim = game.sim
	var caster: Dictionary = sim.spawn_unit(0,"assimilator_coroner",Vector2(20,15))
	sim.spawn_unit(0,"assimilator_mudbeast",Vector2(22,15))
	var target: Dictionary = sim.spawn_unit(1,"expedition_demolisher",Vector2(28,16))
	sim._build_buckets()
	sim.skill_system.before_target({"sim":sim,"unit":caster,"dt":1./sim.rules.tick_rate,"moves":{}})
	_expect(caster.tongue_busy,"No capture in integration fixture")
	if not caster.tongue_busy:return
	sim.tick = caster.tongue_hit_tick
	game.accumulator = .5/sim.rules.tick_rate
	while sim.tick<caster.tongue_release_tick:
		Tongue.advance(sim)
		var moves := {}
		Pull.resolve_pulls(sim,moves)
		target.prev = target.pos
		target.pos = moves.get(target.id,target.pos)
		host.sync(game,0.)
		var bones: Skeleton3D = host.demolishers.entries[target.id].skeleton
		var chest := bones.to_global(bones.get_bone_global_pose(bones.find_bone("Chest")).origin)
		var cup: Node3D = host.coroners.entries[caster.id].actor.body.get_node("Hook")
		var u := Motion.progress(target,sim,.5)
		if u < Motion.LET_GO:_expect(chest.distance_to(cup.global_position)<.5,"Cup left moving chest early")
		if u > .87:_expect(chest.distance_to(cup.global_position)>8.,"Cup remained attached during fall")
		sim.tick += 1

func _check() -> void:
	host.game = game
	root.add_child(host)
	for kind in ["expedition_demolisher","expedition_flak","expedition_breaker","assimilator_mudbeast","assimilator_infector"]:
		var unit: Dictionary = game.sim.spawn_unit(1,kind,Vector2(20+4*bodies.size(),15.))
		unit.tongue_immune_until_tick = HIT+200
		unit.stun_until_tick = HIT+40
		bodies.append(unit)
	_sample(0.)
	var ground := {}
	for unit in bodies:
		var actor := host._ground_actor(unit.id)
		if not actor:
			_expect(false,"Missing actor: "+unit.kind)
			continue
		ground[unit.id] = actor.global_position
	var snapshot: Array = bodies.duplicate(true)
	_sample(6.5)
	var peak := {}
	for unit in bodies:
		if not ground.has(unit.id):continue
		var actor := host._ground_actor(unit.id)
		peak[unit.id] = actor.global_transform
		var offset := Motion.offset(Motion.progress(unit,game.sim,.5))*game.pixels(1.)
		_expect(offset.y>0. and offset.z<0. and actor.global_position.is_equal_approx(ground[unit.id]+offset),"Missing lift: "+unit.kind)
		if unit.kind in ["assimilator_mudbeast","assimilator_infector"]:
			var shadow: Node3D = actor.get("patch") if unit.kind=="assimilator_mudbeast" else actor.get("shadow")
			_expect(absf(shadow.global_position.y)<.5,"Shadow followed lifted body")
	_sample(6.5)
	for id in peak:
		_expect(host._ground_actor(id).global_transform.is_equal_approx(peak[id]),"Pause accumulated lift")
	_expect(snapshot==bodies,"Layer modified units")
	game.hidden = true
	_sample(6.5)
	_expect(not host._has_actors(),"Rendered a hidden captive")
	game.hidden = false
	game.bounds.position = Vector2(100,100)
	_sample(6.5)
	_expect(not host._has_actors(),"Retained off-camera captives")
	game.bounds.position = Vector2.ZERO
	_sample(6.5)
	for id in peak:
		_expect(host._ground_actor(id).global_position.is_equal_approx(peak[id].origin),"Wrong height on camera re-entry")
	_sample(12.)
	for id in ground:
		_expect(host._ground_actor(id).global_position.is_equal_approx(ground[id]),"Body failed to land")
	_sample(40.)
	_expect(host._airborne.is_empty(),"Expired lift retained actors")
	_contact()
	host.free()
	for message in errors:push_error(message)
	if errors.is_empty():print("PASS captured ground lift, shadow, pause, visibility and landing")
	quit(int(not errors.is_empty()))
