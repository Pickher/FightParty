extends RefCounted
## Presentation of the immobile hull, Shrike muzzle flashes and native garrison rounds.
const Ordnance = preload("res://scripts/visuals/marauder_ordnance.gd")

const KIND := "terran_bunker"
const SHRIKE := "shrike_turret"
const GRENADE := "garrison_marauder"
const MODEL_PATH := "res://assets/models/terran_bunker/terran_bunker_pbr.glb"
const TURN_SPEED := 24.0
const FLASH_TIME := 0.088

var model: PackedScene
var scene: Node3D
var entries := {}
var shots := {}
var _pending := {}
var _width := 0.0

func load_model() -> void:
	if not ResourceLoader.exists(MODEL_PATH):
		return
	var candidate := load(MODEL_PATH) as PackedScene
	if candidate == null:
		return
	var probe := candidate.instantiate() as Node3D
	if probe == null:
		return
	var base := probe.find_child("BunkerBase", true, false) as MeshInstance3D
	if base != null and probe.find_child("TurretYawPivot", true, false) is Node3D \
			and probe.find_child("FlashL", true, false) is Node3D and probe.find_child("FlashR", true, false) is Node3D:
		var extent := base.get_aabb().size
		_width = maxf(extent.x, extent.z)
		if _width > 0.0001:
			model = candidate
	probe.free()

func _create(unit: Dictionary) -> Dictionary:
	var actor := model.instantiate() as Node3D
	scene.add_child(actor)
	var pivot := actor.find_child("TurretYawPivot", true, false) as Node3D
	pivot.rotation.y = PI * (0.5 if int(unit.team) == 0 else -0.5)
	var flashes := [actor.find_child("FlashL", true, false), actor.find_child("FlashR", true, false)]
	for flash in flashes:
		flash.hide()
	return {"actor":actor, "pivot":pivot, "flashes":flashes, "age":INF, "side":1, "team":unit.team}

func observe(events: Array, before: Dictionary, game) -> void:
	if model == null or scene == null:
		return
	var native := {}
	var indexed := false
	for event: Dictionary in events:
		if event.type == "point_defense_intercept" and event.get("projectile_kind") == KIND:
			shots.erase(event.projectile_id)
		if event.get("kind") != KIND or game._hidden_team(int(event.team)):
			continue
		match event.type:
			"attack":
				var id: int = event.source_id
				var source: Dictionary = game.sim.by_id.get(id, before.get(id, {}))
				if source.is_empty() or not game._unit_visible(source):
					continue
				var offset: Vector2 = event.to - event.from
				if event.mode == SHRIKE and offset.length_squared() > 0.000001:
					# Model points along +Z (down on the battle map) in its bind pose.
					_pending[id] = PI * 0.5 - offset.angle()
				elif event.mode == GRENADE and event.get("projectile", false):
					if not indexed:
						for projectile in game.sim.projectiles:
							if projectile.kind == KIND and projectile.weapon.id == GRENADE:
								native[projectile.id] = projectile
						indexed = true
					_register(event, native.get(event.projectile_id, {}), game)
			"attack_hit":
				if event.mode == GRENADE:
					_hit(event, game)
			"structure_destroyed":
				_pending.erase(event.id)
				_remove(event.id) # The original tower-loss notice still receives the event.

func _register(event: Dictionary, projectile: Dictionary, game) -> void:
	var start: Vector2 = event.from
	var goal: Vector2 = event.to
	var direction := start.direction_to(goal)
	var side := -1.0 if int(event.projectile_id) % 2 == 0 else 1.0
	var scale := _body_size(game) / _width
	# The garrison fires through the fixed hull, not the rotating Shrike.
	var wall := Vector2(signf(direction.x),0.0) if absf(direction.x) >= absf(direction.y) else Vector2(0.0,signf(direction.y))
	var muzzle := start + (wall * 0.54 + wall.orthogonal() * 0.17 * side) * scale
	var impact: float = projectile.get("impact_time", float(event.time) + start.distance_to(goal) / _grenade_speed(game))
	shots[event.projectile_id] = {"native":projectile,"origin":muzzle,"direction":direction,"goal":goal,"launch":float(event.time),
		"impact":impact,"source":event.source_id,"target":event.target_id,"team":event.team,"hit":false}

func _grenade_speed(game) -> float:
	for mode in game.sim.catalog[KIND].attack_modes:
		if mode.id == GRENADE:
			return float(mode.delivery.speed)
	return 20.0

