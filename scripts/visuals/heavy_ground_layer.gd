extends RefCounted
## Model-space animation for the three ground units. Windups are reversible.
## Only committed strikes consume a variant, including strikes off camera.
const Ultra = preload("res://scripts/visuals/ultralisk_actor.gd")
const Mine = preload("res://scripts/visuals/widow_mine_actor.gd")
const Herc = preload("res://scripts/visuals/herc_actor.gd")
const Salvo = preload("res://scripts/visuals/sentinel_effect.gd")
const Cable = preload("res://scripts/visuals/herc_cable.gd")
const Guard = preload("res://scripts/visuals/herc_recovery.gd")
const KINDS := {"ultralisk":Ultra, "widow_mine":Mine, "herc":Herc}
const MODES := {"ultralisk":"kaiser_blades", "widow_mine":"sentinel_missile", "herc":"herc_weapon"}
const MAX_LIVE := 60
const MAX_DYING := 16
const MAX_SHOTS := 36
const FLOOR_Y := -100.
var _next := {}

var scene: Node3D
var entries := {}
var shots := {}
var _claimed := {}
var _dying := []
var _field: Node3D
var _time := -INF
var _shadow_mesh: PlaneMesh


func active() -> bool:
	if not entries.is_empty():
		return true
	for shot in shots.values():
		if shot.node and shot.node.visible:
			return true
	return false


func has_model(id: int) -> bool:
	return entries.has(id) and entries[id].death_time == INF


func owns_effect(event: Dictionary) -> bool:
	return event.get("kind") in KINDS and _claimed.has(event)


func owns_projectile(projectile: Dictionary) -> bool:
	return projectile.get("kind") == "widow_mine" and shots.has(projectile.id)


static func _retire(node: Node3D) -> void:
	if is_instance_valid(node):
		node.hide()
		node.queue_free()


func reset() -> void:
	_retire(_field)
	_field = null
	entries.clear()
	shots.clear()
	_claimed.clear()
	_next.clear()
	_dying.clear()
	_time = -INF


static func _cells(pos: Vector2, height: float = 0.0) -> Vector3:
	return Vector3(pos.x, height, pos.y)


func _stage() -> Node3D:
	if not _field:
		_field = Node3D.new()
		scene.add_child(_field)
	return _field


func _shadow(actor: Node3D) -> MeshInstance3D:
	if not _shadow_mesh:
		var texture := GradientTexture2D.new()
		texture.width = 64
		texture.height = 64
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(.5, .5)
		texture.fill_to = Vector2(1, .5)
		texture.gradient = Gradient.new()
		texture.gradient.colors = PackedColorArray([Color("061226b2"), Color("06122600")])
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.render_priority = -6
		mat.albedo_texture = texture
		_shadow_mesh = PlaneMesh.new()
		_shadow_mesh.size = Vector2(1.76, 1.55)
		_shadow_mesh.material = mat
	var mark := MeshInstance3D.new()
	mark.mesh = _shadow_mesh
	mark.position = Vector3(.07, .006, .11)
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	actor.add_child(mark)
	return mark


func _ensure(unit: Dictionary, pos: Vector2) -> Dictionary:
	var id: int = unit.id
	if entries.has(id):
		return entries[id]
	if entries.size() - _dying.size() >= MAX_LIVE:
		return {}
	var actor: Node3D = KINDS[unit.kind].new()
	_stage().add_child(actor)
	actor.setup(id)
	var motion: Vector2 = unit.pos - unit.get("prev", unit.pos)
	var heading := 0.0 if unit.team == 0 else PI
	if not motion.is_zero_approx():
		heading = motion.angle()
	entries[id] = {"kind":unit.kind, "actor":actor, "shadow":_shadow(actor), "team":unit.team,
			"pos":pos, "heading":heading, "distance":0.0, "moving":0.0, "turn":0.0,
			"attack_time":-INF, "attack_age":INF, "attack_goal":pos, "variant":0, "death_time":INF,
			"deployed":1. if unit.get("siege_state") == "deployed" else 0., "laser":null,
			"recovery":null, "cable":null, "jump_time":-INF, "launch":pos, "anchor":pos}
	return entries[id]


