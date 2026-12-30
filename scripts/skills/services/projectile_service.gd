extends RefCounted
## 弹体不依赖发射者存活；每段独立飞行，命中时才查询范围并结算护盾/护甲。
const PointDefense = preload("res://scripts/skills/point_defense.gd")
const Summons = preload("res://scripts/skills/services/summon_service.gd")

## 按发射距离排定命中时刻。匀加速段按运动学反解时间，达到上限后匀速飞行。
static func flight_seconds(delivery: Dictionary, distance: float) -> float:
	var speed := maxf(0.001, float(delivery.speed))
	var acceleration := float(delivery.get("acceleration", 0.0))
	if acceleration <= 0.0:
		return distance / speed
	var speed_limit := maxf(speed, float(delivery.get("max_speed", INF)))
	var arrival_speed := sqrt(speed * speed + 2.0 * acceleration * distance)
	if arrival_speed <= speed_limit:
		return 2.0 * distance / (speed + arrival_speed)
	var accelerating_time := (speed_limit - speed) / acceleration
	var accelerating_distance := 0.5 * (speed + speed_limit) * accelerating_time
	return accelerating_time + (distance - accelerating_distance) / speed_limit

## 给定飞行时长的累计位移，使显示位置和命中时刻共用同一条速度曲线。
static func flight_distance(delivery: Dictionary, elapsed: float) -> float:
	var speed := maxf(0.001, float(delivery.speed))
	var acceleration := float(delivery.get("acceleration", 0.0))
	if acceleration <= 0.0:
		return speed * elapsed
	var speed_limit := maxf(speed, float(delivery.get("max_speed", INF)))
	var accelerating_time := minf(elapsed, (speed_limit - speed) / acceleration)
	return speed * elapsed + acceleration * accelerating_time * (elapsed - 0.5 * accelerating_time)

static func launch(sim, sequence: Dictionary, origin: Vector2, goal: Vector2, strike: int, offset: float) -> void:
	var weapon: Dictionary = sequence.weapon
	var delivery: Dictionary = weapon.delivery
	var duration := 0.0
	var distance := 0.0
	if delivery.flight=="fixed":duration=float(delivery.seconds)
	elif delivery.flight=="distance":
		distance=origin.distance_to(goal)
		duration=flight_seconds(delivery,distance)
	var now: float = float(sim.tick-1)/float(sim.rules.tick_rate)+offset
	var flight_start := now + float(delivery.get("launch_delay", 0.0))
	var target_radius := float(sequence.get("target_radius", 0.0))
	var projectile := {"source_id":sequence.source_id,"team":sequence.team,"kind":sequence.kind,
		"id":sim.next_projectile_id,"cloaked":sim.is_cloaked(sim.by_id.get(sequence.source_id, {})),
		"origin":origin,"pos":origin,"goal":goal,"target_id":sequence.target_id,"target_radius":target_radius,
		"weapon":weapon.duplicate(true),"impact_skills":sequence.impact_skills.duplicate(true),
		"damage_multiplier":sequence.damage_multiplier,"strike":strike,
		"launch_time":flight_start,"impact_time":flight_start+duration}
	if distance > 0.0 and float(delivery.get("acceleration", 0.0)) > 0.0:
		projectile.flight_distance = distance
	sim.projectiles.append(projectile)
	sim.next_projectile_id+=1
	sim.events.append({"type":"attack","from":origin,"to":goal,"kind":sequence.kind,"team":sequence.team,
		"source_id":sequence.source_id,"target_id":sequence.target_id,"splash":sim.splash_radius_for_target(weapon, target_radius),
		"mode":weapon.id,"strike":strike,"projectile":duration>0,"projectile_id":projectile.id,"time":now})

