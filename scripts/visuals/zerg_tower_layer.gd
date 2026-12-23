extends RefCounted
## A stationary rig and its detached shots share the same local map coordinates.
## Only consume published snapshots and events, including after the source dies.
const Actor = preload("res://scripts/visuals/zerg_tower_actor.gd")
const KIND := "zerg_tower_cluster"
const SPINE := "spine_battery"
const SPORE := "spore_battery"

var model: PackedScene
var scene: Node3D
var entries := {}
var shots := {}

func load_model() -> void:
	if ResourceLoader.exists(Actor.RIG_PATH):
		model = load(Actor.RIG_PATH) as PackedScene

func _ensure(unit: Dictionary) -> Dictionary:
	var id: int = unit.id
	var level: int = unit.get("tower_level", 1)
	if not entries.has(id):
		var actor := Actor.new()
		if not actor.setup(model, level, id):
			actor.free()
			return {}
		scene.add_child(actor)
		actor.rotation.y = 0.0 if unit.team == 0 else PI
		entries[id] = {"actor":actor, "pos":unit.pos, "team":unit.team, "dead":false}
	var entry: Dictionary = entries[id]
	# A purchase can happen between ticks, including just before a new slot fires.
	if entry.actor.level != level:
		entry.actor.set_level(level)
	return entry

func _local(entry: Dictionary, goal: Vector2, air: bool) -> Vector3:
	var offset: Vector2 = goal - entry.pos if entry.team == 0 else entry.pos - goal
	return Vector3(offset.x, 2.3 if air else 0.45, offset.y)

func _mounts(unit: Dictionary) -> Array:
	return unit.get("skill_states", {}).get("independent_weapons", {}).get("mounts", [])

# Events carry no slot index. Compare serials in the two immutable snapshots,
# consuming equal-target launches once apiece in the rig's unlock order.
func _slot(event: Dictionary, unit: Dictionary, old: Dictionary, used: Array) -> int:
	var mounts := _mounts(unit)
	var previous := _mounts(old)
	var fallback := -1
	var matched := -1
	for i in Actor.UNLOCKED[int(unit.get("tower_level", 1))]:
		if i in used or (i in [1, 4]) != (event.mode == SPORE):
			continue
		if fallback < 0:
			fallback = i
		if i >= mounts.size() or mounts[i].get("attack_target_id") != event.target_id:
			continue
		if i >= previous.size() or mounts[i].attack_serial > previous[i].attack_serial:
			return i
		if matched < 0:
			matched = i
	return matched if matched >= 0 else fallback

func observe(events: Array, before: Dictionary, game) -> void:
	if model == null or scene == null:
		return
	var used := {}
	var native := {}
	var indexed := false
	for event: Dictionary in events:
		if event.type == "point_defense_intercept" and event.get("projectile_kind") == KIND:
			_drop_shot(event.projectile_id)
			continue
		if event.get("kind") != KIND or game._hidden_team(int(event.team)):
			continue
		match event.type:
			"attack":
				if event.mode not in [SPINE, SPORE] or not event.get("projectile", false):
					continue
				var id: int = event.source_id
				var old: Dictionary = before.get(id, {})
				var unit: Dictionary = game.sim.by_id.get(id, old)
				if unit.is_empty() or not game._unit_visible(unit) or _ensure(unit).is_empty():
					continue
				if not used.has(id):
					used[id] = []
				var slot := _slot(event, unit, old, used[id])
				if slot < 0:
					continue
				used[id].append(slot)
				if not indexed:
					for projectile in game.sim.projectiles:
						if projectile.kind == KIND:
							native[projectile.id] = projectile
					indexed = true
				_register(event, native.get(event.projectile_id, {}), slot)
			"attack_hit":
				_hit(event)
			"structure_destroyed":
				if not entries.has(event.id) and before.has(event.id):
					_ensure(before[event.id])
				if entries.has(event.id):
					entries[event.id].dead = true

func _register(event: Dictionary, native: Dictionary, slot: int) -> void:
	# Very short flights can already have left the native list in this tick.
	var launch: float = native.get("launch_time", event.time)
	var travel: float = event.from.distance_to(event.to) / Actor.PROJECTILE_SPEED
	shots[event.projectile_id] = {
		"slot":slot, "bolt":null, "source":event.source_id, "target":event.target_id,
		"mode":event.mode, "native":native, "goal":event.to, "hit":false,
		"launch":launch, "impact":native.get("impact_time", launch + travel)
	}

