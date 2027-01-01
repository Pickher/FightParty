extends RefCounted
## A compact pose record survives camera culling. The grenade has its own
## lifetime so killing or boarding the shooter cannot recall a round.
const KIND := "expedition_demolisher"
const MODEL := "res://assets/models/expedition_demolisher/expedition_demolisher.glb"
const RIG := "res://scripts/visuals/assault/demolisher.gd"
const RoundFX := preload("res://scripts/visuals/assault/demolisher_round.gd")
const TILT := -atan2(7.,8.)
const FALL_TIME := 3.2
const CORRODED_AT := 2.6
var entries := {}
var _available := ResourceLoader.exists(MODEL)
var _motion := {}
var _fallen := {}
var _rounds := {}
var _effects := {}

func active() -> bool:
	return not entries.is_empty() or not _effects.is_empty()

func has_model(id: int) -> bool:
	return entries.has(id) and not _fallen.has(id)

func owns_projectile(p: Dictionary) -> bool:
	return _effects.has(p.id)

## Transfer a settled, eligible body once. The death event owns eligibility,
## independent of subsequent changes to the ground or camera.
func take_corroded(id: int) -> Dictionary:
	var body: Dictionary = _fallen.get(id,{})
	if not body.get("ready",false) or not body.corrode: return {}
	_fallen.erase(id)
	_remove(entries,id)
	return body

func _remove(nodes: Dictionary, id: int) -> void:
	if not nodes.has(id): return
	nodes[id].hide()
	nodes[id].queue_free()
	nodes.erase(id)

func reset() -> void:
	for nodes in [entries,_effects]:
		for id in nodes.keys(): _remove(nodes,id)
	_motion.clear()
	_fallen.clear()
	_rounds.clear()

# Preserve the projected bearing on the angled ground plane.
func _bearing(delta: Vector2) -> float:
	return atan2(delta.y/cos(TILT),delta.x)

# Interpolate the shortest turn from the bearing actually displayed. A new
# destination can interrupt this curve. No model or real-time clock is needed.
func _facing(pose: Dictionary, now: float) -> float:
	var blend := smoothstep(0.,.115,now-pose.turned)
	return lerp_angle(pose.previous,pose.heading,blend)

func _track(unit: Dictionary, tick: int, game) -> Dictionary:
	if not _motion.has(unit.id):
		_motion[unit.id] = {"pos":unit.prev,"travel":0.,"heading":0. if unit.team==0 else PI,
				"turned":-INF,"previous":0.,"lean":0.,"speed":0.,"stop":-INF,"coast":0.,
				"side":-1,"fired":-INF,"rate":1.,"team":unit.team}
	var pose: Dictionary = _motion[unit.id]
	# Only commit full steps. Frame interpolation is applied once, on display.
	if pose.pos!=unit.pos:
		pose.travel += pose.pos.distance_to(unit.pos)
		pose.pos = unit.pos
	var direction: Vector2 = unit.pos-unit.prev
	var target_id: int = unit.attack_target_id if unit.get("attack_phase")=="firing" else unit.get("locked_target_id",0)
	if direction.is_zero_approx() and target_id!=0:
		if target_id<0:
			direction = game.sim.base_pos(1-unit.team)-unit.pos
		else:
			var target: Dictionary = game.sim.by_id.get(target_id,{})
			if not target.is_empty() and game._unit_visible(target):
				direction = target.pos-unit.pos
	var rate := float(game.sim.rules.tick_rate)
	var now := float(tick-1)/rate
	var speed: float = unit.pos.distance_to(unit.prev)*rate
	if speed<=.0001 and pose.speed>.0001:
		pose.stop = now
		pose.coast = pose.speed
	pose.speed = speed
	if not direction.is_zero_approx() and now-pose.fired>.09:
		var heading := _bearing(direction)
		var delta := angle_difference(pose.heading,heading)
		if absf(delta)>.001:
			pose.previous = _facing(pose,now)
			pose.lean = clampf(-3.*angle_difference(pose.previous,heading),-1.,1.)
			pose.turned = now
			pose.heading = heading
	return pose

