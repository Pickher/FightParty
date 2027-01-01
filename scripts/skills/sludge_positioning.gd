extends "res://scripts/skills/skill.gd"
## 管虫跟随泥路而非敌机。只有能在原地开火时，才把目标选择交给喷射技能。
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")

func _init() -> void:
	priority = 30
	view_fields = ["sprayer_motion"]

func on_spawn(_sim) -> void:
	state.sprayer_motion = "march"

func _follow(sim, forward: Vector2) -> Vector2:
	var leader := {}
	var best := []
	var radius: float = sim.definitions[owner.kind].primary_weapon.range
	for ally in sim.nearby_team(owner.pos,radius,owner.team):
		if ally.id == owner.id or ally.hp <= 0 or sim.is_structure(ally):continue
		var stats = sim.definitions[ally.kind]
		if stats.layer != "ground" or stats.skills.has(id):continue
		# 蚀泥兽优先于母体。没有铺泥者时，跟上前方的地面部队。
		var order := 0
		var delta: Vector2 = ally.pos - owner.pos
		if stats.skills.has("sludge_trail"):
			order = 1 if stats.skills.has("assimilation_factory") else 2
		elif delta.dot(forward) < config.follow_distance:continue
		var rank := [order,-delta.length_squared(),-int(ally.id)]
		if best.is_empty() or rank > best:
			best = rank
			leader = ally
	if leader.is_empty():
		state.sprayer_motion = "march"
		return sim.march_goal(owner)
	state.sprayer_motion = "follow"
	return sim.clamp_to_field(leader.pos - forward * config.follow_distance)

static func _melee(sim, enemy: Dictionary) -> bool:
	var stats = sim.definitions[enemy.kind]
	return enemy.hp > 0 and not sim.is_structure(enemy) and stats.layer == "ground" \
		and stats.primary_weapon.range <= 1.5 and stats.can_damage_layer("ground")

## 验尸官判断落点能否获得对空掩护时也使用同一份近战威胁规则。
static func threatened(sim, sprayer: Dictionary) -> bool:
	var radius: float = sim.definitions[sprayer.kind].skills.sludge_positioning.retreat_distance
	for enemy in sim.visible_enemies_near(sprayer.pos,radius,sprayer.team):
		if _melee(sim,enemy):return true
	return false

func _safe(point: Vector2, threats: Array) -> bool:
	for threat in threats:
		if point.distance_squared_to(threat.pos) <= config.retreat_distance ** 2:return false
	return true

func _usable(point: Vector2, air: Array, threats: Array, reach: float, retreat: bool) -> bool:
	if not _safe(point,threats):return false
	# 从危险圈内起步只能远离近战敌人，圈外起步也不能跨过其身边。
	for threat in threats:
		var closest := Geometry2D.get_closest_point_to_segment(threat.pos,owner.pos,point)
		if closest.distance_squared_to(threat.pos) < minf(owner.pos.distance_squared_to(threat.pos),config.retreat_distance ** 2):
			return false
	if retreat:
		# 向己方后退，不为一小块淤泥穿过近战敌人。
		var forward := 1.0 if owner.team == 0 else -1.0
		return (point.x - owner.pos.x) * forward < 0.0
	for plane in air:
		if point.distance_squared_to(plane.pos) <= reach * reach:return true
	return false

func _find_mud(sim, air: Array, threats: Array, reach: float, retreat: bool) -> Vector2:
	if sim.sludge.pixels.is_empty() and sim.sludge.cells.is_empty():return Vector2.INF
	# 寻路途中复用落脚点。地表被清除或目标飞离射界时立即重选。
	if state.get("retreat") == retreat and sim.tick < state.get("rescan",0):
		var cached: Vector2 = state.get("mud",Vector2.INF)
		if not cached.is_finite() or (sim.sludge.contains(owner.team,cached) and _usable(cached,air,threats,reach,retreat)):
			return cached
	state.retreat = retreat
	state.rescan = sim.tick + sim.ENGAGE_RESCAN
	state.erase("mud")
	var nearest := INF
	for pixel in Sludge.disk(sim,owner.pos,config.search_radius):
		var point := Sludge.center(pixel)
		var distance: float = owner.pos.distance_squared_to(point)
		if distance >= nearest or not sim.sludge.contains(owner.team,point):continue
		if not _usable(point,air,threats,reach,retreat):continue
		state.mud = point
		nearest = distance
	return state.get("mud",Vector2.INF)

