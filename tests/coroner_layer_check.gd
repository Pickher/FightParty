extends SceneTree
## 用战斗层实际发布的捕获、牵引、遗体和毒雾状态驱动只读的战场模型。
const Motion := preload("res://scripts/visuals/capture_motion.gd")
const Layer := preload("res://scripts/visuals/coroner_layer.gd")
const MedicLayer := preload("res://scripts/visuals/assault/medic_layer.gd")
const Sim := preload("res://scripts/battle_sim.gd")
const Tongue := preload("res://scripts/skills/capture_tongue.gd")
const Pull := preload("res://scripts/skills/services/zerg_support_effects.gd")
const CENTER := Vector2(74,36)

class View:
	var sim = Sim.new(42,{"frontier":true,"structures":false})
	var cloaked := 0
	var hidden := false
	func _camera_rect() -> Rect2:return Rect2(CENTER-Vector2(15,15),Vector2(30,30))
	func _unit_visible(unit: Dictionary) -> bool:return not hidden and unit.id != cloaked
	func _hidden_team(_team: int) -> bool:return hidden
	func point(pos: Vector2) -> Vector2:return pos*32.
	func pixels(value: float) -> float:return value*32.

var view := View.new()
var sim = view.sim
var layer := Layer.new()
var scene := Node3D.new()
var unit: Dictionary
var actor
var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok and not issues.has(reason):issues.append(reason)

func _sync(alpha := 1.) -> void:
	layer.sync(scene,[unit],view,view,alpha)

func _point(node: Node3D) -> Vector2:
	var pos := node.global_position
	return Vector2(pos.x,pos.z)

func _live() -> void:
	sim.spawn_unit(0,"assimilator_mudbeast",CENTER+Vector2(2,0))
	var target: Dictionary = sim.spawn_unit(1,"expedition_demolisher",CENTER+Vector2(9,0))
	sim._build_buckets()
	sim.skill_system.before_target({"sim":sim,"unit":unit,"dt":1./sim.rules.tick_rate,"moves":{}})
	_expect(unit.tongue_busy,"Missing cast")
	var cup: Node3D = actor.body.get_node("Hook")
	sim.tick = unit.tongue_hit_tick-1
	_sync()
	_expect(actor.player.assigned_animation=="capture" and not actor.cargo.visible,"Missing live flight")
	view.cloaked = target.id
	_sync()
	_expect(actor.player.assigned_animation!="capture","Tongue leaked hidden victim")
	view.cloaked = 0
	sim.tick += 1
	Tongue.advance(sim)
	var fog = sim.skill_system.get_component(unit,"defensive_fog")
	_expect(fog.try_cast(sim),"Missing fog during pull")
	fog.publish()
	while sim.tick < unit.tongue_release_tick:
		var moves := {}
		Pull.resolve_pulls(sim,moves)
		target.prev = target.pos
		target.pos = moves.get(target.id,target.pos)
		_sync(.5)
		_expect(actor.player.assigned_animation=="capture" and not actor.cargo.visible,"Fog interrupted live pull")
		var u := Motion.progress(target,sim,.5)
		var chest: Vector2 = target.prev.lerp(target.pos,.5)+Vector2.UP*.44
		chest.y += Motion.offset(u).z
		var contact := chest.move_toward(CENTER,.40)
		var gap := _point(cup).distance_to(view.point(contact))
		if u<=Motion.LET_GO:
			_expect(gap<.5,"Cup missed lifted target")
		elif u>.63:
			_expect(gap>view.pixels(.35),"Cup still attached during free fall")
		sim.tick += 1
		Tongue.advance(sim)
	_sync(0.)
	var landed: Vector2 = unit.tongue_land+Vector2.UP*.44
	_expect(_point(cup).distance_to(view.point(landed.move_toward(CENTER,.4)))>view.pixels(.5),"Cup stayed attached at landing")
	_expect(layer.clouds.has(unit.id),"Missing fog")
	var pose: Transform3D = cup.global_transform
	var snapshot: Dictionary = unit.duplicate(true)
	_sync(0.)
	_expect(snapshot == unit and pose.is_equal_approx(cup.global_transform),"Pause drift or simulation mutation")
	sim.tick += 6
	_sync()
	_expect(actor.player.assigned_animation!="capture","Tongue remained on stunned victim")

func _retrieve() -> void:
	var carrier = sim.assimilation.carriers[unit.id]
	var corpse := {"id":100,"kind":"expedition_assault","pos":CENTER+Vector2(0,8),"expires_tick":400}
	sim.assimilation.corpses[corpse.id] = corpse
	carrier.reserve(corpse,0)
	carrier.transfer(sim,corpse,null)
	carrier.publish()
	sim.tick = unit.transfer_until_tick-1
	_sync()
	_expect(actor.player.assigned_animation=="retrieve" and not actor.cargo.visible,"Duplicate ground corpse")
	sim.tick += 1
	carrier.transfer(sim,corpse,null)
	carrier.publish()
	_sync(0.)
	_expect(actor.cargo.visible and _point(actor.cargo).distance_to(view.point(corpse.pos))<.1,"Wrong pickup point")
	sim.tick += 3
	_sync()
	_expect(actor.cargo.position.z > 1. and actor.cargo.position.z < 8. and actor.cargo.position.y > .1,"Missing lift")
	sim.tick = unit.transfer_until_tick
	carrier.transfer(sim,corpse,null)
	carrier.publish()
	_sync()
	_expect(actor.cargo.visible and actor.player.assigned_animation=="retrieve","No handoff to claws")
	sim.tick += 7
	unit.pos += Vector2.LEFT
	_sync()
	_expect(actor.player.assigned_animation=="carry" and actor.cargo.visible,"Missing laden flight")
	_expect(is_zero_approx(actor.body.position.z) and absf(actor.cargo.position.z)<.4,"Double travel")

