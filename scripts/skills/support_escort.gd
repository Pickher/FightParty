extends "res://scripts/skills/skill.gd"
## 无武装单位跟随最近一波作战部队，失去掩护后回基地。有武器的护航单位可仅在空闲时跟队。

func _init() -> void:
	# 天启施法、受击回撤和侦测器变形可先接管本步移动。
	priority = 1000

func on_frame(ctx: Dictionary) -> void:
	if ctx.has("escort_groups"):
		return
	var sim = ctx.sim
	var groups: Array[Dictionary] = [{}, {}]
	for ally in sim.units:
		var stats: Dictionary = sim.catalog[ally.kind]
		if ally.hp <= 0 or sim.is_structure(ally) or stats.get("status") == "summoned":
			continue
		if stats.skills.has("support_escort") or stats.skills.has("airlift") or (float(stats.damage) <= 0.0 and not sim.skill_system.contributes_damage(ally)):
			continue
		var team: Dictionary = groups[ally.team]
		var wave: int = ally.wave_id
		if not team.has(wave):
			team[wave] = {"positions": Vector2.ZERO, "count": 0}
		team[wave].positions += ally.pos
		team[wave].count += 1
	for team in groups:
		for wave in team:
			var group: Dictionary = team[wave]
			team[wave] = group.positions / float(group.count)
	ctx.escort_groups = groups

func before_target(ctx: Dictionary) -> bool:
	if config.get("follow_when_idle", false) or ctx.get("support_attacking", false):
		return false
	_follow(ctx)
	return true

func before_action(ctx: Dictionary) -> void:
	# 先让武器索敌和架设。没有可攻击目标时避免穿过己方战线，落单时仍按正常路线前进。
	if not config.get("follow_when_idle", false) or not ctx.can_act or ctx.weapon_engaged or not ctx.target.is_empty():
		return
	if not ctx.has("escort_groups") or ctx.escort_groups[owner.team].is_empty():
		return
	_follow(ctx)
	ctx.handled = true

func _follow(ctx: Dictionary) -> void:
	var sim = ctx.sim
	var goal: Vector2 = sim.base_pos(owner.team)
	var nearest := INF
	var rear := Vector2.LEFT if owner.team == 0 else Vector2.RIGHT
	var groups: Dictionary = ctx.escort_groups[owner.team]
	for center: Vector2 in groups.values():
		var distance: float = owner.pos.distance_squared_to(center)
		if distance < nearest:
			nearest = distance
			goal = center + rear * float(config.follow_distance)
	var step_distance: float = sim._movement_speed(owner) * float(ctx.dt)
	var travel: Vector2 = (sim.clamp_to_field(goal) - owner.pos).limit_length(step_distance)
	travel += sim._separation(owner) * step_distance * 0.65
	ctx.moves[owner.id] = sim.clamp_to_field(owner.pos + travel.limit_length(step_distance))