func _withdraw(sim, rear: Vector2, threats: Array) -> Vector2:
	# 没有可达的后方泥面时也要撤。优先直退，背后有敌人或地图边界则从侧面脱离。
	var best: Vector2 = owner.pos
	var clearance := -INF
	for angle in [0.0,PI/4,-PI/4,PI/2,-PI/2,3*PI/4,-3*PI/4,PI]:
		var point: Vector2 = sim.clamp_to_field(owner.pos + rear.rotated(angle) * config.retreat_distance)
		var closest := INF
		for threat in threats:
			closest = minf(closest, point.distance_squared_to(threat.pos))
		if closest > clearance:
			best = point
			clearance = closest
			if closest > config.retreat_distance ** 2:break
	return best

func _move(ctx: Dictionary, goal: Vector2, threats: Array) -> void:
	var sim = ctx.sim
	var step: float = sim._march_speed(owner) * ctx.dt
	var next: Vector2 = owner.pos.move_toward(goal,step)
	# 泥路转弯时略微绕行。没有继续向前的湿地就沿原行军方向穿越干地。
	if state.sprayer_motion in ["march","follow"] and not sim.sludge.contains(owner.team,next) \
			and (not sim.sludge.cells.is_empty() or not sim.sludge.pixels.is_empty()):
		var delta: Vector2 = goal - owner.pos
		var ahead := delta.limit_length(0.5)
		for angle in [PI/8,-PI/8,PI/4,-PI/4]:
			var offset := ahead.rotated(angle)
			var point: Vector2 = owner.pos + offset.limit_length(step)
			if sim.sludge.contains(owner.team,point) and sim.sludge.contains(owner.team,owner.pos+offset):
				next = point
				break
	if state.sprayer_motion != "retreat" and not _safe(next,threats):next = owner.pos
	ctx.moves[owner.id] = sim.clamp_to_field(next)
	if ctx.has("combat_detour_goals"):ctx.combat_detour_goals[owner.id] = goal

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	var weapon: Dictionary = sim._weapon_stats(owner)
	var reach: float = weapon.range
	var wet: bool = sim.sludge.contains(owner.team,owner.pos)
	var air := []
	var threats := []
	var radius := maxf(reach,config.search_radius+config.retreat_distance)
	for enemy in sim.visible_enemies_near(owner.pos,radius,owner.team):
		if enemy.hp <= 0 or sim.is_structure(enemy):continue
		var stats = sim.definitions[enemy.kind]
		if stats.layer == "air":
			if sim.tick < enemy.get("invulnerable_until_tick",0) or owner.pos.distance_squared_to(enemy.pos) > reach * reach:continue
			if not wet or sim._can_hit_unit(owner,enemy,weapon):air.append(enemy)
		elif _melee(sim,enemy):
			threats.append(enemy)
	var retreat := not _safe(owner.pos,threats)
	if not retreat and wet and not air.is_empty():
		state.sprayer_motion = "fire"
		return false
	sim.skill_system.get_component(owner,"sludge_jet").on_interrupted(sim)
	var forward := Vector2.RIGHT if owner.team == 0 else Vector2.LEFT
	var goal := Vector2.INF
	if retreat or not air.is_empty():
		goal = _find_mud(sim,air,threats,reach,retreat)
	if retreat:
		state.sprayer_motion = "retreat"
		if not goal.is_finite():goal = _withdraw(sim,-forward,threats)
	elif goal.is_finite():
		state.sprayer_motion = "seek"
	else:
		goal = _follow(sim,forward)
	_move(ctx,goal,threats)
	return true