func _hit(event: Dictionary, game) -> void:
	# Two garrison launchers may hit on the same tick and even the same timestamp.
	# Match by shooter, victim, delivery time, then order by native projectile ID.
	var best := -1
	for id: int in shots:
		var shot: Dictionary = shots[id]
		if shot.hit or shot.source != event.source_id or shot.target != event.id or absf(shot.impact - float(event.time)) > 0.00001:
			continue
		if best < 0 or id < best:
			best = id
	if best >= 0:
		var shot: Dictionary = shots[best]
		shot.hit = true
		shot.goal = shot.native.get("goal", shot.goal)
		var target: Dictionary = game.sim.by_id.get(shot.target, {})
		if shot.native.is_empty() and not target.is_empty():
			var sample := clampf(float(event.time) * float(game.sim.rules.tick_rate) - float(game.sim.tick - 1), 0.0, 1.0)
			shot.goal = Vector2(target.prev).lerp(target.pos, sample)

func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	if model == null or scene == null or not game.sim.catalog.has(KIND):
		return
	var area: Rect2 = game._camera_rect().grow(2.0)
	var retained := {}
	for unit: Dictionary in units:
		var id: int = unit.id
		if not area.has_point(unit.pos) or not game._unit_visible(unit):
			continue
		retained[id] = true
		if not entries.has(id):
			entries[id] = _create(unit)
		var entry: Dictionary = entries[id]
		if _pending.has(id):
			entry.aim = _pending[id]
			entry.pending = true
		if dt > 0.0:
			_pose(entry, dt)
		var p: Vector2 = view.point(unit.pos)
		entry.actor.position = Vector3(p.x, 0.0, p.y)
		entry.actor.scale = Vector3.ONE * (view.pixels(_body_size(game)) / _width)
	_pending.clear()
	for id: int in entries.keys():
		if not retained.has(id):
			_remove(id)
	var now := render_time(game.sim, alpha)
	for id: int in shots.keys():
		var shot: Dictionary = shots[id]
		if game._hidden_team(int(shot.team)) or now >= float(shot.impact) + (Ordnance.IMPACT_DURATION if shot.hit else 0.0):
			shots.erase(id)

func _pose(entry: Dictionary, dt: float) -> void:
	var pivot: Node3D = entry.pivot
	var angle: float = pivot.rotation.y
	var desired: float = entry.get("aim", angle)
	entry.age += dt
	var turn := absf(angle_difference(angle, desired))
	if turn > 0.055:
		entry.age = INF
	pivot.rotation.y = rotate_toward(angle, desired, TURN_SPEED * dt)
	if entry.get("pending", false) and absf(angle_difference(pivot.rotation.y, desired)) <= 0.055:
		pivot.rotation.y = desired
		entry.pending = false
		entry.age = 0.0
		entry.side = 1 - int(entry.side)
	for i in range(2):
		var flash: Node3D = entry.flashes[i]
		flash.visible = i == int(entry.side) and float(entry.age) < FLASH_TIME
		if flash.visible:
			var fade: float = 1.0 - float(entry.age) / FLASH_TIME
			flash.scale = Vector3(0.56 + fade * 0.44, 0.44 + fade * 0.56, 0.56 + fade * 0.44)

func _body_size(game) -> float:
	var size: Array = game.sim.catalog[KIND].size
	return maxf(float(size[0]), float(size[1]))

func render_time(sim, alpha: float) -> float:
	return (float(sim.tick) - 1.0 + clampf(alpha, 0.0, 1.0)) / float(sim.rules.tick_rate)

func owns_projectile(projectile: Dictionary) -> bool:
	return projectile.kind == KIND and projectile.weapon.id == GRENADE and shots.has(projectile.id)

func draw_ordnance(canvas: CanvasItem, view, game, alpha: float) -> void:
	var now := render_time(game.sim, alpha)
	var area: Rect2 = game._camera_rect().grow(1.5)
	for id: int in shots:
		var shot: Dictionary = shots[id]
		if game._hidden_team(int(shot.team)) or now <= float(shot.launch):
			continue
		if now >= float(shot.impact):
			if shot.hit and area.has_point(shot.goal):
				Ordnance.draw_impact(canvas, view, shot.goal, now - float(shot.impact), id)
			continue
		var goal: Vector2 = shot.goal if shot.hit else shot.native.get("goal", shot.goal)
		var target: Dictionary = game.sim.by_id.get(shot.target, {})
		if not shot.hit and not target.is_empty():
			var rate := float(game.sim.rules.tick_rate)
			var span: float = minf(1.0, maxf(0.000001, float(shot.impact) * rate - float(game.sim.tick - 1)))
			goal = Vector2(target.prev).lerp(goal, clampf(alpha / span, 0.0, 1.0))
		var t := (now - float(shot.launch)) / maxf(0.000001, float(shot.impact) - float(shot.launch))
		if area.has_point(Ordnance.flight_position(shot.origin, goal, shot.direction, t)):
			Ordnance.draw_flight(canvas, view, shot.origin, goal, shot.direction, t)

func has_model(id: int) -> bool:
	return entries.has(id)

func _remove(id: int) -> void:
	if entries.has(id):
		var actor: Node3D = entries[id].actor
		actor.hide()
		actor.queue_free()
		entries.erase(id)

func reset() -> void:
	for id: int in entries.keys():
		_remove(id)
	_pending.clear()
	shots.clear()
