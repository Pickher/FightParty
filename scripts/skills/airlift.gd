extends "res://scripts/skills/skill.gd"
## 防卫运输机。舱单和跨场状态随飞机保留，机身航向和机腹机枪索敌相互独立。
const Planner = preload("res://scripts/skills/services/airlift_planner.gd")
var cargo: Array[int] = []
var forward: Vector2

func on_spawn(sim) -> void:
	forward = Vector2.RIGHT if owner.team == 0 else Vector2.LEFT
	owner.airlift_heading = forward
	owner.cargo_kinds = []
	owner.cargo_used = 0
	state.evacuating = false
	state.next_decision = sim.tick
	state.next_pickup = sim.tick
	state.goal = owner.pos
	_phase(sim,"standby")
	sim.airlift.carriers[owner.id] = self

func on_death(ctx: Dictionary) -> void:
	ctx.sim.airlift.remove(ctx.sim, self, true)

func on_removed(sim) -> void:
	sim.airlift.remove(sim, self, false)

func _phase(sim, phase: String, seconds := 0.0, passenger := "") -> void:
	owner.airlift_phase = phase
	owner.airlift_duration = seconds
	owner.airlift_progress = 0.0
	owner.airlift_passenger = passenger
	state.start = sim.tick

func ready() -> bool:
	return owner.airlift_phase in ["escort", "standby"]

func evading(sim) -> bool:
	return sim.tick <= int(owner.get("evade_until_tick",-1))

func ramp(sim) -> Vector2:
	return sim.clamp_to_field(owner.pos - owner.airlift_heading * float(config.ramp_distance))

func needs_report(sim) -> bool:
	if ready():return sim.tick >= int(state.next_decision)
	if owner.airlift_phase in ["landing","boarding"]:
		return _elapsed(sim) >= float(owner.airlift_duration) - 0.00001 and sim.tick >= int(state.next_decision)
	return false

func _elapsed(sim) -> float:
	return float(sim.tick - state.start) / float(sim.rules.tick_rate)

func advance(sim, intel: Dictionary) -> void:
	if owner.airlift_duration > 0.0:
		owner.airlift_progress = minf(1.0, _elapsed(sim) / float(owner.airlift_duration))
	if not intel.is_empty():
		state.next_decision = sim.tick + maxi(1, roundi(0.25 * float(sim.rules.tick_rate)))
		if ready():
			if not sim.is_interfered(owner):
				_decide(sim,intel)
			return
		_board_next(sim,intel)
		return
	if ready() or owner.airlift_progress < 1.0:
		return
	match owner.airlift_phase:
		"takeoff":
			sim.airlift.hide_unit(sim,owner)
			_phase(sim,"transit",config.flight_seconds)
		"transit":
			# 离场期间敌军仍在前进。进场前再看一次，避免把乘员投到已经越过的敌军身后。
			var latest := Planner.scan(sim,owner.team,config)
			if state.evacuating:
				_set_destination(sim,_home(sim,latest))
			else:
				var contact := _front(sim,latest)
				if (contact - state.contact).dot(forward) < 0.0:
					_set_destination(sim,contact)
			sim.airlift.restore(sim,owner.id,state.destination)
			owner.airlift_heading = state.sweep
			_phase(sim,"arrival",config.descent_seconds)
		"arrival":
			_begin_drop(sim)
		"dropping":
			if sim.tick < state.next_drop_try:
				return
			if sim.airlift.unload(sim,self):
				_begin_drop(sim)
			else:
				state.next_drop_try = sim.tick + maxi(1,roundi(0.25 * float(sim.rules.tick_rate)))

func _nearest(members: Array) -> Dictionary:
	var best := {}
	var distance := INF
	for member in members:
		var d: float = owner.pos.distance_squared_to(member.pos)
		if d < distance:
			distance = d
			best = member
	return best

