extends RefCounted
## 爆鼠按实际行程转动。新释放和离场动作共用原单位编号，切换时不叠两只模型。
const KIND := "assimilator_bomb_rat"
const MODEL := "res://assets/models/assimilator_blastrat/assimilator_blastrat.glb"
const RIG := "res://scripts/visuals/assimilator_blastrat.gd"
var entries := {}
var _motion := {}
var _drops := {}
var _ends := {}

func _remove(id: int) -> void:
	var actor = entries[id].actor
	actor.hide()
	actor.queue_free()
	entries.erase(id)

func reset() -> void:
	for id in entries.keys():_remove(id)
	_motion.clear()
	_drops.clear()
	_ends.clear()

func _track(unit: Dictionary, tick: int) -> Dictionary:
	if not _motion.has(unit.id):
		_motion[unit.id] = {"pos":unit.prev,"distance":0.,"phase":"","since":tick-1,
				"heading":0. if unit.team==0 else PI}
	var state: Dictionary = _motion[unit.id]
	if state.pos!=unit.pos:
		state.distance += state.pos.distance_to(unit.pos)
		state.pos = unit.pos
	if unit.prev!=unit.pos:
		state.heading = (unit.pos-unit.prev).angle()
	if state.phase!=unit.rat_phase:
		state.phase = unit.rat_phase
		state.since = tick-1
		if state.phase in ["fuse","load"]:_drops.erase(unit.id)
	return state

func observe(events: Array, before: Dictionary, game) -> void:
	# 一帧可能包含多个逻辑步。累计每一步的行程，不用时钟猜测踩泥加速。
	var sim = game.sim
	var now: float = float(sim.tick)/sim.rules.tick_rate
	for id in before:
		if before[id].get("kind")==KIND:_track(before[id],sim.tick-1)
	for event in events:
		if event.type=="brood_released":
			if not game._hidden_team(event.team):
				_drops[event.rat_id] = {"from":event.from,"to":event.to,"at":now,
						"duration":.42+.11*fposmod(.618*event.rat_id,1.)}
			continue
		var id: int
		var phase: String
		var at := now
		var pos: Vector2
		match event.type:
			"attack":
				if event.get("kind")!=KIND or event.get("mode")!="rolling_blast":continue
				id = event.source_id
				phase = "burst"
				pos = event.from
				at = event.time
			"death":
				id = event.id
				# 主动自爆也会产生死亡事件，同一只爆鼠只播放一次。
				if _ends.has(id):continue
				phase = "burst"
				pos = event.pos
			"brood_loaded":
				id = event.rat_id
				phase = "load"
				pos = event.from
			_:continue
		var old: Dictionary = before.get(id,{})
		if old.get("kind")!=KIND or game._hidden_team(old.team):continue
		var state: Dictionary = _motion[id]
		_ends[id] = {"phase":phase,"at":at,"pos":pos,"team":old.team,
				"distance":state.distance,"heading":state.heading,"to":event.get("to",pos),
				"contact":event.type=="attack","previous":state.phase,"since":state.since}
		_drops.erase(id)

func _entry(scene: Node3D, id: int, stats: Dictionary) -> Dictionary:
	if not entries.has(id):
		var actor = load(RIG).new()
		scene.add_child(actor)
		actor.setup()
		entries[id] = {"actor":actor,"scale":stats.collision_radius/actor.RADIUS}
	return entries[id]

func _pose(scene: Node3D, view, stats: Dictionary, id: int, pos: Vector2, heading: float,
		phase: String, age: float, distance: float, moving: bool, duration: float) -> void:
	var entry := _entry(scene,id,stats)
	var actor = entry.actor
	entry.pos = pos
	entry.phase = phase
	entry.age = age
	entry.distance = distance/entry.scale
	actor.play_state(phase,age,entry.distance,moving,duration,id)
	# 正俯视下把腾空的高度投影到屏幕上，地面影子仍沿 from → to 移动。
	entry.lift = actor.altitude*entry.scale*.66
	var screen: Vector2 = view.point(pos)
	var basis := Basis(Vector3.UP,PI*.5-heading).scaled(Vector3.ONE*view.pixels(entry.scale))
	actor.transform = Transform3D(basis,Vector3(screen.x,0.,screen.y-view.pixels(entry.lift)))
	if entry.lift>0.:actor.shade.global_position.z += view.pixels(entry.lift)

