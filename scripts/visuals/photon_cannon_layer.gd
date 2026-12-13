extends RefCounted
## Presentation only. +X points out of the emitter; world Y on the map projects to 3D +Z.
const KIND := "protoss_photon_cannon"
const MODEL_PATH := "res://assets/models/protoss_photon_cannon/protoss_photon_cannon.glb"
const TURN_SPEED := 24.0
const AIM_TOLERANCE := 0.055
const FIRE := &"Fire"
const DESTROYED := &"Destroyed"

var model: PackedScene
var scene: Node3D
var entries: Dictionary = {}
var _launches: Dictionary = {}
var _diameter := 0.0

func load_model() -> void:
	if not ResourceLoader.exists(MODEL_PATH):
		return
	var candidate := load(MODEL_PATH) as PackedScene
	if candidate == null:
		return
	var probe := candidate.instantiate() as Node3D
	if probe == null:
		return
	var bounds: AABB = _base_bounds(probe)
	var player := probe.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var pivot := probe.find_child("EmitterYawPivot", true, false) as Node3D
	if player != null and pivot != null and player.has_animation(FIRE) and player.has_animation(DESTROYED):
		_diameter = maxf(bounds.size.x, bounds.size.z)
		if _diameter > 0.0001:
			model = candidate
	probe.free()

func _base_bounds(node: Node3D) -> AABB:
	var base := node.find_child("CannonBase", true, false) as MeshInstance3D
	return base.get_aabb() if base != null else AABB()

func _create(unit: Dictionary) -> Dictionary:
	var actor := model.instantiate() as Node3D
	scene.add_child(actor)
	var pivot := actor.find_child("EmitterYawPivot", true, false) as Node3D
	var player := actor.find_child("AnimationPlayer", true, false) as AnimationPlayer
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	pivot.rotation.y = 0.0 if int(unit.team) == 0 else PI
	var fx: Array[MeshInstance3D] = []
	for child in actor.find_children("*", "MeshInstance3D", true, false):
		if child.name != &"CannonBase" and child.name != &"FloatingEmitter":
			fx.append(child)
			child.hide()
	return {"actor":actor,"pivot":pivot,"player":player,"fx":fx,"team":unit.team,"pos":unit.pos,"dead":false}

func event(data: Dictionary, game) -> void:
	if model == null or scene == null or data.get("kind","") != KIND or game._hidden_team(int(data.team)):
		return
	if data.type == "attack" and data.get("mode","") == "photon_cannon":
		var source: Dictionary = game.sim.by_id.get(data.source_id, {})
		if source.is_empty() or not game._unit_visible(source):
			return
		var vector: Vector2 = data.to - data.from
		if vector.length_squared() > 0.000001:
			_launches[data.source_id] = -vector.angle()
	elif data.type == "structure_destroyed":
		_launches.erase(data.id)
		if entries.has(data.id) and not entries[data.id].dead:
			var entry: Dictionary = entries[data.id]
			entry.dead = true
			entry.pos = data.pos
			entry.erase("pending")
			var player: AnimationPlayer = entry.player
			player.play(DESTROYED)
			player.advance(0.0)
			_visibility(entry)

func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	if model == null or scene == null:
		return
	var retained := {}
	var visible_rect: Rect2 = game._camera_rect().grow(2.0)
	for unit: Dictionary in units:
		var id: int = unit.id
		if not visible_rect.has_point(unit.pos) or not game._unit_visible(unit):
			continue
		if not entries.has(id):
			entries[id] = _create(unit)
		var entry: Dictionary = entries[id]
		if entry.dead:
			continue
		retained[id] = true
		entry.pos = unit.pos
		if _launches.has(id):
			entry.pending = _launches[id]
		_live_pose(entry, unit, game, dt, alpha)
		_place(entry, game, view)
	_launches.clear()
	for id in entries.keys():
		var entry: Dictionary = entries[id]
		if game._hidden_team(int(entry.team)):
			_remove(id)
		elif entry.dead:
			var player: AnimationPlayer = entry.player
			player.advance(dt)
			if not player.is_playing():
				_remove(id)
			else:
				_place(entry, game, view)
				entry.actor.visible = visible_rect.has_point(entry.pos)
				_visibility(entry)
		elif not retained.has(id):
			_remove(id)

func _live_pose(entry: Dictionary, unit: Dictionary, game, dt: float, alpha: float) -> void:
	var pivot: Node3D = entry.pivot
	var player: AnimationPlayer = entry.player
	player.advance(dt)
	var desired: float = pivot.rotation.y
	if entry.has("pending"):
		desired = entry.pending
		if player.is_playing() and absf(angle_difference(pivot.rotation.y, desired)) > AIM_TOLERANCE:
			# A shot toward the former target must not swing around with the emitter.
			player.seek(player.current_animation_length, true)
			player.stop(true)
	elif not player.is_playing():
		# Do not turn toward a target that the local viewer cannot see.
		var id := int(unit.get("locked_target_id", 0))
		var target: Dictionary = game.sim.by_id.get(id, {})
		if not target.is_empty() and game._unit_visible(target, false):
			var position: Vector2 = target.get("prev", target.pos).lerp(target.pos, alpha)
			var offset: Vector2 = position - unit.pos
			if offset.length_squared() > 0.000001:
				desired = -offset.angle()
	pivot.rotation.y = rotate_toward(pivot.rotation.y, desired, TURN_SPEED * dt)
	# This brief alignment gates only the mesh flash, never the simulation projectile.
	if dt > 0.0 and entry.has("pending") and absf(angle_difference(pivot.rotation.y, desired)) <= AIM_TOLERANCE:
		pivot.rotation.y = desired
		entry.erase("pending")
		player.stop()
		player.play(FIRE)
		player.advance(minf(dt, 0.032))
	_visibility(entry)

func _visibility(entry: Dictionary) -> void:
	for mesh: MeshInstance3D in entry.fx:
		mesh.visible = mesh.scale.length_squared() > 0.00001

func _place(entry: Dictionary, game, view) -> void:
	var p: Vector2 = view.point(entry.pos)
	var size: Array = game.sim.catalog[KIND].size
	var actor: Node3D = entry.actor
	actor.position = Vector3(p.x,0.0,p.y)
	actor.scale = Vector3.ONE * (view.pixels(maxf(float(size[0]), float(size[1]))) / _diameter)

func has_model(id: int) -> bool:
	return entries.has(id) and not entries[id].dead

func _remove(id: int) -> void:
	var actor: Node3D = entries[id].actor
	actor.hide()
	actor.queue_free()
	entries.erase(id)

func reset() -> void:
	for id in entries.keys():
		_remove(id)
	_launches.clear()
