extends RefCounted
## 两种召唤物共享战场的正交相机。每种模型只建一个 MultiMesh，
## 超过显示上限或缺少资源时，BattleView 仍按原来的方式绘制单位。
const Jet = preload("res://scripts/visuals/interceptor_pose.gd")
const Volley = preload("res://scripts/visuals/summon_ordnance.gd")
const FLOOR_Y := -100.
const MAX_REMAINS := 16
const BIRTH_TIME := .32
const DEATH_TIME := .50
const COAT := preload("res://scripts/visuals/summon_models.gdshader")
# 正交投影的最大跨度，分别是翼展和感染者俯仰后背刺到枪口的距离。
const SPAN := {"interceptor": 1.892, "infested_terran": 1.891}
const LIMIT := {"interceptor": 96, "infested_terran": 48}
const MODELS := {
	"interceptor": "res://assets/models/interceptor/interceptor.glb",
	"infested_terran": "res://assets/models/infested_terran/infested_terran.glb",
}

var scene: Node3D
var entries := {}
var _batches := {}
var _attacks := {}
var shots := {}
var _claimed := {}
var _remains := {}
var _stage: Node3D
var _fx: Volley
var _counts := {}
var _clock := -INF


func active() -> bool:
	return not entries.is_empty() or not shots.is_empty() or not _remains.is_empty()


func has_model(id: int) -> bool:
	return entries.has(id)


func owns_effect(event: Dictionary) -> bool:
	return event.get("kind") == "interceptor" and _claimed.has(event)


func owns_projectile(projectile: Dictionary) -> bool:
	return projectile.kind == "interceptor" and shots.has(projectile.id)


func reset() -> void:
	if is_instance_valid(_stage):
		_stage.hide()
		_stage.queue_free()
	_stage = null
	_fx = null
	_clock = -INF
	_batches.clear()
	entries.clear()
	_attacks.clear()
	shots.clear()
	_claimed.clear()
	_remains.clear()


func _create_batch(kind: String) -> MultiMeshInstance3D:
	var path: String = MODELS[kind]
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	if not packed:
		return null
	var source := packed.instantiate()
	var part := source as MeshInstance3D
	if not part:
		var meshes := source.find_children("*", "MeshInstance3D", true, false)
		if not meshes.is_empty():
			part = meshes[0]
	if not part or not part.mesh:
		source.free()
		return null
	var mesh := part.mesh
	var paint := part.get_active_material(0) as BaseMaterial3D
	source.free()
	if not paint or not paint.albedo_texture:
		return null
	var material := ShaderMaterial.new()
	material.shader = COAT
	material.set_shader_parameter("aircraft", kind == "interceptor")
	material.set_shader_parameter("paint", paint.albedo_texture)
	material.set_shader_parameter("relief", paint.normal_texture)
	material.set_shader_parameter("finish", paint.roughness_texture)
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_custom_data = true
	instances.mesh = mesh
	instances.instance_count = LIMIT[kind]+(MAX_REMAINS if kind == "interceptor" else 0)
	instances.visible_instance_count = 0
	var batch := MultiMeshInstance3D.new()
	batch.name = kind
	batch.multimesh = instances
	batch.material_override = material
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	batch.extra_cull_margin = 4.
	_stage.add_child(batch)
	return batch


static func _cells(pos: Vector2, height := 0.) -> Vector3:
	return Vector3(pos.x,height,pos.y)


func begin_frame() -> void:
	if not _stage:
		_stage = Node3D.new()
		scene.add_child(_stage)
		_fx = Volley.new()
		_stage.add_child(_fx)
		_fx.setup()
	_counts.clear()
	_fx.begin()


func finish_frame() -> void:
	for kind in _batches:
		if _batches[kind]:
			_batches[kind].multimesh.visible_instance_count = _counts.get(kind,0)
	_fx.finish()


static func _jet_frame(pos: Vector3, size: float, heading: float, roll: float,
		phase: float, moving: float, shot: float, born: float, death: float) -> Transform3D:
	var frame := Jet.pose(heading,roll,phase,moving,shot,born,death)
	return Transform3D(frame.basis.scaled(Vector3.ONE*size),pos+frame.origin*size)


func _facing(unit: Dictionary, movement: Vector2, game) -> Vector2:
	if unit.kind == "interceptor":
		var course: Vector2 = unit.get("strafe_heading", Vector2.ZERO)
		return movement if course.is_zero_approx() else course
	if _attacks.has(unit.id):
		var shot: Dictionary = _attacks[unit.id]
		return shot.to - shot.from
	if not movement.is_zero_approx():
		return movement
	var target_id := int(unit.get("attack_target_id", 0))
	if not target_id:
		target_id = int(unit.get("locked_target_id", 0))
	var target: Dictionary = game.sim.by_id.get(target_id, {})
	if not target.is_empty() and target.team != unit.team and game._unit_visible(target):
		return target.pos - unit.pos
	return Vector2.ZERO