func _remove(id: int) -> void:
	_dying.erase(id)
	var entry: Dictionary = entries[id]
	_retire(entry.laser)
	_retire(entry.cable)
	_retire(entry.actor)
	entries.erase(id)


func _drop(id: int) -> void:
	_retire(shots[id].node)
	shots.erase(id)


func _death(event: Dictionary, before: Dictionary, game, end: float) -> void:
	var old: Dictionary = before.get(event.id, {})
	if not old.get("kind") in KINDS:
		return
	var final_pose := old.duplicate()
	final_pose.pos = event.pos
	if not game._unit_visible(final_pose):
		return
	var entry := _ensure(old, event.pos)
	if entry.is_empty() or is_finite(entry.death_time):
		return
	if _dying.size() >= MAX_DYING:
		_remove(_dying.front())
	_dying.append(event.id)
	entry.pos = event.pos
	entry.death_time = end


# Mobility records have no source ID. Resolve from the visible pre-step pose;
# choose the closest actual landing in case multiple HERCs started together.
func _grapple(event: Dictionary, before: Dictionary, game, start: float) -> void:
	var source := {}
	var closest := INF
	for old in before.values():
		if old.kind != "herc" or old.team != event.team or not old.pos.is_equal_approx(event.from):
			continue
		var unit: Dictionary = game.sim.by_id.get(old.id, {})
		if unit.is_empty() or not game._unit_visible(unit):
			continue
		if entries.has(unit.id) and entries[unit.id].jump_time == start:
			continue
		var offset: float = unit.pos.distance_squared_to(event.to)
		if offset < closest:
			closest = offset
			source = unit
	if source.is_empty():
		return
	var entry := _ensure(source, event.from)
	if entry.is_empty():
		return
	entry.jump_time = start
	entry.launch = event.from
	entry.heading = event.from.angle_to_point(event.to)
	entry.anchor = event.to + Vector2.from_angle(entry.heading) * .83
	entry.moving = 0.
	_claimed[event] = true


# The HUD and model share this interpolation. The logical landing is instantaneous.
func display_position(unit: Dictionary, alpha: float) -> Vector2:
	var pos: Vector2 = unit.prev.lerp(unit.pos, alpha)
	var entry: Dictionary = entries.get(unit.id, {})
	if not entry.is_empty():
		var t: float = (_time - entry.jump_time) / Cable.DURATION
		if t < 1.:
			return entry.launch.lerp(unit.pos, Cable.travel(t))
	return pos


func _strike(event: Dictionary, before: Dictionary, game, area: Rect2, native: Dictionary) -> void:
	if MODES.get(event.get("kind"), "") != event.get("mode"):
		return
	var id: int = event.source_id
	var variant: int = _next.get(id, 0)
	if event.kind != "widow_mine":
		_next[id] = (variant+1) % (2 if event.kind == "herc" else 3)
	var sim = game.sim
	var source: Dictionary = sim.by_id.get(id, before.get(id, {}))
	if source.is_empty() or not area.has_point(source.pos) or not game._unit_visible(source):
		return
	var target: Dictionary = sim.by_id.get(event.get("target_id"), {})
	if not target.is_empty() and not game._unit_visible(target):
		return
	var entry := _ensure(source, source.pos)
	if entry.is_empty() or is_finite(entry.death_time):
		return
	entry.attack_time = event.time
	entry.attack_goal = event.to
	entry.variant = variant
	entry.heading = event.from.angle_to_point(event.to)
	entry.turn = 0.
	entry.moving = 0.
	if source.kind == "widow_mine":
		if shots.size() >= MAX_SHOTS:
			return
		var projectile: Dictionary = native.get(event.projectile_id, {})
		var speed: float = sim.catalog.widow_mine.attack_modes[0].delivery.speed
		# A short shot can land in this same tick, leaving no live projectile.
		var impact: float = event.time + event.from.distance_to(event.to) / speed
		entry.actor.sample(event.time, entry.heading, entry.distance, 0., 0., INF, 0., 1.)
		shots[event.projectile_id] = {"source_id":id, "team":event.team, "target_id":event.target_id,
				"native":projectile, "start":event.time, "impact_time":projectile.get("impact_time", impact),
				"origin":_cells(event.from) + entry.actor.muzzle(), "goal":event.to,
				"to_air":_air(sim, target), "radius":event.splash, "hit":false, "node":null}
	_claimed[event] = true


