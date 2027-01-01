extends RefCounted
## The crew and the shells have different lifetimes. Keep only pose data
## outside the camera, including during a partially completed deployment.
const KIND := "expedition_flak"
const MODEL := "res://assets/models/expedition_siege/expedition_siege.glb"
const RIG := "res://scripts/visuals/assault/siege.gd"
const Shot := preload("res://scripts/visuals/assault/siege_fx.gd")
const TILT := -atan2(7.,8.)
const WRECK_TIME := 4.45
var _available := ResourceLoader.exists(MODEL)
var entries := {}
var _motion := {}
var _fallen := {}
var _rounds := {}
var _effects := {}

func has_model(id: int) -> bool:
	return entries.has(id) and not _fallen.has(id)

func active() -> bool:
	return not entries.is_empty() or not _effects.is_empty()

func owns_projectile(p: Dictionary) -> bool:
	return _effects.has(p.id)

func owns_impact(event: Dictionary) -> bool:
	for id in _effects:
		var shot: Dictionary = _rounds[id]
		if shot.source == event.source_id and shot.hit and is_equal_approx(shot.due,event.time):
			return true
	return false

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

# Pose history is measured in grid cells and seconds, independent of zoom.
# Both the pre-step snapshot and the render pass can visit the same endpoint.
func _track(unit: Dictionary, tick: int, game) -> Dictionary:
	var rate := float(game.sim.rules.tick_rate)
	if not _motion.has(unit.id):
		_motion[unit.id] = {"pos":unit.prev,"heading":0. if unit.team==0 else PI,"travel":0.,
				"turn":0.,"steer":0.,"phase":"mobile","until":0.,"pack_from":1.,"loaded":INF,
				"fired":INF,"goal":Vector2.INF,"aim":Vector2.INF,"team":unit.team}
	var pose: Dictionary = _motion[unit.id]
	var delta: Vector2 = unit.pos-unit.prev
	if pose.pos != unit.pos:
		pose.travel += pose.pos.distance_to(unit.pos)
		pose.pos = unit.pos
		if not delta.is_zero_approx():
			var heading := atan2(delta.y/cos(TILT),delta.x)
			var turn := angle_difference(pose.heading,heading)
			pose.turn -= turn
			pose.steer = clampf(-turn*rate*.23,-.42,.42)
			pose.heading = heading
	elif delta.is_zero_approx():
		pose.steer = 0.
	var until := float(unit.siege_until_tick)/rate
	if pose.phase != unit.siege_state:
		var now := tick/rate
		if unit.siege_state == "packing":
			pose.pack_from = 1.
			if pose.phase == "deploying":
				# Use the actual reversal tick, even when several ticks precede a draw.
				var config: Dictionary = game.sim.catalog[KIND].skills.deployment
				var start := until-ceilf(config.pack_seconds*rate)/rate
				pose.pack_from = clampf(1.-(pose.until-start)/float(config.deploy_seconds),0.,1.)
		pose.phase = unit.siege_state
		pose.loaded = now if pose.phase == "deployed" else INF
		if pose.phase != "deployed": pose.fired = INF
		if pose.phase == "mobile": pose.aim = Vector2.INF
	pose.until = until
	var target_id: int = unit.attack_target_id if unit.attack_phase=="firing" else unit.locked_target_id
	if target_id>0:
		var target: Dictionary = game.sim.by_id.get(target_id,{})
		if not target.is_empty() and game._unit_visible(target): pose.aim = target.pos
	return pose

func observe(events: Array, before: Dictionary, game) -> void:
	if not _available: return
	var sim = game.sim
	var native_rounds := {}
	var indexed := false
	for id in before:
		var old: Dictionary = before[id]
		if old.get("kind")==KIND: _track(old,sim.tick-1,game)
	for e in events:
		match e.type:
			"attack":
				if e.kind!=KIND or not e.has("projectile_id"): continue
				var source: Dictionary = sim.by_id.get(e.source_id,before.get(e.source_id,{}))
				if source.is_empty() or not game._unit_visible(source,false): continue
				var pose := _track(source,sim.tick,game)
				pose.fired = e.time
				pose.goal = e.to
				pose.aim = e.to
				# Tracking updates the native goal in place. Never write to it.
				if not indexed:
					for projectile in sim.projectiles:
						if projectile.kind==KIND: native_rounds[projectile.id] = projectile
					indexed = true
				var native: Dictionary = native_rounds.get(e.projectile_id,{})
				var weapon: Dictionary = sim.catalog[KIND].attack_modes[0]
				var travel: float = e.from.distance_to(e.to)/float(weapon.delivery.speed)
				_rounds[e.projectile_id] = {"source":e.source_id,"team":e.team,"at":e.time,
						"origin":e.from,"goal":e.to,"native":native,"hit":false,"cloaked":native.get("cloaked",false),
						"due":native.get("impact_time",e.time+travel),"air":weapon.target_layers==["air"]}
			"point_defense_intercept":
				if _rounds.erase(e.projectile_id): _remove(_effects,e.projectile_id)
			"area_impact":
				if e.get("kind")!=KIND: continue
				for shot in _rounds.values():
					if shot.source==e.source_id and is_equal_approx(shot.due,e.time):
						shot.hit = true
						shot.native = {"goal":e.to}
						break
			"death","expired":
				# 首次接敌当步阵亡时，步前可能还没有可见快照。
				var prior: Dictionary = before.get(e.id,sim.by_id.get(e.id,{}))
				if prior.get("kind")!=KIND or not game._unit_visible(prior):continue
				if not _motion.has(e.id):_track(prior,sim.tick-1,game)
				var pose: Dictionary = _motion[e.id]
				_motion.erase(e.id)
				if e.type!="death" or game._hidden_team(pose.team):continue
				pose.at = float(sim.tick-1)/float(sim.rules.tick_rate)
				pose.pos = e.pos
				pose.hold = sim.get("assimilation")!=null and sim.assimilation.corpses.has(e.id)
				pose.burn = e.get("death_style","")=="burn"
				_fallen[e.id] = pose

