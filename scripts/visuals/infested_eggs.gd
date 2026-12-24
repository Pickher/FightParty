extends RefCounted
## 卵没有单位 ID。只读取等待孵化的记录，不能让渲染创建或推迟召唤物。
const MODEL := "res://assets/models/infested_terran/infested_egg.glb"
const SHELL := preload("res://scripts/visuals/infested_egg.gdshader")

var batch: MultiMeshInstance3D
var items: Array = []
var _tried_load := false


func active() -> bool:
	return batch != null and not items.is_empty()


func reset() -> void:
	items.clear()
	if batch:
		batch.hide()
		batch.queue_free()
		batch = null
	_tried_load = false


## 进度圈、3D 模型和缺少模型时的圆点共用这套可见性和位置。
static func project(game, view, alpha: float) -> Array:
	var sim = game.sim
	var visible := []
	if not "spawn_queue" in sim or sim.spawn_queue.is_empty() or view.pixels(1.) < 12.:
		return visible
	var area: Rect2 = game._camera_rect()
	for egg in sim.spawn_queue:
		if egg.kind != "infested_terran" or not egg.has("hatch_tick") or sim.tick >= egg.hatch_tick:
			continue
		if game._hidden_team(egg.team) or not area.has_point(egg.pos):
			continue
		var caster: Dictionary = sim.by_id.get(egg.owner_id, {})
		if egg.team != 0 and (caster.is_empty() or not game._unit_visible(caster)):
			continue
		var duration := maxf(1., egg.hatch_tick - egg.laid_tick)
		var t := clampf((sim.tick - egg.laid_tick + alpha) / duration, 0., 1.)
		# 从施法点短抛，落在画面下方，避免被宿主挡住。实际孵化位置仍由模拟指定。
		var flight := minf(1., t / .24)
		var offset := .38 * flight - .23 * sin(PI * flight)
		var p: Vector2 = view.point(egg.pos) + Vector2.DOWN * view.pixels(offset)
		var size := .39 + .14 * smoothstep(0., .72, t) + .025 * sin(TAU * 3. * t)
		visible.append({"pos":p, "size":view.pixels(size), "fraction":t, "team":egg.team})
	return visible


func _load_batch(scene: Node3D) -> void:
	_tried_load = true
	if not ResourceLoader.exists(MODEL):
		return
	var packed := load(MODEL) as PackedScene
	if not packed:
		return
	var source := packed.instantiate()
	var part := source as MeshInstance3D
	if not part:
		var meshes := source.find_children("*", "MeshInstance3D", true, false)
		if not meshes.is_empty():
			part = meshes[0]
	var mesh := part.mesh if part else null
	source.free()
	if not mesh:
		return
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	# Compatibility 渲染器会将模型顶点色与实例颜色相乘，显式传入白色。
	instances.use_colors = true
	instances.use_custom_data = true
	instances.mesh = mesh
	batch = MultiMeshInstance3D.new()
	batch.name = "InfestedEggs"
	batch.multimesh = instances
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = SHELL
	batch.material_override = material
	scene.add_child(batch)


func sync(scene: Node3D, game, view, alpha: float) -> void:
	items = project(game, view, alpha)
	if not items.is_empty() and not _tried_load:
		_load_batch(scene)
	if not batch:
		return
	var instances := batch.multimesh
	if instances.instance_count < items.size():
		instances.instance_count = maxi(4, items.size() * 2)
	instances.visible_instance_count = items.size()
	for i in items.size():
		var egg: Dictionary = items[i]
		var t: float = egg.fraction
		var tilt := -.42 - .8 * (1. - smoothstep(0., .24, t))
		var pose := Basis(Vector3.RIGHT, tilt).scaled(Vector3.ONE * egg.size)
		var origin := Vector3(egg.pos.x, -55., egg.pos.y)
		instances.set_instance_transform(i, Transform3D(pose, origin))
		instances.set_instance_color(i, Color.WHITE)
		instances.set_instance_custom_data(i, Color(t, 0., 0., 1.))