func _sample(unit: Dictionary, pos: Vector2, game, dt: float) -> Dictionary:
	var motion: Vector2 = unit.pos-unit.prev
	var facing := _facing(unit,motion,game)
	var state: Dictionary = entries.get(unit.id,{})
	if state.is_empty():
		var initial := 0. if unit.team==0 else PI
		state = {"pos":pos,"heading":initial if facing.is_zero_approx() else facing.angle(),
				"roll":0.,"walk":0.,"phase":fposmod(unit.id*.618,1.),"team":unit.team,
				"kind":unit.kind,"born":float(unit.get("born",-100))/game.sim.rules.tick_rate,
				"fire":-INF,"acid":false,"index":0}
	if dt > .0:
		var turn := .0
		if not facing.is_zero_approx():
			turn = angle_difference(state.heading,facing.angle())
			state.heading = facing.angle()
		state.roll = lerpf(state.roll,clampf(turn*.081/dt,-.70,.70),1.-exp(-dt*12.))
		state.phase = fposmod(state.phase+pos.distance_to(state.pos)/.64,1.)
		state.walk = move_toward(state.walk,0. if motion.is_zero_approx() else 1.,dt*12.)
		state.pos = pos
	if _attacks.has(unit.id):
		var shot: Dictionary = _attacks[unit.id]
		state.fire = shot.time
		state.acid = shot.get("mode") == "infested_acid_spines"
		state.index = shot.get("strike",0)
	return state


func _launch(event: Dictionary, native: Dictionary, game, before: Dictionary) -> void:
	var sim = game.sim
	var unit: Dictionary = sim.by_id.get(event.source_id,before.get(event.source_id,{}))
	var target: Dictionary = sim.by_id.get(event.target_id,before.get(event.target_id,{}))
	if unit.is_empty() or not game._unit_visible(unit) or (not target.is_empty() and not game._unit_visible(target)):
		return
	_attacks[unit.id] = event
	if shots.size() >= Volley.LIMIT:
		return
	var track: Dictionary = entries.get(unit.id,{})
	var heading: float = unit.get("strafe_heading",Vector2.from_angle(track.get("heading",event.from.angle_to_point(event.to)))).angle()
	var size: float = float(sim.catalog[unit.kind].size[0])/SPAN[unit.kind]
	var pose_at_fire := _jet_frame(_cells(event.from),size,heading,track.get("roll",0.),
			event.time+unit.id*.618,track.get("walk",1.),1.,1.,0.)
	var socket := Jet.MUZZLE
	if event.strike == 0:
		socket.x *= -1.
	var due: float = native.get("impact_time",event.time)
	if native.is_empty() and event.projectile:
		# A short projectile may already have resolved in the launch tick.
		for weapon in sim.catalog[unit.kind].attack_modes:
			if weapon.id == event.mode:
				due += event.from.distance_to(event.to)/float(weapon.delivery.speed)
				break
	shots[event.projectile_id] = {"mode":event.mode,"team":unit.team,"index":event.strike,
			"source":unit.id,"target":event.target_id,"hit":event.target_id<0,
			"air":sim.catalog.get(target.get("kind"),{}).get("layer")=="air",
			"origin":pose_at_fire*socket,"goal":event.to,
			"native":native,"start":event.time,"due":due}
	_claimed[event] = true


func observe(events: Array, game, before: Dictionary = {}) -> void:
	_claimed.clear()
	var native = null
	var area: Rect2 = game._camera_rect().grow(2.)
	for event in events:
		match event.type:
			"attack":
				if event.get("kind") == "infested_terran":
					# The ground summon keeps its existing pose and default effects.
					var unit: Dictionary = game.sim.by_id.get(event.get("source_id"), {})
					var target: Dictionary = game.sim.by_id.get(event.get("target_id"), {})
					if not unit.is_empty() and game._unit_visible(unit) and (target.is_empty() or game._unit_visible(target)):
						_attacks[unit.id] = event
					continue
				if event.get("kind") != "interceptor" or not area.has_point(event.from):
					continue
				if event.projectile and native == null:
					native = {}
					for item in game.sim.projectiles:
						if item.kind == "interceptor":
							native[item.id] = item
				_launch(event,native.get(event.projectile_id,{}) if event.projectile else {},game,before)
			"attack_hit":
				if event.get("kind") != "interceptor":
					continue
				for shot in shots.values():
					if shot.source == event.source_id and shot.target == event.id and shot.mode == event.mode \
							and shot.index == event.strike and absf(shot.due-event.time) < .0001:
						shot.hit = true
						break
			"point_defense_intercept":
				shots.erase(event.projectile_id)
			"death":
				var old: Dictionary = before.get(event.id,{})
				if old.get("kind") != "interceptor" or not game._unit_visible(old) or not has_model(event.id):
					continue
				if _remains.size() >= MAX_REMAINS:
					_remains.erase(_remains.keys()[0])
				var state: Dictionary = entries[event.id].duplicate()
				state.pos = event.get("pos",old.pos)
				state.death = float(game.sim.tick)/game.sim.rules.tick_rate
				_remains[event.id] = state


