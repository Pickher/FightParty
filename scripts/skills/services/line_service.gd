extends RefCounted
# 单位一步的最大位移（约 5）加余量，用于缩小波前扫过区域的候选范围。
const MOVE_MARGIN := 1.0

## 一个普通攻击周期生成 count 条独立传播轨迹；每条有自己的命中记录。
## forward 从自身出发；transverse 以目标位置为中心，垂直于开火方向扫过。
static func launch(sim, unit: Dictionary, goal: Vector2, config: Dictionary, multiplier: float = 1.0) -> void:
	var stats: Dictionary = sim._weapon_stats(unit)
	for strike in range(sim.skill_system.attack_count(sim,unit,stats)):
		launch_strike(sim,unit,goal,config,stats,strike,multiplier,unit.pos,0.0,sim.skill_system.impact_configs(unit))

## 单段出手只创建一条轨迹，段间节奏由AttackSequence统一调度。
static func launch_strike(sim, unit: Dictionary, goal: Vector2, config: Dictionary, weapon: Dictionary, strike: int, multiplier: float, source: Vector2, fire_offset: float, impact_skills: Dictionary, target_id: int = 0) -> void:
	var stats := weapon.duplicate(true)
	stats.damage=float(stats.damage)*multiplier
	stats.shield_bonus=float(stats.get("shield_bonus",0))*multiplier
	for key in stats.get("bonus",{}):stats.bonus[key]=float(stats.bonus[key])*multiplier
	for key in stats.get("bonus_tags",{}):stats.bonus_tags[key]=float(stats.bonus_tags[key])*multiplier
	var forward: Vector2 = (goal-source).normalized()
	if forward==Vector2.ZERO:forward=Vector2.RIGHT if unit.team==0 else Vector2.LEFT
	var length: float = float(config.get("length",stats.range))
	var origin: Vector2 = source
	var direction: Vector2 = forward
	if config.pattern=="transverse":
		var side: Vector2 = Vector2(-forward.y,forward.x)*(1.0 if strike%2==0 else -1.0)
		origin=goal+side*length*0.5
		direction=-side
	sim.attack_waves.append({"origin":origin,"direction":direction,"source":source,"cloaked":sim.is_cloaked(unit),
		"team":unit.team,"kind":unit.kind,"effect":config.effect,"strike":strike,
		"distance":0.0,"length":length,"speed":float(config.speed),"launch_offset":fire_offset,
		"half_width":float(config.half_width),"damage":float(stats.damage),
		"bonus":stats.get("bonus",{}).duplicate(),"bonus_tags":stats.get("bonus_tags",{}).duplicate(),
		"shield_bonus":stats.shield_bonus,"damage_type":stats.damage_type,"weapon":stats,
		"attacks_structures":stats.attacks_structures,"source_id":unit.id,"target_id":target_id,"impact_skills":impact_skills.duplicate(true),
		"target_layers":stats.target_layers.duplicate(),"attacks_base":stats.attacks_base,
		"born":sim.tick,"hit_ids":{},"base_hit":false})

## 检查单位在本步的运动轨迹是否穿过推进中的攻击前沿。
## 在前沿实际到达时判断横向宽度，允许敌军闪避或进入路径；不会补伤前沿后方。
static func crosses(wave: Dictionary, start: Vector2, finish: Vector2, next_distance: float) -> bool:
	return crossing_fraction(wave,start,finish,next_distance) >= 0.0

## 返回命中时刻以插值受击位置。负数表示未命中。
static func crossing_fraction(wave: Dictionary, start: Vector2, finish: Vector2, next_distance: float) -> float:
	var offset: Vector2 = start - wave.origin
	var end_offset: Vector2 = finish - wave.origin
	var a: float = offset.dot(wave.direction) - float(wave.distance)
	var b: float = end_offset.dot(wave.direction) - next_distance
	var side_a: float = wave.direction.cross(offset)
	var side_b: float = wave.direction.cross(end_offset)
	if absf(a - b) < 0.00001:
		var width := float(wave.half_width)
		if absf(a) >= 0.00001 or minf(side_a,side_b) > width or maxf(side_a,side_b) < -width:return -1.0
		if absf(side_a) <= width:return 0.0
		return (signf(side_a) * width - side_a) / (side_b - side_a)
	var fraction: float = a / (a - b)
	return fraction if fraction >= 0.0 and fraction <= 1.0 and absf(lerpf(side_a,side_b,fraction)) <= float(wave.half_width) else -1.0