static func _air(sim, target: Dictionary) -> bool:
	return sim.catalog.get(target.get("kind"), {}).get("layer") == "air"


func _impact(event: Dictionary) -> void:
	for shot in shots.values():
		if shot.hit or shot.source_id != event.source_id or shot.team != event.team:
			continue
		if absf(shot.impact_time - event.time) > .00001:
			continue
		shot.hit = true
		shot.impact_time = event.time
		shot.goal = event.to
		shot.radius = event.radius
		_claimed[event] = true
		return


func observe(events: Array, before: Dictionary, game) -> void:
	_claimed.clear()
	var sim = game.sim
	var end := float(sim.tick) / float(sim.rules.tick_rate)
	var area: Rect2 = game._camera_rect().grow(2.)
	var native := {}
	var indexed := false
	for event in events:
		match event.type:
			"attack", "cone_attack":
				if event.kind not in KINDS:
					continue
				if event.kind == "widow_mine" and not indexed:
					indexed = true
					for projectile in sim.projectiles:
						if projectile.kind == "widow_mine":
							native[projectile.id] = projectile
				_strike(event, before, game, area, native)
			"mobility":
				if event.kind == "herc" and (area.has_point(event.from) or area.has_point(event.to)):
					_grapple(event, before, game, end - 1. / sim.rules.tick_rate)
			"point_defense_intercept":
				if shots.has(event.projectile_id):
					_drop(event.projectile_id)
			"area_impact":
				if event.get("kind") == "widow_mine":
					_impact(event)
			"death":
				_next.erase(event.id)
				if area.has_point(event.pos):
					_death(event, before, game, end)


func _flights(game, area: Rect2, alpha: float) -> void:
	var sim = game.sim
	for id in shots.keys():
		var shot: Dictionary = shots[id]
		var age: float = _time - shot.start
		var since: float = _time - shot.impact_time
		# Base strikes have no area_impact. They only get a small contact flash.
		if shot.target_id < 0 and since >= 0.:
			shot.hit = true
			shot.radius = .44
		if game._hidden_team(shot.team) or since >= (Salvo.DEATH_TIME if shot.hit else 0.):
			_drop(id)
			continue
		if age < 0.:
			continue
		var goal: Vector2 = shot.goal
		if since < 0.:
			var target: Dictionary = sim.by_id.get(shot.target_id, {})
			if not target.is_empty() and not game._unit_visible(target):
				_drop(id)
				continue
			if not shot.hit:
				goal = shot.native.get("goal", goal)
			if not target.is_empty():
				var fraction := clampf(float(shot.impact_time) * sim.rules.tick_rate - sim.tick + 1., .00001, 1.)
				goal = target.prev.lerp(goal, minf(1., alpha / fraction))
		var start := Vector2(shot.origin.x, shot.origin.z)
		if not area.intersects(Rect2(start, Vector2.ZERO).expand(goal).grow(.5)):
			if shot.node:
				shot.node.hide()
			continue
		if not shot.node:
			shot.node = Salvo.new()
			_field.add_child(shot.node)
			shot.node.setup(id)
		var progress := clampf(age / maxf(.00001, shot.impact_time - shot.start), 0., 1.)
		var height := 1.1 - FLOOR_Y / _field.scale.y if shot.to_air else .56
		shot.node.sample(age, shot.origin, _cells(goal, height), progress, since if since >= 0. else INF, shot.radius)