static func advance(sim, frame: Dictionary) -> void:
	var active: Array = []
	var start_time: float = float(sim.tick-1)/float(sim.rules.tick_rate)
	var end_time: float = float(sim.tick)/float(sim.rules.tick_rate)
	# 不同弹速可使后发先至；同刻用递增ID保证确定的结算顺序。
	sim.projectiles.sort_custom(func(a,b):return int(a.id)<int(b.id) if float(a.impact_time)==float(b.impact_time) else float(a.impact_time)<float(b.impact_time))
	for projectile in sim.projectiles:
		var target = sim.by_id.get(int(projectile.target_id))
		var tracking: bool = bool(projectile.weapon.delivery.get("tracking",true))
		var fraction: float = clampf((float(projectile.impact_time)-start_time)/float(frame.dt),0.0,1.0)
		if tracking and target!=null and float(target.hp)>0:
			projectile.goal=target.pos.lerp(frame.moves.get(target.id,target.pos),fraction if float(projectile.impact_time)<=end_time+0.000001 else 1.0)
		var duration: float = float(projectile.impact_time)-float(projectile.launch_time)
		var elapsed := clampf(end_time - float(projectile.launch_time), 0.0, duration)
		var progress := elapsed / maxf(0.000001, duration)
		if projectile.has("flight_distance"):
			progress = flight_distance(projectile.weapon.delivery, elapsed) / float(projectile.flight_distance)
		var previous_position: Vector2 = projectile.pos
		projectile.pos=projectile.origin.lerp(projectile.goal,clampf(progress,0.0,1.0))
		if elapsed > 0.0 and PointDefense.intercept(sim, projectile, previous_position):
			continue
		if float(projectile.impact_time)>end_time+0.000001:
			active.append(projectile)
			continue
		var source := {"id":projectile.source_id,"team":projectile.team,"kind":projectile.kind,"pos":projectile.origin,"projectile":true,"cloaked":projectile.get("cloaked",false)}
		if int(projectile.target_id)<0:
			var enemy: int = -int(projectile.target_id)-1
			if bool(projectile.weapon.attacks_base):
				var structure_bonus := float(projectile.weapon.get("bonus_tags",{}).get("structure",0))
				sim.queue_base_hit(frame.base_hits,enemy,(float(projectile.weapon.damage)+structure_bonus)*float(projectile.damage_multiplier),source)
				var summon: Dictionary = projectile.impact_skills.get("summon",{})
				if summon.get("on","")=="hit":Summons.queue(sim,source,str(summon.kind),int(summon.count),projectile.goal,summon)
			# 显式按体积判定的范围弹落在基地时，也波及爆心附近的地面部队。
			if not projectile.weapon.delivery.get("intersect_body",false):continue
		var target_radius := float(projectile.get("target_radius", 0.0))
		if target == null or float(target.hp) <= 0.0:
			if sim.splash_radius_for_target(projectile.weapon, target_radius) <= 0.0:
				continue
		var shot: Dictionary = frame.duplicate()
		shot.unit=source
		shot.target={"id":projectile.target_id,"pos":projectile.goal}
		shot.impact_position=projectile.goal
		shot.impact_fraction=fraction
		shot.impact_time=projectile.impact_time
		shot.damage_multiplier=projectile.damage_multiplier
		shot.impact_skills=projectile.impact_skills
		shot.weapon=projectile.weapon
		shot.target_radius = target_radius
		var splash: float = sim.queue_direct_strike(shot,projectile.weapon,shot.target,int(projectile.strike))
		if splash > 0.0:
			sim.events.append({"type":"area_impact","from":projectile.goal,"to":projectile.goal,"radius":splash,
				"kind":projectile.kind,"team":projectile.team,"source_id":projectile.source_id,"strike":projectile.strike,"time":projectile.impact_time})
	sim.projectiles=active

static func target_died(sim, dead: Dictionary) -> void:
	for projectile in sim.projectiles:
		if int(projectile.target_id) != int(dead.id):
			continue
		if projectile.weapon.has("splash_target_radius_limit"):
			projectile.target_radius = sim.body_radius(dead)
		if bool(projectile.weapon.delivery.get("tracking", true)):
			projectile.goal = dead.pos
