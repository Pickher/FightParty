extends RefCounted
## Battle presentation. Keep the launcher, rounds and ground wreck independent:
## a transport can take the launcher away while the missiles are in flight.
const KIND := "expedition_breaker"
const MODE := "storm_missiles"
const RIG := "res://scripts/visuals/assault/breaker.gd"
const Pod := preload("res://scripts/visuals/assault/breaker_pod.gd")
const Salvo := preload("res://scripts/visuals/assault/breaker_salvo.gd")
const Flight := preload("res://scripts/skills/services/projectile_service.gd")
const TILT := -atan2(7.,8.)
var entries := {}
var volleys := {}
var _motion := {}
var _rounds := {}
var _by_projectile := {}
var _wrecks := {}
var _debris := {}

func active() -> bool:
	return not entries.is_empty() or not volleys.is_empty() or not _debris.is_empty()

func has_model(id: int) -> bool:
	return entries.has(id)

func owns_projectile(projectile: Dictionary) -> bool:
	return volleys.has(projectile.source_id) and _by_projectile.has(projectile.id)

func _remove(nodes: Dictionary, id: int) -> void:
	if not nodes.has(id): return
	nodes[id].hide()
	nodes[id].queue_free()
	nodes.erase(id)

func reset() -> void:
	for nodes in [entries,volleys,_debris]:
		for id in nodes.keys(): _remove(nodes,id)
	_motion.clear()
	_rounds.clear()
	_by_projectile.clear()
	_wrecks.clear()

func observe(events: Array, before: Dictionary, game) -> void:
	var native := {}
	var indexed := false
	for e in events:
		match e.type:
			"attack":
				if e.kind!=KIND or e.get("mode")!=MODE: continue
				var source: Dictionary = game.sim.by_id.get(e.source_id,before.get(e.source_id,{}))
				# An anonymous round may be the hit that reveals its team.
				# Keep the event, but only draw the 3D effect after revelation.
				if source.is_empty() or not game._unit_visible(source,false): continue
				if not indexed:
					for p in game.sim.projectiles:
						if p.kind==KIND: native[p.id] = p
					indexed = true
				_release(e,source,native.get(e.projectile_id,{}),game.sim)
			"attack_hit":
				if e.get("kind")!=KIND or e.get("mode")!=MODE: continue
				for shot in _rounds.get(e.source_id,[]):
					if shot.strike==e.strike and shot.target==e.id and not shot.blocked:
						shot.hit = true
						shot.due = e.time
						break
			"point_defense_intercept":
				if _by_projectile.has(e.projectile_id):
					_by_projectile[e.projectile_id].blocked = true
			"death":
				var old: Dictionary = before.get(e.id,{})
				if old.get("kind")!=KIND or game._hidden_team(old.team): continue
				var heading: float = _motion.get(e.id,{}).get("heading",0. if old.team==0 else PI)
				_wrecks[e.id] = {"at":float(game.sim.tick-1)/float(game.sim.rules.tick_rate),
						"pos":e.pos,"team":old.team,"heading":heading}

func _release(e: Dictionary, source: Dictionary, native: Dictionary, sim) -> void:
	var fraction := clampf(float(e.time)*float(sim.rules.tick_rate)-float(sim.tick-1),0.,1.)
	var center: Vector2 = source.prev.lerp(source.pos,fraction)
	var axis: Vector2 = source.get("salvo_heading",Vector2.ZERO)
	if axis.is_zero_approx(): axis = center.direction_to(e.to)
	var side := int(source.get("salvo_side",0))
	if side==0: side = -1 if axis.cross(e.from-center)<0. else 1
	var muzzle := Vector3(-side*Pod.CENTER.x,Pod.CENTER.y,0.)+Pod.socket(e.strike,-side)
	var offset := Basis(Vector3.UP,PI*.5-axis.angle())*muzzle
	# Very close shots may already have left the projectile list this tick.
	var due: float
	if native.is_empty():
		var delivery: Dictionary = sim.catalog[KIND].attack_modes[0].delivery
		due = e.time+Flight.flight_seconds(delivery,e.from.distance_to(e.to))
	else:
		due = native.impact_time
	# Tracking updates native.goal in place. All visual fields stay on this copy.
	var shot := {"id":e.projectile_id,"at":e.time,"due":due,"native":native,
			"team":e.team,"center":center,"offset":offset,"goal":e.to,"target":e.target_id,
			"bank":0 if side<0 else 1,"strike":e.strike,"blocked":false,"hit":e.target_id<0}
	if not _rounds.has(e.source_id): _rounds[e.source_id] = []
	_rounds[e.source_id].append(shot)
	_by_projectile[shot.id] = shot

