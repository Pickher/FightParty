extends RefCounted
## Cell-space rendering only. Both weapons use the attack clock, while the
## host has no weapon and is driven by the birth ticks of its actual children.
const Ship = preload("res://scripts/visuals/mothership_actor.gd")
const Host = preload("res://scripts/visuals/tunneler_actor.gd")
const Bug = preload("res://scripts/visuals/locust_actor.gd")
const Emerge = preload("res://scripts/visuals/locust_emergence.gd")
const Field = preload("res://scripts/visuals/purifier_field.gd")
const Volley = preload("res://scripts/visuals/fleet_volley.gd")
const KINDS := {"mothership":Ship, "tunneler":Host, "locust":Bug}
const LIMIT := {"mothership":4, "tunneler":24, "locust":48}
const WEAPONS := {"purifier_beams":"mothership", "purifier_salvo":"mothership", "locust_spit":"locust"}
const MAX_DYING := 18
const MAX_SHOTS := 96
const FLOOR_Y := -100.
var scene: Node3D
var entries := {}
var shots := {}
var _live := {}
var _dying := []
var _claimed := {}
var _stage: Node3D
var _fx: Volley
var _time := -INF


func active() -> bool:
	return not entries.is_empty() or not shots.is_empty()


func has_model(id: int) -> bool:
	return entries.has(id) and entries[id].death == INF


func owns_effect(event: Dictionary) -> bool:
	return event.get("kind") in KINDS and _claimed.has(event)


func owns_projectile(projectile: Dictionary) -> bool:
	return projectile.kind in KINDS and shots.has(projectile.id)


func reset() -> void:
	if is_instance_valid(_stage):
		_stage.hide()
		_stage.queue_free()
	_stage = null
	_fx = null
	entries.clear()
	shots.clear()
	_live.clear()
	_dying.clear()
	_claimed.clear()
	_time = -INF


static func _cells(pos: Vector2, y: float = 0.) -> Vector3:
	return Vector3(pos.x,y,pos.y)


func _ensure(unit: Dictionary, pos: Vector2) -> Dictionary:
	var kind: String = unit.kind
	if entries.has(unit.id):
		return entries[unit.id]
	if _live.get(kind,0) >= LIMIT[kind]:
		return {}
	if not _stage:
		_stage = Node3D.new()
		scene.add_child(_stage)
	var actor = KINDS[kind].new()
	_stage.add_child(actor)
	actor.setup(unit.id)
	var motion: Vector2 = unit.pos - unit.get("prev", unit.pos)
	var facing := motion.angle() if not motion.is_zero_approx() else (0. if unit.team == 0 else PI)
	var entry := {"actor":actor,"kind":kind,"team":unit.team,"pos":pos,"heading":facing,
			"turn":0.,"moving":0.,"distance":0.,"death":INF,"expired":false,
			"fire":-INF,"beam":-INF,"index":0,"summon":-INF,"jump":-INF,"side":0}
	entries[unit.id] = entry
	_live[kind] = _live.get(kind,0)+1
	return entry


func _remove(id: int) -> void:
	var entry: Dictionary = entries[id]
	if is_finite(entry.death):
		_dying.erase(id)
	else:
		_live[entry.kind] -= 1
	entry.actor.hide()
	entry.actor.queue_free()
	entries.erase(id)


func _death(event: Dictionary, before: Dictionary, game, area: Rect2, end: float) -> void:
	var old: Dictionary = before.get(event.id,{})
	if not old.get("kind") in KINDS:
		return
	var pos: Vector2 = event.get("pos",old.pos)
	if not area.has_point(pos) or not game._unit_visible(old.merged({"pos":pos},true)):
		return
	var entry := _ensure(old,pos)
	if entry.is_empty() or is_finite(entry.death):
		return
	if _dying.size() >= MAX_DYING:
		_remove(_dying.front())
	_dying.append(event.id)
	_live[entry.kind] -= 1
	entry.death = end
	entry.expired = event.type == "expired"
	entry.pos = pos
	entry.actor.visible = true
	if entry.kind == "locust":
		entry.actor.transform = Transform3D.IDENTITY
		entry.jump = -INF


