extends SceneTree
## 真实固定步、战场插值和爆鼠演员。脚本不需启用调试地图。
const Host := preload("res://scripts/visuals/medivac_3d.gd")
const Sim := preload("res://scripts/battle_sim.gd")
const RAT := "assimilator_bomb_rat"
const MOTHER := "assimilator_mother"
const P := Vector2(30.,16.)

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

var host := Host.new()
var game := Game.new()
var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, message: String) -> void:
	if not ok and not errors.has(message):errors.append(message)

func _fresh() -> Dictionary:
	host.reset()
	game = Game.new()
	host.game = game
	return game.sim.spawn_unit(0,RAT,P)

func _step() -> Array:
	var before := host.before_tick()
	var events: Array = game.sim.step()
	host.events(events,before)
	return events

func _sample(alpha := 1.) -> void:
	game.accumulator = alpha/game.sim.rules.tick_rate
	host.sync(game,0.)

func _travel() -> void:
	for mud in [false,true]:
		var rat := _fresh()
		if mud:game.sim.place_sludge(0,P)
		_step()
		_step()
		_sample(.6)
		var e: Dictionary = host.blastrats.entries[rat.id]
		var point: Vector2 = rat.prev.lerp(rat.pos,.6)
		var expected: float = (5.4 if mud else 4.5)*1.6/game.sim.rules.tick_rate
		_expect(e.phase=="roll" and absf(e.distance*e.scale-expected)<.001,"Incorrect rolling distance")
		var screen: Vector3 = e.actor.body.global_position
		_expect(Vector2(screen.x,screen.z).distance_to(game.point(point))<.01,"Doubled travel")
		var state := rat.duplicate(true)
		var pose: Transform3D = e.actor.body.global_transform
		_sample(.6)
		_expect(state==rat and e.actor.body.global_transform.is_equal_approx(pose),"Pause or snapshot mutation")
		game.bounds.position = Vector2(100.,100.)
		_sample()
		_expect(not host.has_model(rat.id),"Off-screen rat retained")
		game.bounds.position = Vector2.ZERO
		_sample(.6)
		_expect(host.has_model(rat.id),"Missing visible rat")

func _transfer() -> void:
	var rat := _fresh()
	game.sim.spawn_unit(0,MOTHER,P+Vector2.LEFT*5.)
	_step()
	_sample()
	var approach: Dictionary = host.blastrats.entries[rat.id]
	_expect(approach.phase=="approach" and approach.pos.x<P.x and approach.distance>0.,"No approach roll")

	rat = _fresh()
	var mother: Dictionary = game.sim.spawn_unit(0,MOTHER,P+Vector2.LEFT*1.949)
	for i in 5:_step()
	_sample()
	var e: Dictionary = host.blastrats.entries[rat.id]
	_expect(e.phase=="load" and is_equal_approx(e.age,.25),"Incorrect transfer clock")
	var events := _step()
	_sample(.5)
	_expect(e.phase=="load" and is_equal_approx(e.age,.275),"Missing final interpolation step")
	_sample()
	_expect(mother.brood_ammo==5 and events.any(func(x):return x.type=="brood_loaded"),"No loading event")
	_expect(not host.has_model(rat.id) and host.blastrats.entries.is_empty(),"Load played death or explosion")

	rat = _fresh()
	mother = game.sim.spawn_unit(0,MOTHER,P+Vector2.LEFT*1.949)
	_step()
	_step()
	_sample()
	game.sim.spawn_unit(1,"expedition_assault",P+Vector2.RIGHT*2.59)
	_step()
	_sample()
	e = host.blastrats.entries[rat.id]
	_expect(e.phase=="guard" and e.pos.is_equal_approx(rat.pos),"Interrupted transfer did not return to ground")

	# 自产弹药抢先填满预约位，仍在地面的这只必须改为待命。
	rat = _fresh()
	mother = game.sim.spawn_unit(0,MOTHER,P+Vector2.LEFT*1.949)
	var bay = game.sim.brood_carriers[mother.id]
	bay.state.brood_ammo = 7
	_step()
	_sample()
	_expect(host.blastrats.entries[rat.id].phase=="load","Missing reservation")
	bay.state.brood_progress_ticks = int(10*game.sim.rules.tick_rate)-1
	_step()
	_sample()
	_expect(host.blastrats.entries[rat.id].phase=="standby" and mother.brood_ammo==8,"Stolen reservation lost rat")

func _terminal() -> void:
	for killed in [false,true]:
		var rat := _fresh()
		if not killed:game.sim.spawn_unit(1,"expedition_assault",P+Vector2.RIGHT*.69)
		_step()
		_step()
		_sample()
		var e: Dictionary = host.blastrats.entries[rat.id]
		if killed:rat.hp = 0.
		else:_expect(e.phase=="fuse" and is_equal_approx(e.age,.1),"Missing contact fuse")
		var events := _step()
		_sample(.5)
		if killed:_expect(e.phase=="roll" and not e.actor.flash.visible,"Spurious ignition on lethal hit")
		else:_expect(e.phase=="fuse" and is_equal_approx(e.age,.125),"Burst appeared before hit")
		_sample()
		_expect(events.any(func(x):return x.type=="death" and x.id==rat.id),"No death event")
		_expect(e.phase=="burst" and e.actor.shock.visible,"Missing explosion at death")
		_step()
		_step()
		_sample()
		_expect(e.actor.puddle.visible and e.actor.fragments.visible and not e.actor.body.visible,"Missing splash or intact carcass")
		for i in 28:_step()
		_sample()
		_expect(host.blastrats.entries.is_empty(),"Lingering effects")

func _release() -> void:
	_fresh()
	var mother: Dictionary = game.sim.spawn_unit(0,MOTHER,P+Vector2.LEFT*1.949)
	mother.hp = 0.
	var events := _step()
	var drops := events.filter(func(e):return e.type=="brood_released")
	_expect(drops.size()==4,"Missing release events")
	_sample()
	for drop in drops:
		var e: Dictionary = host.blastrats.entries[drop.rat_id]
		_expect(e.phase=="release" and e.pos.is_equal_approx(drop.from),"Release origin")
	for i in 5:_step()
	_sample()
	for drop in drops:
		var e: Dictionary = host.blastrats.entries[drop.rat_id]
		_expect(e.lift>0. and not e.actor.puddle.visible,"Drop failed to lift or detonated")
		var shade: Vector3 = e.actor.shade.global_position
		_expect(Vector2(shade.x,shade.z).is_equal_approx(game.point(e.pos)),"Airborne shadow")
	for i in 13:_step()
	_sample()
	for drop in drops:
		var e: Dictionary = host.blastrats.entries[drop.rat_id]
		var rat: Dictionary = game.sim.by_id[drop.rat_id]
		_expect(e.phase=="roll" and e.pos.is_equal_approx(rat.pos),"Failed to resume rolling")

func _check() -> void:
	host.game = game
	root.add_child(host)
	_travel()
	_transfer()
	_terminal()
	_release()
	var enemy: Dictionary = game.sim.spawn_unit(1,RAT,P)
	game.hidden = true
	_sample()
	_expect(not host.has_model(enemy.id),"Revealed hidden rat")
	host.reset()
	_expect(host.blastrats.entries.is_empty(),"Reset retained actors")
	host.free()
	for message in errors:push_error(message)
	if errors.is_empty():print("PASS blastrat travel, loading, guard, fuse, death and release")
	quit(int(not errors.is_empty()))