func _live(scene: Node3D, view, sim, stats: Dictionary, unit: Dictionary, state: Dictionary,
		alpha: float, frame: float, rate: float) -> void:
	var pos: Vector2 = unit.prev.lerp(unit.pos,alpha)
	var moving: bool = unit.prev!=unit.pos
	var distance := maxf(0.,float(state.distance)-pos.distance_to(unit.pos))
	var phase: String = state.phase
	var age := maxf(0.,frame-state.since)/rate
	var duration := 0.
	var heading: float = state.heading
	var drop: Dictionary = _drops.get(unit.id,{})
	if not drop.is_empty():
		phase = "release"
		duration = drop.duration
		age = maxf(0.,frame/rate-drop.at)
		# 飞向事件给出的出生点，同时逐渐追上已恢复行动的实际位置。
		var u := clampf(age/duration,0.,1.)
		var delta: Vector2 = drop.to-drop.from
		if not delta.is_zero_approx() and not moving:heading = delta.angle()
		pos = drop.from+delta*u+(pos-drop.to)*smoothstep(0.,1.,u)
	elif phase=="load":
		duration = stats.skills.brood_supply.load_seconds
		age = maxf(0.,unit.load_ticks-1.+alpha)/rate
		var mother: Dictionary = sim.by_id.get(unit.brood_id,{})
		if not mother.is_empty():
			var center: Vector2 = mother.prev.lerp(mother.pos,alpha)
			heading = (center-pos).angle()
			pos = _dock(pos,center,age/duration)
	elif phase=="fuse":
		duration = stats.attack_modes[0].attack_duration
		age = clampf(duration-unit.attack_phase_left-(1.-alpha)*unit.attack_rate/rate,0.,duration)
	elif phase=="standby" and not moving:
		var mother: Dictionary = sim.by_id.get(unit.brood_id,{})
		if not mother.is_empty():heading = (pos-mother.pos).angle()
	elif not moving and phase=="roll":
		var since_hit: float = (frame-unit.last_hit_tick)/rate
		if since_hit>=0. and since_hit<.35:
			phase = "hit"
			age = since_hit
	_pose(scene,view,stats,unit.id,pos,heading,phase,age,distance,moving,duration)

func _dock(pos: Vector2, center: Vector2, progress: float) -> Vector2:
	# 只深入外壳，警戒或自产抢占预约时能立即退回体表。
	return pos.move_toward(center,.53*smoothstep(.13,1.,progress))

func sync(scene: Node3D, units: Array, game, view, alpha: float) -> void:
	if units.is_empty() and entries.is_empty() and _ends.is_empty() and _motion.is_empty() and _drops.is_empty():return
	if not ResourceLoader.exists(MODEL):return
	var sim = game.sim
	var rate := float(sim.rules.tick_rate)
	var frame := float(sim.tick-1)+alpha
	var stats: Dictionary = sim.catalog[KIND]
	var bounds: Rect2 = game._camera_rect().grow(3.)
	var keep := {}
	var live := {}
	for id in _drops.keys():
		var drop: Dictionary = _drops[id]
		if frame/rate-drop.at>=drop.duration+.24:_drops.erase(id)
	for unit in units:
		var state := _track(unit,sim.tick)
		live[unit.id] = state
		if not game._unit_visible(unit) or not bounds.has_point(unit.pos):continue
		keep[unit.id] = true
		_live(scene,view,sim,stats,unit,state,alpha,frame,rate)
	_motion = live
	# 释放发生在步末，刚生成的爆鼠尚未加入步初的 by_id 空间索引。
	for id in _drops.keys():
		if not live.has(id):_drops.erase(id)
	for id in _ends.keys():
		var last: Dictionary = _ends[id]
		var age: float = frame/rate-last.at
		var phase: String = last.phase
		var lifetime := 0. if phase=="load" else 1.14
		if age>=lifetime:
			_ends.erase(id)
			continue
		if game._hidden_team(last.team) or not bounds.has_point(last.pos):continue
		var pos: Vector2 = last.pos
		var duration := 0.
		var heading: float = last.heading
		if phase=="load":
			# 步末结算时单位已离场，补完最后一个插值步的装填，不播死亡。
			duration = stats.skills.brood_supply.load_seconds
			age += duration
			heading = (last.to-pos).angle()
			pos = _dock(pos,last.to,age/duration)
		elif phase=="burst" and age<-.000001:
			# 阵亡前的插值帧保留原姿态，不给被击杀的爆鼠补播点燃。
			if last.contact:
				phase = "fuse"
				duration = stats.attack_modes[0].attack_duration
				age += duration
			else:
				phase = last.previous
				age = (frame-last.since)/rate
		keep[id] = true
		_pose(scene,view,stats,id,pos,heading,phase,maxf(age,0.),last.distance,false,duration)
	for id in entries.keys():
		if not keep.has(id):_remove(id)