func _ages(unit: Dictionary, actor, now: float) -> Vector2:
	var ages := Vector2(-1.,-1.)
	var ready: Array = unit.get("skill_states",{}).get("alternating_pods",{}).get("ready_at",[])
	var duration: float = actor.shots*actor.interval
	for bank in ready.size():
		if ready[bank]>now:
			ages[bank] = duration+actor.reload_seconds+now-ready[bank]
	# ready_at advances on every shot. Only close the shutter after the
	# final release, and never show a cell as empty ahead of interpolation.
	var sampled := [false,false]
	var rounds: Array = _rounds.get(unit.id,[])
	for i in range(rounds.size()-1,-1,-1):
		var shot: Dictionary = rounds[i]
		var bank: int = shot.bank
		if sampled[bank]: continue
		ages[bank] = -1.
		if now<shot.at: continue
		sampled[bank] = true
		var elapsed: float = now-shot.at
		if shot.strike+1==actor.shots or (unit.attack_phase!="firing" and elapsed>actor.interval):
			ages[bank] = duration+elapsed
		else:
			ages[bank] = (shot.strike+1)*actor.interval+minf(elapsed,actor.interval-.00001)
	return ages

func _place(actor: Node3D, screen: Vector2, px: float, heading := PI*.5) -> void:
	var orientation := Basis(Vector3.RIGHT,TILT)*Basis(Vector3.UP,PI*.5-heading)
	actor.transform = Transform3D(orientation.scaled(Vector3.ONE*px),Vector3(screen.x,0.,screen.y))

func sync(scene: Node3D, units: Array, game, view, alpha: float) -> void:
	if units.is_empty() and not active() and _rounds.is_empty() and _wrecks.is_empty(): return
	var rate := float(game.sim.rules.tick_rate)
	var now := (float(game.sim.tick)-1.+alpha)/rate
	var bounds: Rect2 = game._camera_rect().grow(2.6)
	var stats: Dictionary = game.sim.catalog[KIND]
	var cell := 4./float(stats.size[0])
	var px: float = view.pixels(1.)/cell
	var retained := {}
	for unit in units:
		var pos: Vector2 = unit.prev.lerp(unit.pos,alpha)
		if not bounds.has_point(pos) or not game._unit_visible(unit): continue
		retained[unit.id] = true
		var heading: float = view._front_heading(unit,pos)
		if not entries.has(unit.id):
			var actor = load(RIG).new()
			scene.add_child(actor)
			actor.setup(stats,false)
			entries[unit.id] = actor
			_motion[unit.id] = {"heading":heading,"turn":0.,"speed":0.,"brake":INF,"distance":0.,"pos":pos}
		var motion: Dictionary = _motion[unit.id]
		var speed: float = unit.prev.distance_to(unit.pos)*rate*cell
		if speed<.01 and unit.attack_phase!="firing" and unit.locked_target_id==0:
			heading = motion.heading
		if speed<.1 and motion.speed>.5: motion.brake = now
		motion.distance += pos.distance_to(motion.pos)*cell
		motion.pos = pos
		motion.speed = speed
		motion.turn += angle_difference(heading,motion.heading)
		motion.heading = heading
		var vehicle = entries[unit.id]
		_place(vehicle,view.point(pos),px,heading)
		vehicle.sample(now,motion.distance,speed,motion.turn,_ages(unit,vehicle,now),Vector3.INF,now-motion.brake)
	for id in entries.keys():
		if not retained.has(id):
			_remove(entries,id)
			_motion.erase(id)
	_sync_rounds(scene,game,view,bounds,now,stats,cell,px)
	for id in _wrecks.keys():
		var wreck: Dictionary = _wrecks[id]
		var age: float = now-wreck.at
		if age>=3.2 or not bounds.has_point(wreck.pos) or game._hidden_team(wreck.team):
			_remove(_debris,id)
			if age>=3.2: _wrecks.erase(id)
			continue
		if not _debris.has(id):
			var pieces = load(RIG).Wreck.new()
			scene.add_child(pieces)
			pieces.setup()
			_debris[id] = pieces
		_place(_debris[id],view.point(wreck.pos),px,wreck.heading)
		_debris[id].sample(age)

func _local(delta: Vector2, cell: float) -> Vector3:
	return Vector3(delta.x,0.,delta.y/cos(TILT))*cell

func _sync_rounds(scene: Node3D, game, view, bounds: Rect2, now: float, stats: Dictionary, cell: float, px: float) -> void:
	for id in _rounds.keys():
		var rounds: Array = _rounds[id]
		for i in range(rounds.size()-1,-1,-1):
			if now>rounds[i].due+Salvo.TAIL:
				_by_projectile.erase(rounds[i].id)
				rounds.remove_at(i)
		if rounds.is_empty():
			_remove(volleys,id)
			_rounds.erase(id)
			continue
		var origin: Vector2 = rounds[0].center
		var source = game.sim.by_id.get(id)
		if not bounds.grow(8.).has_point(origin) or game._hidden_team(rounds[0].team) or (source!=null and not game._unit_visible(source)):
			_remove(volleys,id)
			continue
		if not volleys.has(id):
			var volley := Salvo.new()
			scene.add_child(volley)
			volley.setup(stats.attack_modes[0],stats.skills.alternating_pods.reload_seconds,cell)
			volleys[id] = volley
		_place(volleys[id],view.point(origin),px)
		for shot in rounds:
			shot.start = _local(shot.center-origin,cell)+shot.offset
			shot.end_point = _local(shot.native.get("goal",shot.goal)-origin,cell)+Vector3.UP*.35
		volleys[id].sample_live(rounds,now)
