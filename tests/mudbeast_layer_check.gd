extends SceneTree
## 只使用手写快照及死亡事件，检查战场层如何调用已有五个动作。
const Layer := preload("res://scripts/visuals/mudbeast_layer.gd")
const CENTER := Vector2(25.,25.)

class View:
	var hidden := false
	var sim := {"tick":20,"rules":{"tick_rate":20.},"catalog":{}}
	func _camera_rect() -> Rect2: return Rect2(0.,0.,50.,50.)
	func _unit_visible(_unit: Dictionary) -> bool: return not hidden
	func _hidden_team(_team: int) -> bool: return hidden
	func point(pos: Vector2) -> Vector2: return pos*32.
	func pixels(distance: float) -> float: return distance*32.

var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(condition: bool, message: String) -> void:
	if not condition: issues.append(message)

func _check() -> void:
	var view := View.new()
	var scene := Node3D.new()
	root.add_child(scene)
	var layer := Layer.new()
	view.sim.catalog[Layer.KIND] = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/同化者/蚀泥兽/unit.json"))
	var unit := {"kind":Layer.KIND,"id":11,"team":0,"pos":CENTER,"prev":CENTER,"attack_phase":"idle",
		"attack_rate":1.,"attack_emitted":false,"last_hit_tick":-1000}
	layer.sync(scene,[unit],view,view,1.)
	if not layer.entries.has(11):
		push_error("Mudbeast model missing")
		quit(1)
		return
	var actor = layer.entries[11].actor
	var length: float = actor.mesh.mesh.get_aabb().size.z * actor.scale.z
	_expect(is_equal_approx(length,view.pixels(2.)),"Model size does not match footprint")
	_expect(actor.player.assigned_animation=="idle","Missing idle")
	unit.pos += Vector2(.225,0.)
	var original := unit.duplicate(true)
	layer.sync(scene,[unit],view,view,.5)
	_expect(unit==original,"Rendering modified unit state")
	_expect(actor.player.assigned_animation=="move","Missing crawl")
	_expect(is_zero_approx(actor.body.position.z) and is_zero_approx(actor.patch.position.z),"Duplicate travel")
	_expect(is_equal_approx(actor.position.x,view.point(unit.prev.lerp(unit.pos,.5)).x),"Wrong interpolation")
	var phase: float = actor.player.current_animation_position
	layer.sync(scene,[unit],view,view,.5)
	_expect(phase>0. and is_equal_approx(actor.player.current_animation_position,phase),"Crawl moved during pause")
	unit.prev = unit.pos
	unit.last_hit_tick = 19
	layer.sync(scene,[unit],view,view,1.)
	_expect(actor.player.assigned_animation=="hit","Missing hit reaction")
	unit.attack_phase = "firing"
	unit.attack_phase_left = .2
	layer.sync(scene,[unit],view,view,1.)
	_expect(actor.player.assigned_animation=="spread" and is_equal_approx(actor.player.current_animation_position,.55),"Wrong windup")
	unit.merge({"attack_phase":"idle","attack_emitted":true,"attack_interval":1.4,"cooldown":1.4},true)
	layer.sync(scene,[unit],view,view,1.)
	_expect(is_equal_approx(actor.player.current_animation_position,Layer.PRESS_TIME),"Missed impact frame")
	_expect(is_zero_approx(actor.pool.get_shader_parameter("opacity")),"Preview pool masks terrain")
	layer.observe([{"type":"death","id":11,"pos":unit.pos}],{11:unit},view)
	view.sim.tick = 40
	layer.sync(scene,[],view,view,1.)
	_expect(actor.player.assigned_animation=="death","Missing collapse")
	_expect(is_zero_approx(actor.pool.get_shader_parameter("opacity")),"Death preview masks cleared terrain")
	view.sim.tick = 61
	layer.sync(scene,[],view,view,1.)
	_expect(layer.entries.is_empty(),"Corpse did not expire")
	view.hidden = true
	layer.sync(scene,[unit],view,view,1.)
	_expect(layer.entries.is_empty(),"Hidden model became visible")
	layer.reset()
	scene.free()
	for issue in issues: push_error(issue)
	if issues.is_empty(): print("PASS mudbeast presentation, stride, impact and removal")
	quit(int(not issues.is_empty()))
