extends "res://scripts/skills/skill.gd"
## 只在未接敌的行军途中给附近铺泥者让出前排。取最靠前的同伴，避免被后续增援拖住。
func after_action(ctx: Dictionary) -> void:
	if ctx.weapon_engaged or not ctx.target.is_empty() or not ctx.moves.has(owner.id):
		return
	var move: Vector2 = ctx.moves[owner.id] - owner.pos
	if move.is_zero_approx():return
	var forward: Vector2 = owner.pos.direction_to(ctx.goal)
	var sim = ctx.sim
	var pace := -INF
	for ally in sim.nearby_team(owner.pos, config.radius, owner.team):
		if ally.hp <= 0 or not sim.definitions[ally.kind].skills.has("sludge_trail"):continue
		var offset: Vector2 = ally.pos - owner.pos
		var spacing: float = sim.body_radius(owner) + sim.body_radius(ally)
		pace = maxf(pace, offset.dot(forward) / spacing)
		if pace >= 1.0:return
	# 前排停住也能继续前进。只缩短本步位移，不倒退、不传送。
	if pace > -INF:
		ctx.moves[owner.id] = owner.pos + move * maxf(config.min_pace, pace)
