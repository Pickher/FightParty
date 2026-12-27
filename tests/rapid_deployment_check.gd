extends SceneTree
## Fixed visual samples only. No battle, skill or unit definition is loaded.
const Layer := preload("res://scripts/visuals/assault/transport_layer.gd")
const Boarding := preload("res://scripts/visuals/assault/boarding.gd")
const RATE := 20.
const MARK := Vector2(81.,37.)
const SCREEN := Vector2(1280,720)

class View:
	var sim := {"tick":41,"rules":{"tick_rate":RATE},
		"catalog":{Layer.KIND:{"size":[3.2,2.48],"skills":{"airlift":{"ramp_distance":1.8}}}}}
	var zoom := 8.
	var visible := true
	func _unit_visible(_unit) -> bool: return visible
	func _camera_rect() -> Rect2:
		var span := SCREEN/zoom
		return Rect2(MARK-span*.5,span)
	func point(p: Vector2) -> Vector2: return (p-_camera_rect().position)*zoom
	func pixels(n: float) -> float: return n*zoom

var scene := Node3D.new()
var view := View.new()
var layer := Layer.new()
var failures: Array[String] = []
var samples := 0

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok and not failures.has(reason): failures.append(reason)

func _sample(unit: Dictionary, u: float) -> Boarding:
	unit.airlift_progress = u
	layer.sync(scene,[unit],view,view,1.)
	samples += 1
	return layer.entries.get(unit.id)

func _snapshot(actor: Boarding) -> Array[Transform3D]:
	var poses: Array[Transform3D] = [actor.transform,actor.craft.transform,actor.craft.hull_frame(),
			actor.craft.mount("EngineL"),actor.craft.mount("EngineR")]
	if actor.rack and actor.rack.visible: poses.append(actor.rack.vehicle.global_transform)
	return poses

func _same(poses: Array[Transform3D], actor: Boarding, label: String) -> void:
	var after := _snapshot(actor)
	_expect(poses.size()==after.size(),label+" load changed")
	for i in mini(poses.size(),after.size()):
		_expect(poses[i].is_equal_approx(after[i]),label+" drifted")

func _pass(unit: Dictionary, phase: String) -> void:
	unit.airlift_phase = phase
	var outbound := phase=="takeoff"
	var forward := Vector2.RIGHT if unit.team==0 else Vector2.LEFT
	var bounds := view._camera_rect()
	var previous := Vector2.ZERO
	var last := Vector2.ZERO
	for i in 65:
		var u := i/64.
		var actor := _sample(unit,u)
		var p := Layer.display_position(unit,1.,RATE,bounds)
		var heading := Layer.display_heading(unit,1.,RATE)
		_expect(p.is_finite() and heading.is_normalized(),phase+" invalid trajectory")
		if i>0:
			_expect(previous.dot(heading)>.97,phase+" sudden heading change")
			var delta := p-last
			if outbound:
				_expect(delta.y<=.0001,"takeoff reversed")
			elif delta.length()>.0001:
				# Compare motion to the nose, not screen Y. The two sweep
				# directions turn opposite ways after the forward approach.
				var tangent := delta.normalized()
				_expect(delta.dot(forward)>=-.0001,"arrival backed toward home")
				_expect(tangent.dot((previous+heading).normalized())>.98,"arrival slid across heading")
				if actor:
					var nose := (actor.craft.global_transform*actor.craft.hull_frame()).basis.z
					_expect(tangent.dot(Vector2(nose.x,nose.z).normalized())>.85,"arrival hull facing away")
		previous = heading
		last = p
		if outbound and i>=60:
			# At 20 Hz the takeoff actor can vanish after 15 of its 16 ticks.
			_expect(p.y+3.2<bounds.position.y,"takeoff tail still on screen")
			_expect(heading.y<-.45,"takeoff wrong edge heading")
		if not outbound and i==0:
			var edge := bounds.position.x if unit.team==0 else bounds.end.x
			_expect((edge-p.x)*forward.x>3.2,"arrival did not start beyond home edge")
			_expect(heading.dot(forward)>.9,"arrival not facing front")
		if (outbound and i==0) or (not outbound and i==64):
			_expect(p.is_equal_approx(unit.pos) and heading.is_equal_approx(unit.airlift_heading),phase+" failed to align")
		if bounds.has_point(p): _expect(actor!=null,phase+" vanished in frame")
		if actor==null: continue
		var screen := view.point(p)
		_expect(Vector2(actor.position.x,actor.position.z).is_equal_approx(screen),phase+" HUD offset")
		_expect(is_equal_approx(actor.basis.z.length()*Layer.LENGTH_METRES,view.pixels(3.2)),phase+" zoom mismatch")
		if Layer.VEHICLE in unit.cargo_kinds:
			_expect(actor.rack!=null and actor.rack.visible and actor.door==0.,"vehicle missing or ramp open")
			if actor.rack:
				var hull := actor.craft.global_transform*actor.craft.hull_frame()
				_expect(actor.rack.global_position.is_equal_approx(hull.origin),"rack detached")
				_expect(actor.rack.global_basis.orthonormalized().is_equal_approx(hull.basis.orthonormalized()),"rack rotated away")
	var offscreen := unit.duplicate()
	offscreen.pos = view._camera_rect().end + Vector2(-view._camera_rect().size.x*.5,14.)
	offscreen.prev = offscreen.pos
	offscreen.airlift_progress = .69 if outbound else .21
	_expect(Layer.display_position(offscreen,1.,RATE,view._camera_rect())==offscreen.pos,"unrelated flyby")
	var mid := _sample(unit,.48)
	_expect(mid!=null,phase+" midpoint missing")
	if mid==null: return
	var poses := _snapshot(mid)
	_same(poses,_sample(unit,.48),phase+" paused")
	view.visible = false
	_sample(unit,.48)
	_expect(not mid.visible and layer.entries.is_empty(),"hidden ship retained")
	view.visible = true
	var rebuilt := _sample(unit,.48)
	_expect(rebuilt!=null and rebuilt!=mid,phase+" not rebuilt")
	if rebuilt: _same(poses,rebuilt,phase+" after cull")

func _check() -> void:
	root.add_child(scene)
	for zoom in [8.,72.]:
		view.zoom = zoom
		for team in 2:
			var unit := {"kind":Layer.KIND,"id":11,"team":team,"prev":MARK,"pos":MARK,
					"airlift_duration":.8,"airlift_progress":0.,"airlift_passenger":"",
					"airlift_heading":Vector2.RIGHT if team==0 else Vector2.LEFT,
					"cargo_kinds":[Layer.VEHICLE] if team==1 else [Layer.TROOPER]}
			_pass(unit,"takeoff")
			unit.airlift_phase = "transit"
			_sample(unit,.5)
			_expect(layer.entries.is_empty(),"in-transit actor retained")
			for sweep in [Vector2.UP,Vector2.DOWN]:
				unit.airlift_heading = sweep
				for offset in [Vector2.ZERO,Vector2(.21,-.16)]:
					unit.pos = MARK+offset*view._camera_rect().size
					unit.prev = unit.pos
					_pass(unit,"arrival")
			layer.sync(scene,[],view,view,1.)
			_expect(layer.entries.is_empty(),"missing unit retained")
	layer.reset()
	scene.free()
	for reason in failures: push_error(reason)
	print("Rapid deployment: ",samples," visual samples, ",failures.size()," failures")
	quit(int(not failures.is_empty()))