func _launch(event: Dictionary, native: Dictionary, before: Dictionary, game) -> void:
	var sim = game.sim
	var source: Dictionary = sim.by_id.get(event.source_id, before.get(event.source_id,{}))
	var target: Dictionary = sim.by_id.get(event.target_id, before.get(event.target_id,{}))
	if source.is_empty() or not game._unit_visible(source):
		return
	if not target.is_empty() and not game._unit_visible(target):
		return
	var entry := _ensure(source,event.from)
	if entry.is_empty() or is_finite(entry.death):
		return
	var start: float = event.time
	var origin := _cells(event.from)
	var beam: bool = event.mode == "purifier_beams"
	if beam:
		entry.beam = start
	else:
		entry.fire = start
		entry.index = event.strike
	if event.kind == "mothership":
		# Aiming is independent of the hull's course and of the other weapon.
		entry.actor.sample(start,entry.heading,entry.moving,entry.turn,start-entry.beam,start-entry.fire,entry.index)
		origin += entry.actor.beam_port(event.strike) if beam else entry.actor.salvo_port(event.strike)
	else:
		entry.heading = event.from.angle_to_point(event.to)
		entry.turn = 0.
		entry.moving = 0.
		# In melee range the first spit can precede the usual release.
		# Let the projectile leave the opening sac without skipping the jump.
		entry.jump = minf(entry.jump,start)
		var flight := _place_bug(entry,origin,start)
		entry.actor.sample(start,entry.heading,entry.distance,0.,0.,flight,0.)
		origin = entry.actor.transform * entry.actor.mouth_port()
	var due: float = native.get("impact_time",start)
	if event.projectile and native.is_empty():
		# Short flights can be entirely contained in a single tick.
		for mode in sim.catalog[event.kind].attack_modes:
			if mode.id == event.mode:
				due += event.from.distance_to(event.to) / float(mode.delivery.speed)
				break
	shots[event.projectile_id] = {"start":start,"due":due,"source":event.source_id,"team":event.team,
			"mode":event.mode,"index":event.strike,"origin":origin,"target":event.target_id,
			"air":sim.catalog.get(target.get("kind"),{}).get("layer") == "air",
			"goal":event.to,"native":native,"hit":event.target_id < 0}
	_claimed[event] = true


func observe(events: Array, before: Dictionary, game) -> void:
	_claimed.clear()
	var sim = game.sim
	var end := float(sim.tick)/float(sim.rules.tick_rate)
	var area: Rect2 = game._camera_rect().grow(2.3)
	var native = null
	for event in events:
		match event.type:
			"attack":
				if WEAPONS.get(event.get("mode")) != event.kind or shots.size() >= MAX_SHOTS:
					continue
				if not area.has_point(event.from):
					continue
				if event.projectile and native == null:
					native = {}
					for item in sim.projectiles:
						if item.kind in KINDS:
							native[item.id] = item
				_launch(event,native.get(event.projectile_id,{}) if event.projectile else {},before,game)
			"attack_hit":
				if event.get("mode") not in WEAPONS:
					continue
				for shot in shots.values():
					if shot.source == event.source_id and shot.target == event.id and shot.mode == event.mode \
							and shot.index == event.strike and absf(shot.due-event.time) < .0001:
						shot.hit = true
						break
			"point_defense_intercept":
				shots.erase(event.projectile_id)
			"expired", "death":
				_death(event,before,game,area,end)


func _flights(game, alpha: float, height: float) -> void:
	if not _fx:
		if shots.is_empty():
			return
		_fx = Volley.new()
		_stage.add_child(_fx)
		_fx.setup(MAX_SHOTS*Volley.MAX_PARTS)
	_fx.begin()
	for id in shots.keys():
		var shot: Dictionary = shots[id]
		var age: float = _time-shot.start
		var beam: bool = shot.mode == "purifier_beams"
		var tail := Volley.BEAM_TIME if beam else Volley.HIT_TIME
		if game._hidden_team(shot.team) or _time >= shot.due + (tail if shot.hit else 0.):
			shots.erase(id)
			continue
		if age < 0.:
			continue
		var target: Dictionary = game.sim.by_id.get(shot.target,{})
		if not target.is_empty() and not game._unit_visible(target):
			shots.erase(id)
			continue
		var point: Vector2 = shot.native.get("goal",shot.goal)
		if not target.is_empty() and _time < shot.due:
			var f := clampf(shot.due*game.sim.rules.tick_rate-game.sim.tick+1.,.00001,1.)
			point = target.prev.lerp(point,minf(1.,alpha/f))
		var goal := _cells(point,height if shot.air else (.26 if shot.mode=="locust_spit" else .48))
		var origin: Vector3 = shot.origin
		if shot.mode != "locust_spit":
			origin.y += height
		if beam:
			if has_model(shot.source):
				var ship = entries[shot.source].actor
				origin = ship.position + ship.beam_port(shot.index)
			_fx.beam(origin,goal,age)
		else:
			_fx.bolt(origin,goal,age,shot.due-shot.start,shot.mode=="locust_spit",id)
	_fx.finish()


func _move(entry: Dictionary, unit: Dictionary, pos: Vector2, dt: float) -> void:
	var step: Vector2 = unit.pos - unit.prev
	var walking := step.length_squared() > .000001
	entry.team = unit.team
	entry.distance += pos.distance_to(entry.pos)
	entry.pos = pos
	var attacking: bool = entry.kind == "locust" and _time-entry.fire < .18
	var angle: float = step.angle() if walking and not attacking else entry.heading
	var change := angle_difference(entry.heading,angle)
	var speed := 2.4 if entry.kind == "mothership" else (8. if entry.kind == "tunneler" else 15.)
	entry.turn = move_toward(entry.turn,clampf(change*1.45,-1.,1.),dt*7.)
	entry.heading = rotate_toward(entry.heading,angle,dt*speed)
	entry.moving = move_toward(entry.moving,1. if walking and not attacking else 0.,dt*9.)


