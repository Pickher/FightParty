extends RefCounted
## 两种召唤物共享战场的正交相机。每种模型只建一个 MultiMesh，
## 超过显示上限或缺少资源时，BattleView 仍按原来的方式绘制单位。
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


func active() -> bool:
	return not entries.is_empty()


func has_model(id: int) -> bool:
	return entries.has(id)


func reset() -> void:
	for batch in _batches.values():
		if is_instance_valid(batch):
			batch.hide()
			batch.queue_free()
	_batches.clear()
	entries.clear()
	_attacks.clear()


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
	instances.instance_count = LIMIT[kind]
	instances.visible_instance_count = 0
	var batch := MultiMeshInstance3D.new()
	batch.name = kind
	batch.multimesh = instances
	batch.material_override = material
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(batch)
	return batch


func observe(events: Array, game) -> void:
	for event in events:
		if event.type != "attack" or not event.get("kind") in MODELS:
			continue
		var unit: Dictionary = game.sim.by_id.get(event.get("source_id"), {})
		if unit.is_empty() or not game._unit_visible(unit):
			continue
		var target: Dictionary = game.sim.by_id.get(event.get("target_id"), {})
		if target.is_empty() or game._unit_visible(target):
			_attacks[unit.id] = event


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
	var motion: Vector2 = unit.pos - unit.prev
	var facing := _facing(unit, motion, game)
	var state: Dictionary = entries.get(unit.id, {})
	if state.is_empty():
		var initial := 0.0 if unit.team == 0 else PI
		state = {"pos": pos, "heading": initial if facing.is_zero_approx() else facing.angle(),
				"roll": 0., "walk": 0., "phase": fposmod(unit.id * .618, 1.),
				"fire": -INF, "acid": false}
	if dt > 0.:
		var turn := 0.
		if not facing.is_zero_approx():
			turn = angle_difference(state.heading, facing.angle())
			state.heading = facing.angle()
		# 掠袭时机身沿航线侧倾，不朝开火目标横飞。
		state.roll = lerpf(state.roll, clampf(turn * .06 / dt, -.44, .44), 1. - exp(-dt * 12.))
		state.phase = fposmod(state.phase + pos.distance_to(state.pos) / .64, 1.)
		state.walk = move_toward(state.walk, 0. if motion.is_zero_approx() else 1., dt * 12.)
		state.pos = pos
	if _attacks.has(unit.id):
		var shot: Dictionary = _attacks[unit.id]
		state.fire = shot.time
		state.acid = shot.get("mode") == "infested_acid_spines"
	return state


func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	if units.is_empty() and not active():
		_attacks.clear()
		return
	var now := maxf(0., (float(game.sim.tick)-1.+alpha) / float(game.sim.rules.tick_rate))
	var area: Rect2 = game._camera_rect().grow(1.)
	var air_y: float = view.pixels(1.55)
	var retained := {}
	var count := {"interceptor": 0, "infested_terran": 0}
	for unit in units:
		var kind: String = unit.kind
		var pos: Vector2 = unit.prev.lerp(unit.pos, alpha)
		if count[kind] >= LIMIT[kind] or not area.has_point(pos) or not game._unit_visible(unit):
			continue
		if not _batches.has(kind):
			_batches[kind] = _create_batch(kind)
		var batch := _batches[kind] as MultiMeshInstance3D
		if not batch:
			continue
		var state := _sample(unit, pos, game, dt)
		retained[unit.id] = state
		var air := kind == "interceptor"
		var age: float = now - state.fire
		var pulse := 1. - smoothstep(0., .18 if state.acid else .12, maxf(0., age))
		var screen: Vector2 = view.point(pos)
		var width: float = view.pixels(float(game.sim.catalog[kind].size[0]))
		# 两份 GLB 均朝 +Z。俯视相机下让地面单位稍微仰起，以露出头盔和武器。
		var basis := Basis(Vector3.UP, PI*.5 - state.heading)
		if air:
			basis = basis * Basis(Vector3.BACK, state.roll)
		else:
			basis = basis * Basis(Vector3.RIGHT, -.48)
		var span: float = SPAN[kind]
		var origin := Vector3(screen.x, air_y if air else -100., screen.y)
		var pose := Transform3D(basis.scaled(Vector3.ONE * width / span), origin)
		var data := Color(state.phase, state.walk, pulse, 1. if state.acid else 0.)
		batch.multimesh.set_instance_transform(count[kind], pose)
		batch.multimesh.set_instance_custom_data(count[kind], data)
		count[kind] += 1
	for kind in _batches:
		if _batches[kind]:
			_batches[kind].multimesh.visible_instance_count = count[kind]
	entries = retained
	_attacks.clear()
