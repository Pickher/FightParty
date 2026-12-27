extends "res://scripts/skills/skill.gd"
## 在普通武器索敌前记住攻击者。只给移动技能传避让方向，射程和开火时钟仍由武器控制。
func _init() -> void:
	priority = 60
	view_fields = ["evade_until_tick"]

func on_spawn(_sim) -> void:
	owner.direct_hit_sources = {}
	state.attackers = {}
	state.evade_until_tick = -1

func on_survived(ctx: Dictionary) -> void:
	var tick: int = ctx.sim.tick
	if int(owner.last_hit_tick) != tick:
		return
	state.evade_until_tick = tick + ceili(float(config.duration) * float(ctx.sim.rules.tick_rate))
	if int(owner.get("direct_hit_tick",-1)) == tick:
		for id in owner.direct_hit_sources:
			state.attackers[id] = state.evade_until_tick

func moves_while_attacking() -> bool:
	return true

func has_target_priority() -> bool:
	return not state.attackers.is_empty()

func target_priority(sim, victim: Dictionary) -> int:
	# 只在真正打得到时抢占锁定，避免为了还击转身追人。
	if sim.tick > int(state.attackers.get(victim.id,-1)):
		return 0
	var weapon: Dictionary = sim._weapon_stats(owner)
	return int(owner.pos.distance_to(victim.pos) <= sim.attack_reach(owner,victim,weapon))

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if sim.tick > state.evade_until_tick:
		state.attackers.clear()
		return false
	var nearest := INF
	var away := Vector2.ZERO
	var enemy := 1 - int(owner.team)
	for id in state.attackers.keys():
		if sim.tick > state.attackers[id]:
			state.attackers.erase(id)
			continue
		var point: Vector2
		if id == -enemy - 1 and sim.base_has_defense(enemy):
			point = sim.base_pos(enemy)
		else:
			var source: Dictionary = sim.by_id.get(id,{})
			if source.is_empty() or source.team != enemy or source.hp <= 0:
				state.attackers.erase(id)
				continue
			if not sim.is_visible_to(owner.team,source):
				continue
			point = source.pos
		var distance: float = owner.pos.distance_squared_to(point)
		if distance < nearest:
			nearest = distance
			away = point.direction_to(owner.pos)
	# 没有可见来源的伤害也触发规避，不能借此定位隐身敌人。
	if away.is_zero_approx():
		away = Vector2.LEFT if owner.team == 0 else Vector2.RIGHT
	# 贴到边界时沿边飞，避免持续受击却卡在原地。
	var probe: Vector2 = sim.clamp_to_field(owner.pos + away) - owner.pos
	if probe.length_squared() < 0.01:
		var side := away.orthogonal()
		if side.dot(owner.pos.direction_to(sim.base_pos(owner.team))) < 0.0:
			side = -side
		away = side
	ctx.evade_direction = away
	return false