func _move(entry: Dictionary, unit: Dictionary, pos: Vector2, seq: Dictionary, game, dt: float, alpha: float) -> void:
	var sim = game.sim
	var motion: Vector2 = unit.pos - unit.prev
	var jumping: bool = _time - entry.jump_time < Cable.DURATION
	var walking := not jumping and motion.length_squared() > .000001
	if not jumping:
		entry.distance += pos.distance_to(entry.pos)
	entry.pos = pos
	entry.team = unit.team
	entry.moving = move_toward(entry.moving, 1. if walking else 0., dt * 9.)
	entry.attack_age = _time - entry.attack_time
	var aim: Vector2 = entry.attack_goal
	var rate := float(unit.get("attack_rate", 1.))
	var lock := false
	var air := false
	if not seq.is_empty() and rate > 0. and seq.serial > unit.get("attack_cancelled_through", -1):
		var target: Dictionary = sim.by_id.get(seq.target_id, {})
		if target.is_empty() or game._unit_visible(target):
			var end := float(sim.tick) / float(sim.rules.tick_rate)
			var due: float = seq.weapon.windup + seq.weapon.attack_duration
			entry.attack_age = minf(-.00001, float(seq.elapsed) - due + (_time - end) * rate)
			entry.variant = _next.get(unit.id, 0)
			aim = seq.goal if target.is_empty() else target.prev.lerp(target.pos, alpha)
			lock = unit.kind == "widow_mine" and unit.get("siege_state") == "deployed"
			air = _air(sim, target)
	var casting: bool = entry.attack_age < .18
	var heading: float = motion.angle() if walking else entry.heading
	if casting and not pos.is_equal_approx(aim):
		heading = pos.angle_to_point(aim)
	var delta := angle_difference(entry.heading, heading)
	entry.turn = move_toward(entry.turn, clampf(delta * 1.3, -1., 1.), dt * 9.)
	entry.heading = rotate_toward(entry.heading, heading, dt * (22. if casting else 10.))
	if unit.kind == "widow_mine":
		_burrow(entry, unit, sim)
		# On the launch tick, interpolated frames can still precede the actual shot.
		if lock or (entry.attack_age < 0. and entry.laser and entry.laser.visible):
			if not entry.laser:
				entry.laser = Salvo.new()
				_stage().add_child(entry.laser)
				entry.laser.setup(unit.id)
			if lock:
				entry.lock_goal = _cells(aim, 1.1 - FLOOR_Y / _field.scale.y if air else .78)
			entry.laser.visible = true
		elif entry.laser:
			entry.laser.hide()
	elif unit.kind == "herc":
		_recover(entry, unit, sim)


# Visibility comes from game._unit_visible in sync. A visible launcher always
# keeps its opaque paint, including when a detector reveals an enemy mine.
func _burrow(entry: Dictionary, unit: Dictionary, sim) -> void:
	var mode: String = unit.get("siege_state", "mobile")
	var tick_rate := float(sim.rules.tick_rate)
	var remaining := float(unit.get("siege_until_tick", 0)) - _time * tick_rate
	var config: Dictionary = sim.catalog.widow_mine.skills.deployment
	match mode:
		"deploying":
			var total := ceilf(config.deploy_seconds * tick_rate)
			entry.deployed = clampf(1. - remaining / total, 0., 1.)
		"packing":
			# A half-finished dig can be interrupted before the legs disappear.
			var total := ceilf(config.pack_seconds * tick_rate)
			if entry.get("pack_end") != unit.siege_until_tick:
				entry.pack_end = unit.siege_until_tick
				entry.pack_from = entry.deployed if entry.deployed > 0. else 1.
			entry.deployed = entry.pack_from * clampf(remaining / total, 0., 1.)
		_:
			entry.deployed = 1. if mode == "deployed" else 0.


func _recover(entry: Dictionary, unit: Dictionary, sim) -> void:
	var until := int(unit.get("skill_states", {}).get("fatal_guard", {}).get("protected_until", 0))
	if until <= 0:
		return
	var rate := float(sim.rules.tick_rate)
	var stats: Dictionary = sim.catalog.herc
	var duration := ceili(stats.skills.fatal_guard.duration * rate)
	var age := _time - (until-duration)/rate
	if age >= 0. and age < Guard.DURATION:
		if not entry.recovery:
			entry.recovery = Guard.new()
			entry.actor.add_child(entry.recovery)
			entry.recovery.setup(unit.id)
		entry.recovery.sample(age, clampf(unit.hp / float(stats.hp), 0., 1.))
	elif entry.recovery:
		_retire(entry.recovery)
		entry.recovery = null