## 推进整条波，扫过前沿的单位每波只受伤一次；射程末端不会越界。
static func advance(sim, dt: float, moves: Dictionary, hits: Dictionary, base_hits: Array, pending_slows: Dictionary) -> void:
	var active: Array = []
	for wave in sim.attack_waves:
		var start_fraction: float = float(wave.get("launch_offset",0))/dt if int(wave.born)==sim.tick else 0.0
		var travel_dt: float = dt*(1.0-start_fraction)
		if travel_dt<=0.000001:
			active.append(wave)
			continue
		var next_distance := minf(float(wave.length),float(wave.distance)+float(wave.speed)*travel_dt)
		var duration_fraction: float = (next_distance - float(wave.distance)) / (float(wave.speed) * dt)
		# 只检查前沿本步扫过区域附近的敌人；单位一步最多移动约 5，留 MOVE_MARGIN 余量。
		var layers: Array = wave.get("target_layers",["ground"])
		var middle: float = (float(wave.distance) + next_distance) * 0.5
		var sweep_radius: float = Vector2((next_distance - float(wave.distance)) * 0.5, float(wave.half_width)).length() + MOVE_MARGIN
		for victim in sim.nearby_team(wave.origin + wave.direction * middle, sweep_radius, 1 - int(wave.team)):
			if wave.hit_ids.has(victim.id):
				continue
			var targetable: Array = sim.catalog[victim.kind].get("targetable_layers",[sim.catalog[victim.kind].get("layer","ground")])
			var compatible := false
			for layer in targetable:
				if layers.has(layer):compatible=true
			if not compatible:continue
			if sim.is_structure(victim) and not bool(wave.get("attacks_structures", wave.get("attacks_base", true))):
				continue
			var finish: Vector2 = victim.pos.lerp(moves.get(victim.id,victim.pos),start_fraction+duration_fraction)
			var start: Vector2 = finish if sim.teleports.has(victim.id) else victim.pos.lerp(moves.get(victim.id,victim.pos),start_fraction)
			var fraction := crossing_fraction(wave, start, finish, next_distance)
			if fraction >= 0.0:
				wave.hit_ids[victim.id] = true
				var raw: float = sim.raw_damage(wave, victim.kind)
				var scale: float = sim.queue_weapon_hit(hits, victim, wave, raw, true, 1.0,
					int(wave.source_id) if victim.id==wave.get("target_id",0) else 0, wave, wave.source, start.lerp(finish,fraction))
				var amount: float = sim.expected_damage({"damage":raw*scale,"damage_type":wave.damage_type,"shield_bonus":wave.shield_bonus*scale}, victim)
				sim.damage_done[int(wave.team)] += amount
				sim.events.append({"type":"attack_hit","id":victim.id,"kind":wave.kind,"team":wave.team,"strike":wave.strike,"amount":amount})
				sim.skill_system.wave_hit(sim,wave,victim,hits,pending_slows)
		# 基地按 layout.base_radius 计算首次接触，同样等待前沿到达，且每波只命中一次。
		var enemy: int = 1 - int(wave.team)
		var radius: float = float(sim.rules.layout.base_radius)
		var base_offset: Vector2 = sim.base_pos(enemy) - wave.origin
		var side: float = wave.direction.cross(base_offset)
		if wave.get("attacks_base",true) and not wave.base_hit and absf(side) <= radius:
			var contact := maxf(0.0,base_offset.dot(wave.direction) - sqrt(radius * radius - side * side))
			if base_offset.dot(wave.direction) >= 0.0 and contact >= float(wave.distance) and contact <= next_distance:
				sim.queue_base_hit(base_hits,enemy,float(wave.damage),wave)
				wave.base_hit = true
		sim.events.append({"type":"line_attack","kind":wave.kind,"effect":wave.effect,"half_width":wave.half_width,"source":wave.source,"team":wave.team,
			"from":wave.origin + wave.direction * float(wave.distance),"to":wave.origin + wave.direction * next_distance})
		wave.distance = next_distance
		if next_distance < float(wave.length):
			active.append(wave)
	sim.attack_waves = active