# Summons have no attack event. Resolve each pair once, after both their host
# and their ground positions are known. Assign opposite ports even at a wall.
func _link(children: Array, retained: Dictionary, rate: float) -> void:
	var used := {}
	for child in children:
		var owner: int = child.owner_id
		if not retained.has(owner) or entries[owner].kind != "tunneler":
			continue
		var host: Dictionary = entries[owner]
		var bug: Dictionary = entries[child.id]
		var start: float = child.born/rate
		if is_finite(bug.fire):
			continue
		var offset: Vector2 = bug.pos-host.pos
		var axis := Vector2.from_angle(host.heading-PI*.5)
		var side := 1 if offset.dot(axis) >= 0. else -1
		if used.has(owner):
			side = -used[owner]
		used[owner] = side
		host.summon = start
		bug.side = side
		bug.owner = owner
		bug.jump = start+Emerge.release(side)
		bug.heading = host.heading
		bug.launch_heading = host.heading


func _place_bug(entry: Dictionary, goal: Vector3, at: float) -> float:
	var actor = entry.actor
	var flight: float = at-entry.jump
	if flight < Emerge.JUMP_TIME and not entry.has("origin"):
		if not has_model(entry.owner):
			entry.jump = -INF
			flight = INF
		else:
			var host = entries[entry.owner].actor
			# Freeze the vent position at takeoff, not while the host walks away.
			var port: Vector3 = host.position + host.hatch_port(entry.side)
			if flight >= 0.:
				entry.origin = port
			else:
				actor.position = port
				actor.hide()
				return flight
	if flight < Emerge.JUMP_TIME:
		Emerge.place(actor,entry.origin,goal,entry.launch_heading,entry.side,flight)
	else:
		actor.visible = true
		actor.transform = Transform3D(Basis.IDENTITY,goal)
	return flight


func display_position(unit: Dictionary, alpha: float) -> Vector2:
	if has_model(unit.id):
		var p: Vector3 = entries[unit.id].actor.position
		return Vector2(p.x,p.z)
	return unit.prev.lerp(unit.pos,alpha)


func sync(units: Array, game, view, dt: float, alpha: float) -> void:
	if units.is_empty() and not active():
		return
	var sim = game.sim
	var rate := float(sim.rules.tick_rate)
	var now := maxf(0.,(float(sim.tick)-1.+alpha)/rate)
	if sim.get("finished") == true:
		now = maxf(now,_time+dt)
	var elapsed := maxf(.0,now-_time) if is_finite(_time) else dt
	_time = now
	var area: Rect2 = game._camera_rect().grow(2.3)
	var retained := {}
	var children := []
	for unit in units:
		var pos: Vector2 = unit.prev.lerp(unit.pos,alpha)
		if not area.has_point(pos) or not game._unit_visible(unit):
			continue
		var entry := _ensure(unit,pos)
		if entry.is_empty():
			continue
		retained[unit.id] = true
		_move(entry,unit,pos,elapsed)
		if unit.kind == "locust" and entry.side == 0 and unit.get("owner_id",0) \
				and unit.has("born") and now-unit.born/rate < Emerge.release(-1):
			children.append(unit)
	if not _stage:
		return
	_stage.position = _cells(view.point(Vector2.ZERO),FLOOR_Y)
	_stage.scale = Vector3.ONE*view.pixels(1.)
	var height := 1.35-FLOOR_Y/_stage.scale.y
	if not children.is_empty():
		_link(children,retained,rate)
	var bugs := []
	for id in entries.keys():
		var entry: Dictionary = entries[id]
		var age := INF
		if is_finite(entry.death):
			age = maxf(0.,_time-entry.death)
			if age >= KINDS[entry.kind].DEATH_TIME or game._hidden_team(entry.team) or not area.has_point(entry.pos):
				_remove(id)
				continue
		elif not retained.has(id):
			_remove(id)
			continue
		var actor = entry.actor
		match entry.kind:
			"mothership":
				actor.position = _cells(entry.pos,height)
				actor.sample(now,entry.heading,entry.moving,entry.turn,now-entry.beam,now-entry.fire,entry.index,age)
				if not entry.has("field"):
					var field := Field.new()
					actor.add_child(field)
					field.setup(sim.catalog.mothership.skills.cloaking_field.radius)
					entry.field = field
				entry.field.position.y = .012-height
				entry.field.visible = not is_finite(age)
				entry.field.sample(now)
			"tunneler":
				actor.position = _cells(entry.pos)
				actor.sample(now,entry.heading,entry.distance,entry.moving,entry.turn,now-entry.summon,age)
			"locust":
				bugs.append(entry)
	# Sample the actual swollen vents before placing either locust. Dictionary
	# insertion order can differ from spawn order when the camera moves.
	for entry in bugs:
		var flight := _place_bug(entry,_cells(entry.pos),now)
		if flight >= 0.:
			var age := maxf(0.,now-entry.death) if is_finite(entry.death) else INF
			entry.actor.sample(now,entry.heading,entry.distance,entry.moving,entry.turn,
					flight,now-entry.fire,age,entry.expired)
	_flights(game,alpha,height)