## 选择本地防区。后方刚出发的下一波不能掩盖前线已经失守的事实。
func _decide(sim, intel: Dictionary) -> void:
	var fighter := _nearest(intel.fighters)
	var medic := _nearest(intel.medics)
	var origin: Vector2 = sim.layout_pos(owner.team,"force")
	var local_radius := 2.0 * float(config.pickup_radius)
	var at_front: bool = (owner.pos - origin).dot(forward) > local_radius
	var local_fighter: bool = not fighter.is_empty() and owner.pos.distance_to(fighter.pos) <= local_radius
	var local_medic: bool = not medic.is_empty() and owner.pos.distance_to(medic.pos) <= local_radius
	if local_medic and (owner.pos - sim.base_pos(owner.team)).dot(forward) > local_radius:
		at_front = true
	if evading(sim) and not (at_front and not local_fighter and local_medic):
		# 暂缓普通接送与空机返航，给机枪留出反击时间。紧急接回医疗兵仍可继续。
		return
	if not local_fighter and (fighter.is_empty() or (at_front and (fighter.pos-owner.pos).dot(forward) < 0.0)):
		if not at_front:
			_phase(sim,"standby")
			state.goal = owner.pos if state.evacuating and sim.tick < state.next_pickup else origin
		elif local_medic and owner.pos.distance_to(medic.pos) > float(config.pickup_radius):
			state.goal = medic.pos
		elif local_medic and sim.tick < state.next_pickup:
			state.goal = owner.pos
		elif not local_medic or not _land(sim,intel,true):
			takeoff(sim,_home(sim,intel),true)
		return

	state.evacuating = false
	_phase(sim,"escort")
	if local_fighter and sim.tick >= state.next_pickup and Planner.far_from_enemy(sim,owner,intel,config):
		if _land(sim,intel,false):
			return
	# 在作战部队的后方巡航。附近有医疗兵时移到医疗兵一侧，不追击目标。
	var anchor: Vector2 = fighter.pos - forward * float(config.rear_distance)
	if local_medic:
		anchor.x = minf(anchor.x,medic.pos.x) if owner.team == 0 else maxf(anchor.x,medic.pos.x)
		anchor.y = medic.pos.y
	var angle := float(sim.tick) / float(sim.rules.tick_rate) + float(owner.id)
	state.goal = sim.clamp_to_field(anchor + Vector2(cos(angle)*0.8, sin(angle)*1.5))

func _home(sim, intel: Dictionary) -> Vector2:
	var next_wave := {}
	for fighter in intel.fighters:
		if fighter.wave_id <= owner.wave_id or (fighter.pos-owner.pos).dot(forward) >= 0.0:
			continue
		if next_wave.is_empty() or fighter.wave_id > next_wave.wave_id:
			next_wave = fighter
	if not next_wave.is_empty():
		return next_wave.pos - forward * float(config.rear_distance)
	return sim.base_pos(owner.team) - forward * 3.0

func _front(sim, intel: Dictionary) -> Vector2:
	if intel.front.is_finite():
		return intel.front
	# 暂无交火时，以前进方向最近的可见敌军或防御点作为接触线。
	var best: Vector2 = sim.base_pos(1-owner.team)
	# 没有友军接战时先按推进路线支援宝库附近，避免跳过前哨直闯基地。
	if intel.outpost.is_finite() and (intel.outpost-owner.pos).dot(forward) > float(config.drop_distance):
		best = intel.outpost
	for point in intel.defenses:
		if (point-owner.pos).dot(forward)>0 and owner.pos.distance_squared_to(point)<owner.pos.distance_squared_to(best):
			best = point
	for enemy in intel.enemies:
		if (enemy.pos-owner.pos).dot(forward)>0 and owner.pos.distance_squared_to(enemy.pos)<owner.pos.distance_squared_to(best):
			best = enemy.pos
	return best

func _land(sim, intel: Dictionary, evacuation: bool) -> bool:
	var candidates := []
	for unit in intel.medics if evacuation else intel.fighters + intel.medics:
		if sim.is_stunned(unit):continue
		if not sim.airlift.available(owner,unit,config) or owner.pos.distance_to(unit.pos) > float(config.pickup_radius):
			continue
		if not evacuation and not Planner.far_from_enemy(sim,unit,intel,config):
			continue
		candidates.append(unit)
	if candidates.is_empty():
		return false
	candidates.sort_custom(func(a,b):return owner.pos.distance_squared_to(a.pos) < owner.pos.distance_squared_to(b.pos))
	var selected := Planner.pack(candidates,int(config.capacity),config)
	if selected.is_empty():
		return false
	state.evacuating = evacuation
	state.queue = []
	for unit in selected:
		state.queue.append(unit.id)
		sim.airlift.claims[unit.id] = owner.id
	# 让后舱朝向最近的登机者。
	var facing: Vector2 = selected[0].pos.direction_to(owner.pos)
	owner.airlift_heading = forward if facing.is_zero_approx() else facing
	state.wait_until = sim.tick + int(5 * sim.rules.tick_rate)
	_phase(sim,"landing",config.landing_seconds)
	return true

