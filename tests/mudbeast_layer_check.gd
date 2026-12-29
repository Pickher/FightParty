extends SceneTree
## 只使用手写快照及死亡事件，检查战场层如何调用已有五个动作。
const Layer := preload("res://scripts/visuals/mudbeast_layer.gd")
const CENTER := Vector2(25.,25.)

class View:
	var hidden := false
	var camera := Rect2(0.,0.,50.,50.)
	var sim := {"tick":20,"rules":{"tick_rate":20.},"catalog":{}}
	func _camera_rect() -> Rect2: return camera
	func _unit_visible(_unit: Dictionary) -> bool: return not hidden
	func _hidden_team(_team: int) -> bool: return hidden
	func point(pos: Vector2) -> Vector2: return pos*32.
	func pixels(distance: float) -> float: return distance*32.

var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(condition: bool, message: String) -> void:
	if not condition: issues.append(message)

func _camera_return(layer, scene: Node3D, view: View, units: Array, alpha: float) -> void:
	var previous: Dictionary = layer.entries[11]
	var actor = previous.actor
	var clip: String = actor.player.assigned_animation
	var phase: float = actor.player.current_animation_position
	var weights := PackedFloat32Array()
	for i in actor.mesh.get_blend_shape_count():
		weights.append(actor.mesh.get_blend_shape_value(i))
	var camera := view.camera
	view.camera = Rect2(100.,100.,50.,50.)
	layer.sync(scene,units,view,view,alpha)
	_expect(layer.entries.is_empty() and actor.is_queued_for_deletion(),clip+" retained offscreen actor")
	view.camera = camera
	layer.sync(scene,units,view,view,alpha)
	var current: Dictionary = layer.entries[11]
	var rebuilt = current.actor
	_expect(rebuilt != actor and rebuilt.player.assigned_animation == clip,clip+" not rebuilt")
	_expect(is_equal_approx(rebuilt.player.current_animation_position,phase),clip+" phase reset")
	_expect(is_equal_approx(current.distance,previous.distance),clip+" distance reset")
	_expect(is_equal_approx(current.heading,previous.heading) and rebuilt.transform.is_equal_approx(actor.transform),
			clip+" pose changed")
	for i in weights.size():
		_expect(is_equal_approx(rebuilt.mesh.get_blend_shape_value(i),weights[i]),clip+" blend shape changed")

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
	# 复核 QA 第 21 步记录的模型行程与相位，分别取上一步末、本步中点和终点。
	var path: Vector2 = Vector2(.8,-.6)*3.00132344761511*2./layer.entries[11].length
	unit.pos = CENTER+path*.95
	layer.sync(scene,[unit],view,view,1.)
	var prior_distance: float = layer.entries[11].distance
	view.sim.tick = 21
	unit.prev = unit.pos
	unit.pos = CENTER+path
	var original := unit.duplicate(true)
	layer.sync(scene,[unit],view,view,.5)
	_expect(unit==original,"Rendering modified unit state")
	_expect(actor.player.assigned_animation=="move","Missing crawl")
	_expect(is_zero_approx(actor.body.position.z) and is_zero_approx(actor.patch.position.z),"Duplicate travel")
	_expect(is_equal_approx(actor.position.x,view.point(unit.prev.lerp(unit.pos,.5)).x),"Wrong interpolation")
	var phase: float = actor.player.current_animation_position
	layer.sync(scene,[unit],view,view,.5)
	_expect(phase>0. and is_equal_approx(actor.player.current_animation_position,phase),"Crawl moved during pause")
	_camera_return(layer,scene,view,[unit],.5)
	actor = layer.entries[11].actor
	var middle_distance: float = layer.entries[11].distance
	layer.sync(scene,[unit],view,view,1.)
	_expect(is_equal_approx(layer.entries[11].distance,2.*middle_distance-prior_distance),"Interpolation counted travel twice")
	_expect(absf(actor.player.current_animation_position-1.0198662)<.0001,"Wrong QA crawl phase")
	_camera_return(layer,scene,view,[unit],1.)
	actor = layer.entries[11].actor
	var heading: float = (unit.pos-unit.prev).angle()
	unit.prev = unit.pos
	unit.last_hit_tick = 19
	layer.sync(scene,[unit],view,view,1.)
	_expect(actor.player.assigned_animation=="hit","Missing hit reaction")
	unit.attack_phase = "firing"
	unit.attack_phase_left = .2
	layer.sync(scene,[unit],view,view,1.)
	_expect(actor.player.assigned_animation=="spread" and is_equal_approx(actor.player.current_animation_position,.55),"Wrong windup")
	_expect(is_equal_approx(layer.entries[11].heading,heading),"Stationary attack lost last heading")
	_camera_return(layer,scene,view,[unit],1.)
	actor = layer.entries[11].actor
	unit.merge({"attack_phase":"idle","attack_emitted":true,"attack_interval":1.4,"cooldown":1.4},true)
	layer.sync(scene,[unit],view,view,1.)
	_expect(is_equal_approx(actor.player.current_animation_position,Layer.PRESS_TIME),"Missed impact frame")
	_expect(is_zero_approx(actor.pool.get_shader_parameter("opacity")),"Preview pool masks terrain")
	# 镜头移开，两次渲染间经过折线路径，随后停止并在离屏时阵亡。
	view.camera = Rect2(100.,100.,50.,50.)
	layer.sync(scene,[unit],view,view,1.)
	var turn := unit.duplicate()
	turn.pos += Vector2(.125,0.)
	var last_step := turn.duplicate()
	last_step.prev = turn.pos
	last_step.pos += Vector2(0.,.25)
	view.sim.tick = 22
	layer.observe([],{11:turn},view)
	view.sim.tick = 23
	layer.observe([],{11:last_step},view)
	unit.pos = last_step.pos
	unit.prev = unit.pos
	layer.sync(scene,[unit],view,view,1.)
	_expect(layer.entries.is_empty(),"Offscreen movement loaded an actor")
	layer.observe([{"type":"death","id":11,"pos":unit.pos}],{11:unit},view)
	_expect(layer._motion.is_empty(),"Death retained live pose")
	view.camera = Rect2(0.,0.,50.,50.)
	view.sim.tick = 40
	layer.sync(scene,[],view,view,1.)
	actor = layer.entries[11].actor
	_expect(is_equal_approx(layer.entries[11].heading,PI*.5),"Death lost offscreen heading")
	var path_length: float = CENTER.distance_to(original.pos)+.125+.25
	_expect(is_equal_approx(layer.entries[11].distance,path_length*layer.entries[11].length/2.),"Offscreen turn cut short")
	_expect(actor.player.assigned_animation=="death","Missing collapse")
	_expect(is_zero_approx(actor.pool.get_shader_parameter("opacity")),"Death preview masks cleared terrain")
	_camera_return(layer,scene,view,[],1.)
	view.sim.tick = 64
	layer.sync(scene,[],view,view,1.)
	_expect(layer.entries.is_empty() and layer._fallen.is_empty(),"Corpse did not expire")
	view.hidden = true
	layer.sync(scene,[unit],view,view,1.)
	_expect(layer.entries.is_empty(),"Hidden model became visible")
	layer.sync(scene,[],view,view,1.)
	_expect(layer._motion.is_empty(),"Removed unit retained offscreen pose")
	view.hidden = false
	layer.sync(scene,[original],view,view,1.)
	_expect(is_equal_approx(layer.entries[11].distance,original.pos.distance_to(original.prev)*layer.entries[11].length/2.),
			"First observed step ignored travel")
	layer.reset()
	layer.sync(scene,[unit],view,view,1.)
	_expect(is_zero_approx(layer.entries[11].heading) and is_zero_approx(layer.entries[11].distance),"Reused ID retained pose")
	layer.reset()
	scene.free()
	for issue in issues: push_error(issue)
	if issues.is_empty(): print("PASS mudbeast stride, impact, camera return, offscreen path and removal")
	quit(int(not issues.is_empty()))