func _fog_death() -> void:
	var mist = layer.clouds[unit.id].actor
	_expect(_point(mist).is_equal_approx(view.point(CENTER)) and is_equal_approx(mist.scale.x,view.pixels(2.)),"Fog moved or wrong radius")
	layer.observe([{"type":"death","id":unit.id,"pos":unit.pos}],{unit.id:unit},view)
	sim.tick += 1
	layer.sync(scene,[],view,view,1.)
	_expect(actor.player.assigned_animation=="death" and not actor.cargo.visible,"Death retained cargo")
	sim.tick += 45
	layer.sync(scene,[],view,view,1.)
	_expect(layer.entries.is_empty() and layer.active() and mist.visible,"Cloud did not outlive caster")
	sim.tick = sim.skill_areas[0].expires_tick
	layer.sync(scene,[],view,view,1.)
	_expect(not layer.active(),"Cloud outlived skill")
	view.hidden = true
	_sync()
	_expect(not layer.active(),"Hidden team leaked")

func _nearby() -> void:
	view = View.new()
	sim = view.sim
	unit = sim.spawn_unit(0,Layer.KIND,CENTER)
	var fog = sim.skill_system.get_component(unit,"defensive_fog")
	_expect(fog.try_cast(sim),"Missing solo fog")
	fog.publish()
	sim.tick += 2
	_sync()
	actor = layer.entries[unit.id].actor
	_expect(actor.player.assigned_animation=="vent","Missing defensive response")
	var corpse := {"id":101,"kind":"expedition_assault","pos":CENTER+Vector2.LEFT*.5,"expires_tick":400}
	sim.assimilation.corpses[corpse.id] = corpse
	var carrier = sim.assimilation.carriers[unit.id]
	sim.spend_energy(unit,unit.energy)
	carrier.reserve(corpse,0)
	carrier.transfer(sim,corpse,null)
	carrier.publish()
	sim.tick += 3
	_sync()
	_expect(unit.carry_phase=="pickup" and actor.player.assigned_animation=="retrieve","No close pickup")
	_expect(not actor.cargo.visible,"Lifted before close pickup completed")
	sim.tick = unit.transfer_until_tick
	carrier.transfer(sim,corpse,null)
	carrier.publish()
	_sync()
	_expect(actor.cargo.visible,"No load at close pickup")
	carrier.reset()
	carrier.publish()
	sim.tick += 5
	_sync()
	_expect(not actor.cargo.visible,"Dropped cargo remained attached")
	layer.reset()
	_expect(not layer.active(),"Reset retained fog or carrier")

func _medic() -> void:
	view = View.new()
	sim = view.sim
	unit = sim.spawn_unit(0,Layer.KIND,CENTER)
	sim.spawn_unit(0,"assimilator_mudbeast",CENTER+Vector2(2,0))
	var target: Dictionary = sim.spawn_unit(1,MedicLayer.KIND,CENTER+Vector2(8,1))
	sim._build_buckets()
	sim.skill_system.before_target({"sim":sim,"unit":unit,"dt":1./sim.rules.tick_rate,"moves":{}})
	_expect(unit.tongue_target_id==target.id,"Medic was not targeted")
	if not unit.tongue_busy:return
	var medics := MedicLayer.new()
	sim.tick = unit.tongue_hit_tick
	Tongue.advance(sim)
	while sim.tick < unit.tongue_release_tick:
		var moves := {}
		Pull.resolve_pulls(sim,moves)
		target.prev = target.pos
		target.pos = moves.get(target.id,target.pos)
		medics.sync(scene,[target],view,view,.5,{})
		layer.sync(scene,[unit],view,view,.5,medics.captured)
		var chest = medics.captured.get(target.id)
		_expect(chest is Vector3,"Missing captured medic chest anchor")
		if chest is Vector3:
			var cup: Node3D = layer.entries[unit.id].actor.body.get_node("Hook")
			var gap := cup.global_position.distance_to(chest)
			var u := Motion.progress(target,sim,.5)
			if u<=Motion.LET_GO:
				_expect(gap<.5,"Cup separated from moving medic chest")
			elif u>.63:
				_expect(gap>view.pixels(.25),"No separation during medic fall")
		sim.tick += 1
		Tongue.advance(sim)
	target.prev = target.pos
	sim.tick = target.stun_until_tick
	medics.sync(scene,[target],view,view,.5,{})
	_expect(not medics.captured.has(target.id),"Medic remained captured after stun")
	medics.reset()
	layer.reset()

func _check() -> void:
	root.add_child(scene)
	unit = sim.spawn_unit(0,Layer.KIND,CENTER)
	_sync()
	if not layer.entries.has(unit.id):
		push_error("Missing coroner model")
		quit(1)
		return
	actor = layer.entries[unit.id].actor
	_live()
	_retrieve()
	_fog_death()
	_nearby()
	_medic()
	scene.free()
	for issue in issues:push_error(issue)
	if issues.is_empty():print("PASS coroner live pull, medic contact, retrieval, fog, death, pause and visibility")
	quit(int(not issues.is_empty()))