func _flights(game, alpha: float, height: float) -> void:
	for id in shots.keys():
		var shot: Dictionary = shots[id]
		var target: Dictionary = game.sim.by_id.get(shot.target,{})
		var end: float = shot.due+(Volley.HIT_TIME if shot.hit else 0.)
		if _clock >= end or game._hidden_team(shot.team) \
				or (not target.is_empty() and not game._unit_visible(target)):
			shots.erase(id)
			continue
		var goal: Vector2 = shot.native.get("goal",shot.goal)
		if not target.is_empty() and _clock < shot.due:
			var fraction := clampf(shot.due*game.sim.rules.tick_rate-game.sim.tick+1.,.00001,1.)
			goal = target.prev.lerp(goal,minf(1.,alpha/fraction))
		var a: Vector3 = shot.origin
		a.y += height
		var b := _cells(goal,height+.14 if shot.air else .45)
		_fx.pulse(a,b,_clock-shot.start,shot.due-shot.start,shot.hit,id)


func _render(id: int, state: Dictionary, game, height: float, death := .0) -> bool:
	var kind: String = state.kind
	if not _batches.has(kind):
		_batches[kind] = _create_batch(kind)
	var batch := _batches[kind] as MultiMeshInstance3D
	var slot: int = _counts.get(kind,0)
	if not batch or slot >= batch.multimesh.instance_count:
		return false
	var size: float = float(game.sim.catalog[kind].size[0])/SPAN[kind]
	var age: float = _clock-state.fire
	var frame: Transform3D
	var data: Color
	if kind == "interceptor":
		var born := clampf((_clock-state.born)/BIRTH_TIME,0.,1.)
		var phase := _clock+id*.618
		var shot := 1.-smoothstep(.0,.12,age) if age >= .0 and death==0. else .0
		frame = _jet_frame(_cells(state.pos,height),size,state.heading,state.roll,
				phase,state.walk,shot,born,death)
		var lifetime := -roundf(48.*death) if death > .0 else roundf(48.*(1.-born))
		data = Color(phase,state.walk,shot,lifetime*2.+float(state.index%2))
		_fx.engines(frame,phase,state.walk,born,death)
		if death > .0:
			_fx.scatter(frame.origin,death,phase)
	else:
		var basis := Basis(Vector3.UP,PI*.5-state.heading)*Basis(Vector3.RIGHT,-.48)
		frame = Transform3D(basis.scaled(Vector3.ONE*size),_cells(state.pos))
		var pulse := 1.-smoothstep(.0,.18 if state.acid else .12,maxf(.0,age))
		data = Color(state.phase,state.walk,pulse,1. if state.acid else 0.)
	batch.multimesh.set_instance_transform(slot,frame)
	batch.multimesh.set_instance_custom_data(slot,data)
	_counts[kind] = slot+1
	return true


func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	if units.is_empty() and not active():
		_attacks.clear()
		return
	var now := maxf(0.,(float(game.sim.tick)-1.+alpha)/game.sim.rules.tick_rate)
	if game.sim.get("finished")==true:
		now = maxf(now,_clock+dt)
	_clock = now
	var area: Rect2 = game._camera_rect().grow(1.)
	var retained := {}
	begin_frame()
	_stage.scale = Vector3.ONE*view.pixels(1.)
	_stage.position = _cells(view.point(Vector2.ZERO),FLOOR_Y)
	var height := 1.55-FLOOR_Y/_stage.scale.y
	for unit in units:
		var kind: String = unit.kind
		var pos: Vector2 = unit.prev.lerp(unit.pos,alpha)
		if _counts.get(kind,0) >= LIMIT[kind] or not area.has_point(pos) or not game._unit_visible(unit):
			continue
		var state := _sample(unit,pos,game,dt)
		if _render(unit.id,state,game,height):
			retained[unit.id] = state
	entries = retained
	_attacks.clear()
	for id in _remains.keys():
		var state: Dictionary = _remains[id]
		var death := maxf(0.,(_clock-state.death)/DEATH_TIME)
		if death >= 1. or game._hidden_team(state.team) or not area.has_point(state.pos):
			_remains.erase(id)
		else:
			_render(id,state,game,height,death)
	_flights(game,alpha,height)
	finish_frame()