func _place(node: Node3D, point: Vector2, px: float, heading := 0.) -> void:
	var axes := Basis(Vector3.RIGHT,TILT)*Basis(Vector3.UP,-heading)
	node.transform = Transform3D(axes.scaled(Vector3.ONE*px),Vector3(point.x,0.,point.y))

# Undo the projected ground-plane foreshortening so end points stay on the
# actual grid target in every direction, even for a diagonal firing line.
func _offset(delta: Vector2, cell: float) -> Vector3:
	return Vector3(delta.x,0.,delta.y/cos(TILT))*cell

func _sample(scene: Node3D, view, stats: Dictionary, id: int, pose: Dictionary,
		pos: Vector2, now: float, speed: float) -> void:
	if not entries.has(id):
		var actor = load(RIG).new()
		scene.add_child(actor)
		actor.setup(stats,true)
		entries[id] = actor
	var actor = entries[id]
	var cell: float = actor.CELLS_TO_METRES
	_place(actor,view.point(pos),view.pixels(1.)/cell,pose.heading)
	var stamp: float = pose.get("at",now)
	var extension: float = actor.extension(pose.phase,pose.until-stamp,pose.pack_from)
	var distance: float = maxf(0.,pose.travel-pos.distance_to(pose.pos))*cell
	var inverse_yaw := Basis(Vector3.UP,pose.heading)
	var aim := Vector3(14.,0.,0.)
	if pose.aim.is_finite(): aim = inverse_yaw*_offset(pose.aim-pos,cell)
	var shot_age: float = stamp-pose.fired
	var goal := inverse_yaw*_offset(pose.goal-pos,cell) if shot_age>=0. else aim
	var death_age: float = now-stamp if pose.has("at") else -1.
	if death_age>=0. and shot_age>=1.95: goal = aim
	var style: int = actor.Death.FIRE if pose.get("burn",false) else actor.Death.IMPACT
	if pose.get("hold",false):style = actor.Death.ASSIMILATION
	actor.sample(now,distance,speed*cell,extension,goal,shot_age,death_age,pose.turn,
			aim,10.,pose.steer,stamp-pose.loaded,style)

func sync(scene: Node3D, units: Array, game, view, alpha: float) -> void:
	if units.is_empty() and _motion.is_empty() and _fallen.is_empty() and _rounds.is_empty() and not active(): return
	if not _available: return
	var rate := float(game.sim.rules.tick_rate)
	var now := (float(game.sim.tick)-1.+alpha)/rate
	var bounds: Rect2 = game._camera_rect().grow(3.)
	var stats: Dictionary = game.sim.catalog[KIND]
	var live := {}
	var retained := {}
	for unit in units:
		var pose := _track(unit,game.sim.tick,game)
		live[unit.id] = pose
		var pos: Vector2 = unit.prev.lerp(unit.pos,alpha)
		if not bounds.has_point(pos) or not game._unit_visible(unit): continue
		retained[unit.id] = true
		_sample(scene,view,stats,unit.id,pose,pos,now,unit.prev.distance_to(unit.pos)*rate)
	_motion = live
	for id in _fallen.keys():
		var pose: Dictionary = _fallen[id]
		if pose.hold:
			var body: Dictionary = game.sim.assimilation.corpses.get(id,{})
			if body.is_empty():
				_fallen.erase(id)
				continue
			if body.has("remaining_ticks"):continue
			pose.pos = body.pos
		elif now-pose.at>=WRECK_TIME:
			_fallen.erase(id)
			continue
		if not bounds.has_point(pose.pos) or game._hidden_team(pose.team): continue
		retained[id] = true
		_sample(scene,view,stats,id,pose,pose.pos,now,0.)
	for id in entries.keys():
		if not retained.has(id): _remove(entries,id)
	_sync_shots(scene,game,view,bounds,now)

func _sync_shots(scene: Node3D, game, view, bounds: Rect2, now: float) -> void:
	for id in _rounds.keys():
		var shot: Dictionary = _rounds[id]
		if now>=shot.due+Shot.LIFE:
			_remove(_effects,id)
			_rounds.erase(id)
			continue
		var target: Vector2 = shot.native.get("goal",shot.goal)
		var source: Dictionary = game.sim.by_id.get(shot.source,{})
		var hidden: bool = shot.cloaked and shot.team!=0 if source.is_empty() else not game._unit_visible(source,false)
		if hidden or game._hidden_team(shot.team) \
				or not bounds.intersects(Rect2(shot.origin,Vector2.ZERO).expand(target).grow(4.)):
			_remove(_effects,id)
			continue
		if not shot.has("muzzle"):
			var rig = load(RIG)
			shot.cell = rig.CELLS_TO_METRES
			shot.muzzle = rig.launch_point(_offset(shot.goal-shot.origin,shot.cell))
		if not _effects.has(id):
			var fx := Shot.new()
			scene.add_child(fx)
			fx.setup()
			_effects[id] = fx
		var effect: Shot = _effects[id]
		_place(effect,view.point(shot.origin),view.pixels(1.)/shot.cell)
		effect.sample(now-shot.at,shot.muzzle,_offset(target-shot.origin,shot.cell),shot.due-shot.at,shot.hit,shot.air)
