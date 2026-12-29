extends RefCounted
## 复用独立动作预览的五段形变。行程、出手与死亡只采样战斗快照。
const KIND := "assimilator_mudbeast"
const RIG := "res://scripts/visuals/mudbeast.gd"
const MODEL := "res://assets/models/assimilator_mudbeast/assimilator_mudbeast.glb"
const PRESS_TIME := 1.1 # spread 中身体完全压下的时刻
var entries := {}
var _motion := {} # 只存步末格坐标、累计格数与朝向，模型离屏时仍可释放。
var _fallen := {}

func _remove(id: int) -> void:
	var actor = entries[id].actor
	actor.hide()
	actor.queue_free()
	entries.erase(id)

func reset() -> void:
	for id in entries.keys(): _remove(id)
	_motion.clear()
	_fallen.clear()

func _track(unit: Dictionary) -> Dictionary:
	var delta: Vector2 = unit.pos-unit.prev
	if not _motion.has(unit.id):
		_motion[unit.id] = {"pos":unit.prev,"distance":0.,"heading":0. if unit.team==0 else PI}
	var state: Dictionary = _motion[unit.id]
	# 只提交完整的步末坐标。重复同步和镜头插值都不会多算行程。
	if state.pos != unit.pos:
		state.distance += unit.pos.distance_to(state.pos)
		state.pos = unit.pos
	if not delta.is_zero_approx(): state.heading = delta.angle()
	return state

func observe(events: Array, before: Dictionary, game) -> void:
	# 一帧可能走多个逻辑步。步初快照即上一步的终点，逐段计入离屏转弯。
	for id in before:
		var snapshot: Dictionary = before[id]
		if snapshot.get("kind") == KIND and snapshot.has("prev") and snapshot.pos != snapshot.prev:
			_track(snapshot)
	for event in events:
		if event.type == "expired":
			_motion.erase(event.id)
			continue
		if event.type != "death": continue
		var state: Dictionary = _motion.get(event.id,{})
		_motion.erase(event.id)
		var old: Dictionary = before.get(event.id,{})
		if old.get("kind") != KIND or game._hidden_team(old.team): continue
		_fallen[event.id] = {"pos":event.pos,"team":old.team,"tick":game.sim.tick,
				"heading":state.get("heading",0. if old.team==0 else PI),"distance":state.get("distance",0.)}

func _entry(scene: Node3D, id: int, pos: Vector2, state: Dictionary, diameter: float) -> Dictionary:
	if not entries.has(id):
		var actor = load(RIG).new()
		scene.add_child(actor)
		actor.setup()
		entries[id] = {"actor":actor,"length":actor.mesh.mesh.get_aabb().size.z}
	var entry: Dictionary = entries[id]
	entry.pos = pos
	entry.heading = state.heading
	# 显示位置落后于步末时，只扣除本次采样还没走到的距离。
	entry.distance = maxf(0.,float(state.distance)-pos.distance_to(state.pos))*float(entry.length)/diameter
	return entry

func _place(entry: Dictionary, screen: Vector2, diameter: float) -> void:
	var actor = entry.actor
	# 预览自带的行程和泥滩不能重复叠在实战位移与真实地表上。保留接触阴影。
	actor.body.position.z = 0.
	actor.patch.position.z = 0.
	actor.pool.set_shader_parameter("opacity",0.)
	var basis := Basis(Vector3.UP,PI*.5-float(entry.heading))
	actor.transform = Transform3D(basis.scaled(Vector3.ONE*diameter/float(entry.length)),Vector3(screen.x,0.,screen.y))

func _sample(entry: Dictionary, unit: Dictionary, weapon: Dictionary, rate: float, now: float, lag: float) -> void:
	var actor = entry.actor
	var moving: bool = not unit.pos.is_equal_approx(unit.prev)
	var until_hit := INF
	if unit.attack_phase=="firing":
		until_hit = float(unit.attack_phase_left)
	elif unit.attack_emitted and unit.cooldown > 0.:
		until_hit = float(unit.cooldown)-float(unit.attack_interval)
	until_hit += lag*float(unit.attack_rate)
	var hit_age := now-float(unit.last_hit_tick)/rate
	if is_finite(until_hit) and until_hit >= 0.:
		actor.sample("spread",PRESS_TIME*(1.-until_hit/float(weapon.attack_duration)))
	elif until_hit < 0. and until_hit > -.65 and not moving:
		actor.sample("spread",PRESS_TIME-2.*until_hit)
	elif moving:
		actor.sample("move",float(entry.distance)*actor.PERIOD/actor.STRIDE)
	elif hit_age >= 0. and hit_age < .8:
		actor.sample("hit",hit_age)
	else:
		actor.sample("idle",now+float(unit.id)*.37)

func sync(scene: Node3D, units: Array, game, view, alpha: float) -> void:
	if units.is_empty() and entries.is_empty() and _motion.is_empty() and _fallen.is_empty(): return
	if not ResourceLoader.exists(MODEL): return
	var rate := float(game.sim.rules.tick_rate)
	var lag := (1.-alpha)/rate
	var now := float(game.sim.tick)/rate-lag
	var bounds: Rect2 = game._camera_rect().grow(2.5)
	var stats: Dictionary = game.sim.catalog[KIND]
	var diameter := float(stats.size[0])
	var retained := {}
	var live := {}
	for unit in units:
		var state := _track(unit)
		live[unit.id] = state
		var pos: Vector2 = unit.prev.lerp(unit.pos,alpha)
		if not bounds.has_point(pos) or not game._unit_visible(unit): continue
		retained[unit.id] = true
		var entry := _entry(scene,unit.id,pos,state,diameter)
		_sample(entry,unit,stats.attack_modes[0],rate,now,lag)
		_place(entry,view.point(pos),view.pixels(diameter))
	_motion = live
	for id in _fallen.keys():
		var body: Dictionary = _fallen[id]
		var age := now-float(body.tick)/rate
		if age >= 2.:
			_fallen.erase(id)
			continue
		if not bounds.has_point(body.pos) or game._hidden_team(body.team): continue
		retained[id] = true
		var entry := _entry(scene,id,body.pos,body,diameter)
		entry.actor.sample("death",age)
		_place(entry,view.point(body.pos),view.pixels(diameter))
	for id in entries.keys():
		if not retained.has(id): _remove(id)
