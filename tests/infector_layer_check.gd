extends SceneTree
## 手写战斗快照，检查战场层的动作、液柱、迷雾和两类死亡事件。
const Layer := preload("res://scripts/visuals/infector_layer.gd")
const CENTER := Vector2(25.,25.)

class View:
	var hidden := false
	var cloaked := 0
	var sim := {"tick":1,"rules":{"tick_rate":20.},"catalog":{},"by_id":{},"active_beams":[]}
	func _camera_rect() -> Rect2: return Rect2(0.,0.,50.,50.)
	func _unit_visible(target: Dictionary, require_revealed := true) -> bool:
		return (not require_revealed or not hidden) and target.id!=cloaked
	func _hidden_team(_team: int) -> bool: return hidden
	func point(pos: Vector2) -> Vector2: return pos*32.
	func pixels(distance: float) -> float: return distance*32.

var view := View.new()
var layer := Layer.new()
var scene := Node3D.new()
var unit := {"kind":Layer.KIND,"id":11,"team":0,"pos":CENTER,"prev":CENTER,"attack_phase":"idle",
	"attack_rate":1.,"last_hit_tick":-1000,"locked_target_id":0}
var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok and not issues.has(reason): issues.append(reason)

func _sample(tick: int, units: Array, alpha := 1.) -> void:
	view.sim.tick = tick
	layer.sync(scene,units,view,view,alpha)

func _aim(id: int, offset: Vector2, wait: float) -> void:
	var target: Vector2 = unit.pos+offset
	view.sim.by_id[id] = {"id":id,"team":1,"pos":target,"prev":target,"hp":50.}
	unit.erase("spray_start_tick")
	unit.beam_state = {"mode_id":"acid_spray","target_id":id,"wait_until":wait,"accumulator":0.}
	unit.locked_target_id = 0
	view.sim.active_beams.clear()

func _spray(start: int) -> void:
	unit.spray_start_tick = start
	var id: int = unit.beam_state.target_id
	unit.locked_target_id = id
	view.sim.active_beams.append({"source_id":unit.id,"target_id":id,"from":unit.pos,
		"to":view.sim.by_id[id].pos,"kind":Layer.KIND,"team":0,"mode":"acid_spray","healing":false})

func _impact(actor, target: Vector2) -> void:
	var fx = actor.liquid
	_expect(fx.jet.visible and fx.patch.visible,"Interrupted stream or missing impact")
	var point: Vector3 = fx.patch.global_position
	_expect(Vector2(point.x,point.z).distance_to(view.point(target))<.5,"Acid missed the selected target")

func _check_spray(actor) -> void:
	_aim(12,Vector2(5.5,0.),0.)
	_spray(21)
	_sample(22,[unit])
	_expect(actor.mouth.position.y>actor.rest_mouth.y,"Spray did not raise the head")
	_sample(23,[unit])
	_expect(actor.player.assigned_animation=="spit" and not actor.liquid.patch.visible,"Premature first impact")
	for tick in range(24,95):
		var target: Dictionary = view.sim.by_id[12]
		target.prev = target.pos
		if tick>24: target.pos += Vector2(-.025,.02)
		view.sim.active_beams[0].to = target.pos
		_sample(tick,[unit])
		_impact(actor,target.pos)
	var phase: float = actor.player.current_animation_position
	var original: Dictionary = view.sim.duplicate(true)
	_sample(94,[unit])
	_expect(is_equal_approx(phase,actor.player.current_animation_position),"Spray advanced on pause")
	_expect(view.sim==original,"Presentation modified the battle snapshot")
	# 转火等待 0.3 秒。旧液柱不能打向新目标。
	_aim(13,Vector2(-1.,3.),5.)
	_sample(98,[unit])
	_expect(actor.player.assigned_animation=="idle" and not actor.liquid.jet.visible,"No pause on retarget")
	_expect(not actor.liquid.patch.visible,"Old impact during retarget")
	_spray(101)
	_sample(102,[unit])
	_expect(actor.player.assigned_animation=="spit","Missing windup on retarget")
	_sample(103,[unit])
	_expect(not actor.liquid.patch.visible,"Premature impact after retarget")
	_sample(104,[unit])
	_impact(actor,view.sim.by_id[13].pos)
	view.cloaked = 13
	_sample(104,[unit])
	_expect(not actor.liquid.jet.visible and not actor.liquid.patch.visible,"Beam leaked a cloaked target")
	view.cloaked = 0
	_sample(104,[unit])
	_impact(actor,view.sim.by_id[13].pos)
	unit.erase("spray_start_tick")
	unit.locked_target_id = 0
	view.sim.active_beams.clear()
	_sample(105,[unit])
	_expect(not actor.liquid.jet.visible and not actor.liquid.patch.visible,"Stream persisted after interruption")

func _check_deaths(actor) -> void:
	var fire_unit := unit.duplicate(true)
	fire_unit.id = 14
	fire_unit.pos += Vector2(3.,0.)
	fire_unit.prev = fire_unit.pos
	_sample(106,[unit,fire_unit])
	var burning = layer.entries[14].actor
	var deaths := [{"type":"death","id":11,"pos":unit.pos},
		{"type":"death","id":14,"pos":fire_unit.pos,"death_style":"burn"}]
	view.sim.by_id.clear()
	layer.observe(deaths,{11:unit,14:fire_unit},view)
	_sample(108,[])
	_expect(actor.player.assigned_animation=="death" and actor.liquid.flash.visible,"Missing burst")
	_expect(not actor.fire.visible and not actor.liquid.jet.visible,"Stale fire or jet at rupture")
	_sample(124,[])
	_expect(burning.player.assigned_animation=="burn" and burning.fire.visible,"Missing burn death")
	_expect(not burning.liquid.flash.visible and not burning.liquid.patch.visible,"Burn showed a second death")
	_sample(155,[])
	_expect(not layer.entries.has(11) and layer.entries.has(14),"Incorrect corpse lifetimes")
	_sample(192,[])
	_expect(layer.entries.is_empty(),"Burnt remains did not expire")
	view.hidden = true
	_sample(193,[unit])
	_expect(layer.entries.is_empty(),"Hidden unit rendered")
	layer.observe(deaths,{11:unit,14:fire_unit},view)
	view.hidden = false
	_sample(194,[])
	_expect(layer.entries.is_empty(),"Hidden deaths leaked through fog")

func _check() -> void:
	root.add_child(scene)
	view.sim.catalog[Layer.KIND] = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/同化者/感染者/unit.json"))
	view.sim.by_id[11] = unit
	_sample(1,[unit])
	if not layer.entries.has(11):
		push_error("Infector model missing")
		quit(1)
		return
	var actor = layer.entries[11].actor
	_expect(actor.player.assigned_animation=="idle","Missing idle")
	unit.pos += Vector2(.1125,0.)
	_sample(2,[unit],.5)
	_expect(actor.player.assigned_animation=="move","Missing crawl")
	_expect(is_zero_approx(actor.body.position.z) and is_zero_approx(actor.shadow.position.z),"Duplicate travel")
	_expect(is_equal_approx(actor.position.x,view.point(unit.prev.lerp(unit.pos,.5)).x),"Wrong interpolation")
	unit.prev = unit.pos
	unit.last_hit_tick = 2
	_sample(3,[unit])
	_expect(actor.player.assigned_animation=="hit","Missing hit reaction")
	_check_spray(actor)
	_check_deaths(actor)
	layer.reset()
	scene.free()
	for issue in issues: push_error(issue)
	if issues.is_empty(): print("PASS infector movement, spray, retarget, deaths and fog")
	quit(int(not issues.is_empty()))