func _release(e: Dictionary, unit: Dictionary, native: Dictionary, game) -> void:
	var pose := _track(unit,game.sim.tick,game)
	# Only a real release consumes a side. Cancelled preparations never do.
	pose.side = -pose.side
	pose.fired = e.time
	pose.rate = maxf(.001,float(unit.get("attack_rate",1.)))
	pose.heading = _bearing(e.to-e.from)
	pose.turned = -INF
	pose.lean = 0.
	var weapon: Dictionary = game.sim.catalog[KIND].attack_modes[0]
	var flight: float = e.from.distance_to(e.to)/float(weapon.delivery.speed)
	_rounds[e.projectile_id] = {"source":e.source_id,"team":e.team,"at":e.time,
			"side":pose.side,"heading":pose.heading,"origin":e.from,"goal":e.to,"target":e.target_id,
			"native":native,"due":native.get("impact_time",e.time+flight),"cloaked":native.get("cloaked",false),
			"hit":e.target_id<0,"slow":false}

func observe(events: Array, before: Dictionary, game) -> void:
	if not _available: return
	var sim = game.sim
	for id in before:
		if before[id].get("kind")==KIND: _track(before[id],sim.tick-1,game)
	var native := {}
	var indexed := false
	for e in events:
		match e.type:
			"attack":
				if e.kind!=KIND or not e.has("projectile_id") or _rounds.has(e.projectile_id): continue
				var source: Dictionary = sim.by_id.get(e.source_id,before.get(e.source_id,{}))
				if source.is_empty() or not game._unit_visible(source,false): continue
				if not indexed:
					for p in sim.projectiles:
						if p.kind==KIND: native[p.id] = p
					indexed = true
				_release(e,source,native.get(e.projectile_id,{}),game)
			"attack_hit":
				if e.get("kind")!=KIND: continue
				# Direct hits have no projectile id or area_impact event. Match
				# exact arrival and victim. Bases skip this event altogether.
				for shot in _rounds.values():
					if shot.source!=e.source_id or shot.target!=e.id or not is_equal_approx(shot.due,e.time): continue
					var victim: Dictionary = sim.by_id.get(e.id,{})
					shot.hit = true
					var slow_ticks := ceili(float(sim.catalog[KIND].skills.on_hit_slow.duration)*float(sim.rules.tick_rate))
					shot.slow = int(victim.get("slow_until_tick",0))>=sim.tick+slow_ticks
					shot.goal = shot.native.get("goal",shot.goal)
					shot.native = {}
					break
			"point_defense_intercept":
				if _rounds.erase(e.projectile_id): _remove(_effects,e.projectile_id)
			"death","expired":
				var prior: Dictionary = before.get(e.id,sim.by_id.get(e.id,{}))
				if prior.get("kind")!=KIND or not game._unit_visible(prior):continue
				if not _motion.has(e.id):_track(prior,sim.tick-1,game)
				var pose: Dictionary = _motion[e.id]
				_motion.erase(e.id)
				if e.type!="death" or game._hidden_team(pose.team):continue
				var at := float(sim.tick-1)/float(sim.rules.tick_rate)
				var corrode: bool = e.get("death_style","")=="corrode"
				# Fire and all other deaths use the normal backplate rupture.
				_fallen[e.id] = {"id":e.id,"kind":KIND,"team":pose.team,"pos":e.pos,"at":at,
						"travel":pose.travel,"side":pose.side,"heading":_facing(pose,at),
						"corrode":corrode,"hold":sim.get("assimilation")!=null and sim.assimilation.corpses.has(e.id),"ready":false,
						"sludge_team":e.get("sludge_team",-1),"tick":e.get("tick",sim.tick)}

func _place(node: Node3D, center: Vector2, px: float, heading: float) -> void:
	var axes := Basis(Vector3.RIGHT,TILT)*Basis(Vector3.UP,-heading)
	node.transform = Transform3D(axes.scaled(Vector3.ONE*px),Vector3(center.x,0.,center.y))

func _actor(scene: Node3D, id: int, heading: float, pos: Vector2, view):
	if not entries.has(id):
		var body = load(RIG).new()
		scene.add_child(body)
		body.setup()
		entries[id] = body
	var actor = entries[id]
	_place(actor,view.point(pos),view.pixels(1.)/actor.CELLS_TO_METRES,heading)
	return actor