func _hit(event: Dictionary) -> void:
	# Native hits omit the projectile id. Ties resolve in ascending id order.
	var best := -1
	for id: int in shots:
		var shot: Dictionary = shots[id]
		if shot.hit or shot.source != event.source_id or shot.target != event.id or shot.mode != event.mode:
			continue
		if absf(shot.impact - float(event.time)) < 0.00001 and (best < 0 or id < best):
			best = id
	if best >= 0:
		shots[best].hit = true

func _sync_shots(game, alpha: float, area: Rect2, retained: Dictionary) -> void:
	var rate := float(game.sim.rules.tick_rate)
	var tick_start := float(game.sim.tick - 1)
	var now := (tick_start + alpha) / rate
	for id: int in shots.keys():
		var shot: Dictionary = shots[id]
		var entry: Dictionary = entries[shot.source]
		var goal: Vector2 = shot.native.get("goal", shot.goal)
		# The bolt is parented to its tower. Keep that coordinate frame even
		# when the launcher is outside the unit slice, while the path is in view.
		if not area.intersects(Rect2(entry.pos, Vector2.ZERO).expand(goal), true):
			_drop_shot(id)
			continue
		retained[shot.source] = true
		var age: float = now - shot.launch
		if age < 0.0 and not entry.dead:
			continue
		var air: bool = shot.mode == SPORE
		# Detach the last volley before capturing the necks for the collapse.
		if shot.bolt == null:
			shot.bolt = entry.actor.fire(shot.slot, _local(entry, shot.goal, air), shot.impact - shot.launch)
		if shot.bolt == null or now >= shot.impact + (Actor.Shot.IMPACT_TIME if shot.hit else 0.0):
			_drop_shot(id)
			continue
		var target: Dictionary = game.sim.by_id.get(shot.target, {})
		if now < shot.impact and not target.is_empty() and game._unit_visible(target, false):
			var span := clampf(shot.impact * rate - tick_start, 0.00001, 1.0)
			goal = Vector2(target.prev).lerp(goal, clampf(alpha / span, 0.0, 1.0))
		shot.bolt.retarget(_local(entry, goal, air))
		shot.bolt.sample(maxf(age, 0.0))

func _aim(entry: Dictionary, unit: Dictionary, game, alpha: float) -> void:
	var mounts := _mounts(unit)
	for i in mounts.size():
		var target: Dictionary = game.sim.by_id.get(mounts[i].locked_target_id, {})
		var point := Vector3.INF
		if not target.is_empty() and target.hp > 0 and game._unit_visible(target, false):
			point = _local(entry, Vector2(target.prev).lerp(target.pos, alpha), i in [1, 4])
		entry.actor.aim(i, point)

func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	if model == null or scene == null:
		return
	var area: Rect2 = game._camera_rect().grow(2.5)
	var retained := {}
	for unit: Dictionary in units:
		if not area.has_point(unit.pos) or not game._unit_visible(unit):
			continue
		var entry := _ensure(unit)
		if not entry.is_empty():
			retained[unit.id] = true
			_aim(entry, unit, game, alpha)
	_sync_shots(game, alpha, area, retained)
	for id: int in entries.keys():
		var entry: Dictionary = entries[id]
		var near := area.has_point(entry.pos)
		if game._hidden_team(entry.team) or (not retained.has(id) and not (entry.dead and near)):
			_remove(id)
			continue
		var actor: Actor = entry.actor
		var p: Vector2 = view.point(entry.pos)
		actor.position = Vector3(p.x, 0, p.y)
		# Rig authored in map cells (2.472-cell roots on a 2.5-cell footprint).
		actor.scale = Vector3.ONE * view.pixels(1.0)
		if not near:
			continue
		if entry.dead and actor.wreck_age < 0.0:
			actor.start_death()
		actor.advance(dt, false)
		if actor.wreck_age >= Actor.DEATH_TIME:
			_remove(id)

func has_model(id: int) -> bool:
	return entries.has(id) and not entries[id].dead

func owns_projectile(projectile: Dictionary) -> bool:
	return projectile.kind == KIND and shots.has(projectile.id)

func _drop_shot(id: int) -> void:
	if not shots.has(id):
		return
	if shots[id].bolt != null:
		shots[id].bolt.hide()
	shots.erase(id)

func _remove(id: int) -> void:
	for key: int in shots.keys():
		if shots[key].source == id:
			_drop_shot(key)
	var actor: Actor = entries[id].actor
	actor.hide()
	actor.queue_free()
	entries.erase(id)

func reset() -> void:
	for id: int in entries.keys():
		_remove(id)