func _board_next(sim, intel: Dictionary) -> void:
	var next := {}
	var distance := INF
	var waiting := false
	for id in state.queue:
		if sim.airlift.claims.get(id) != owner.id:
			continue
		var model = sim.unit_instances.get(id)
		if model == null or model.state.team != owner.team or (not state.evacuating and (evading(sim) or not Planner.far_from_enemy(sim,model.state,intel,config))):
			sim.airlift.claims.erase(id)
			continue
		var unit: Dictionary = model.state
		var d: float = unit.pos.distance_to(ramp(sim))
		if d < distance:
			distance = d
			next = unit
		waiting = true
	if waiting and distance <= 1.4 and not sim.is_interfered(owner):
		sim.airlift.board(sim,self,next)
		_phase(sim,"boarding",config.transfer_seconds,next.kind)
		state.wait_until = sim.tick + int(3 * sim.rules.tick_rate)
		return
	if waiting and sim.tick < state.wait_until:
		return
	sim.airlift.release_claims(owner)
	if cargo.is_empty() and not state.evacuating:
		_phase(sim,"escort")
		state.next_pickup = sim.tick + int(sim.rules.tick_rate)
		return
	var goal := _home(sim,intel) if state.evacuating else _front(sim,intel)
	takeoff(sim,goal,state.evacuating)

func takeoff(sim, target: Vector2, evacuation: bool) -> void:
	state.evacuating = evacuation
	state.initial_count = cargo.size()
	_set_destination(sim,target)
	_phase(sim,"takeoff",config.ascent_seconds)

func _set_destination(sim, target: Vector2) -> void:
	state.contact = target
	state.sweep = Vector2.DOWN if target.y <= float(sim.rules.world_height)*0.5 else Vector2.UP
	var destination := target if state.evacuating else target - forward * float(config.drop_distance)
	# 横向航线从落区一侧开始，把舱门移到预定落点上方。
	var length := float(cargo.size()) * float(config.transfer_seconds) * float(sim.definitions[owner.kind].speed) * 0.7
	state.destination = sim.clamp_to_field(destination + state.sweep * (float(config.ramp_distance) - length * 0.5))

func _begin_drop(sim) -> void:
	if not cargo.is_empty():
		state.next_drop_try = sim.tick
		_phase(sim,"dropping",config.transfer_seconds,owner.cargo_kinds.front())
		return
	_phase(sim,"standby" if state.evacuating else "escort")
	state.next_pickup = sim.tick + int(3 * sim.rules.tick_rate)
	state.next_decision = sim.tick
	state.goal = owner.pos

func _gun_available() -> bool:
	return owner.airlift_phase not in ["takeoff","transit","arrival"]

func can_target(sim, victim: Dictionary) -> bool:
	return _gun_available() and sim.definitions[victim.kind].layer == "ground"

func discovery_radius(sim, _value: float) -> float:
	return float(sim.definitions[owner.kind].primary_weapon.range) if _gun_available() else 0.0

func movement_multiplier(_sim) -> float:
	return 1.0 if ready() or owner.airlift_phase == "dropping" else 0.0

func _move(ctx: Dictionary) -> void:
	var step: float = ctx.sim._march_speed(owner) * ctx.dt
	var travel: Vector2
	if owner.airlift_phase == "dropping":
		var remaining := (float(cargo.size()) - float(owner.airlift_progress)) / maxf(1.0,float(state.initial_count))
		# 投放时改变飞行方向仍按原计划减速，舱门跟随机尾。
		travel = ctx.get("evade_direction",state.sweep) * step * lerpf(0.4,1.0,remaining)
	elif ready():
		if ctx.has("evade_direction"):
			travel = ctx.evade_direction * step
		else:
			travel = (state.goal - owner.pos).limit_length(step)
	else:
		ctx.moves.erase(owner.id)
		return
	var destination: Vector2 = ctx.sim.clamp_to_field(owner.pos + travel)
	if not destination.is_equal_approx(owner.pos):
		owner.airlift_heading = owner.pos.direction_to(destination)
	ctx.moves[owner.id] = destination

func before_action(ctx: Dictionary) -> void:
	_move(ctx)
	# 仅使用已经进入机枪射程的地面目标，禁止常规寻敌覆盖护航目标。
	if not _gun_available() or not ctx.weapon_engaged:
		ctx.handled = true
		owner.locked_target_id = 0

func drive_interfered(ctx: Dictionary, _destination: Vector2, _stop: float) -> void:
	_move(ctx)