func _pose(entry: Dictionary, age: float) -> void:
	var actor: Node3D = entry.actor
	var fade := 1. - smoothstep(.12, .78, age) if is_finite(age) else 1.
	var width: float = 1.36 if entry.kind == "ultralisk" else (.46 if entry.kind == "widow_mine" else .78)
	actor.position = _cells(entry.pos)
	entry.shadow.scale = Vector3.ONE * maxf(.001, width * fade * (1. - entry.deployed * .48))
	match entry.kind:
		"ultralisk":
			actor.sample(_time, entry.heading, entry.distance, entry.moving,
					entry.attack_age, age, entry.turn, entry.variant)
		"widow_mine":
			actor.sample(_time, entry.heading, entry.distance, entry.moving,
					entry.attack_age, age, entry.turn, entry.deployed)
			if entry.laser and entry.laser.visible:
				if is_finite(age):
					entry.laser.hide()
				else:
					entry.laser.aim(actor.position + actor.muzzle(), entry.lock_goal,
							1. + entry.attack_age/.2, .61 / _field.scale.y)
		"herc":
			var t: float = (_time - entry.jump_time) / Cable.DURATION
			if is_finite(age) or t >= 1.:
				t = INF
			actor.sample(_time, entry.heading, entry.distance, entry.moving,
					entry.attack_age, age, entry.turn, entry.variant, t)
			if is_finite(t):
				if not entry.cable:
					entry.cable = Cable.new()
					_field.add_child(entry.cable)
					entry.cable.setup()
				actor.position.y = Cable.lift(t)
				entry.shadow.position.y = .006 - actor.position.y
				entry.cable.sample(t, actor.position + actor.hook_socket(), _cells(entry.anchor, .69))
			elif entry.cable:
				entry.shadow.position.y = .006
				entry.cable.hide()
			if is_finite(age) and entry.recovery:
				entry.recovery.hide()


func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	if units.is_empty() and entries.is_empty() and shots.is_empty():
		return
	var sim = game.sim
	var now := maxf(0., (float(sim.tick) - 1. + alpha) / float(sim.rules.tick_rate))
	if sim.get("finished") == true:
		now = maxf(now, _time + dt)
	var elapsed := maxf(0., now - _time) if is_finite(_time) else dt
	_time = now
	var area: Rect2 = game._camera_rect().grow(2.)
	_stage().position = _cells(view.point(Vector2.ZERO), FLOOR_Y)
	_field.scale = Vector3.ONE * view.pixels(1.)
	var pending := {}
	for seq in sim.attack_sequences:
		if seq.kind in KINDS and seq.weapon.id == MODES[seq.kind] and seq.next_strike == 0:
			pending[seq.source_id] = seq
	var retained := {}
	for unit in units:
		var pos := display_position(unit, alpha)
		if not area.has_point(pos):
			# A grapple into view starts beyond the edge. Keep the cable and its
			# interpolation until the body arrives, even on the first frame.
			var incoming: Dictionary = entries.get(unit.id, {})
			if incoming.is_empty() or _time - incoming.jump_time >= Cable.DURATION or not area.has_point(unit.pos):
				continue
		if not game._unit_visible(unit):
			continue
		var entry := _ensure(unit, pos)
		if entry.is_empty():
			continue
		retained[unit.id] = true
		_move(entry, unit, pos, pending.get(unit.id, {}), game, elapsed, alpha)
	for id in entries.keys():
		var entry: Dictionary = entries[id]
		var age := INF
		if is_finite(entry.death_time):
			age = maxf(0., _time - entry.death_time)
			if age >= KINDS[entry.kind].DEATH_TIME or game._hidden_team(entry.team) or not area.has_point(entry.pos):
				_remove(id)
				continue
			entry.attack_age = INF
		elif not retained.has(id):
			_remove(id)
			continue
		_pose(entry, age)
	_flights(game, area, alpha)