func sync(scene: Node3D, units: Array, game, view, alpha: float) -> void:
	if not _available: return
	if units.is_empty() and _motion.is_empty() and _fallen.is_empty() and _rounds.is_empty() and not active(): return
	var rate := float(game.sim.rules.tick_rate)
	var lag := (1.-alpha)/rate
	var now := (float(game.sim.tick-1)+alpha)/rate
	var bounds: Rect2 = game._camera_rect().grow(2.5)
	var live := {}
	var retained := {}
	for unit in units:
		var pose := _track(unit,game.sim.tick,game)
		live[unit.id] = pose
		var pos: Vector2 = unit.prev.lerp(unit.pos,alpha)
		if not bounds.has_point(pos) or not game._unit_visible(unit): continue
		retained[unit.id] = true
		var actor = _actor(scene,unit.id,_facing(pose,now),pos,view)
		var cell: float = actor.CELLS_TO_METRES
		var distance: float = maxf(0.,pose.travel-pos.distance_to(pose.pos))*cell
		var velocity: float = pose.speed*cell
		if velocity<=.0001:
			# Settle a raised boot into the firing stance without advancing travel.
			velocity = minf(2.6,pose.coast*cell)*(1.-smoothstep(0.,.117,now-pose.stop))
		var lean: float = pose.lean*(1.-smoothstep(0.,.18,now-pose.turned))
		var side: int = pose.side
		var shot: float = (now-pose.fired)*pose.rate
		if unit.get("attack_phase")=="firing" and not unit.get("attack_emitted",false) and shot>=.86:
			side = -side
			shot = -maxf(.0001,float(unit.attack_phase_left)+lag*float(unit.get("attack_rate",1.)))
		# The published end tick survives culling and is authoritative even if
		# the opening skill_used event happened outside the field of view.
		var stim_end := int(unit.get("stim_until_tick",0))
		var overload := -1.
		if stim_end>game.sim.tick:
			var duration: float = game.sim.catalog[KIND].skills.stimulant.duration
			overload = clampf(duration+now-float(stim_end-1)/rate,0.,duration)
		actor.sample(now,distance,velocity,side,shot,overload,-1.,false,lean)
	_motion = live
	for id in _fallen.keys():
		var pose: Dictionary = _fallen[id]
		var age: float = now-pose.at
		if pose.hold:
			# A reservation leaves the body on the ground. Only a completed
			# pickup freezes the expiry clock and hides it until drop-off.
			var body: Dictionary = game.sim.assimilation.corpses.get(id,{})
			if body.is_empty():
				_fallen.erase(id)
				continue
			if body.has("remaining_ticks"):
				pose.ready = false
				continue
			pose.pos = body.pos
		elif age>=FALL_TIME:
			_fallen.erase(id)
			continue
		var frozen: bool = pose.ready and entries.has(id)
		pose.ready = pose.hold and now>=pose.at+CORRODED_AT
		if not bounds.has_point(pose.pos) or game._hidden_team(pose.team): continue
		retained[id] = true
		var actor = _actor(scene,id,pose.heading,pose.pos,view)
		# Reproject every frame but only pose once after settling or re-entry.
		if pose.ready:
			if frozen: continue
			age = CORRODED_AT
		actor.sample(pose.at+age,pose.travel*actor.CELLS_TO_METRES,0.,pose.side,INF,-1.,age,pose.corrode)
	for id in entries.keys():
		if not retained.has(id): _remove(entries,id)
	_sync_rounds(scene,game,view,bounds,now)

func _sync_rounds(scene: Node3D, game, view, bounds: Rect2, now: float) -> void:
	for id in _rounds.keys():
		var shot: Dictionary = _rounds[id]
		if now>=shot.due+(RoundFX.LIFE if shot.hit else 0.):
			_remove(_effects,id)
			_rounds.erase(id)
			continue
		var goal: Vector2 = shot.native.get("goal",shot.goal)
		var source: Dictionary = game.sim.by_id.get(shot.source,{})
		var hidden: bool = shot.cloaked and shot.team!=0 if source.is_empty() else not game._unit_visible(source,false)
		if hidden or game._hidden_team(shot.team) or not bounds.intersects(Rect2(shot.origin,Vector2.ZERO).expand(goal).grow(1.)):
			_remove(_effects,id)
			continue
		if not shot.has("start"):
			var rig = load(RIG)
			shot.cell = rig.CELLS_TO_METRES
			shot.start = Basis(Vector3.UP,-shot.heading)*rig.launch_point(shot.side)
		if not _effects.has(id):
			var round_fx := RoundFX.new()
			scene.add_child(round_fx)
			round_fx.setup()
			_effects[id] = round_fx
		var fx: RoundFX = _effects[id]
		_place(fx,view.point(shot.origin),view.pixels(1.)/shot.cell,0.)
		var delta: Vector2 = goal-shot.origin
		var end := Vector3(delta.x,0.,delta.y/cos(TILT))*float(shot.cell)
		fx.sample(now-shot.at,shot.start,end,shot.due-shot.at,shot.hit,shot.slow)
