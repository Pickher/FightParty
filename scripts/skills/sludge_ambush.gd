extends "res://scripts/skills/skill.gd"
## 潜泥随脚下地表即时生效。只有真正发出背刺才开始显形计时。
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")

func _init() -> void:
	view_fields = ["sludge_exposed_until_tick", "spine_strike_tick"]

func on_spawn(_sim) -> void:
	state.sludge_exposed_until_tick = 0

func modify_weapon(sim, weapon: Dictionary) -> Dictionary:
	# 出手时按脚下地形选择范围，随后同一步铺上的泥不能把贴身攻击改成钻地攻击。
	if not sim.sludge.contains(owner.team, owner.pos):return weapon
	var submerged := weapon.duplicate()
	submerged.footprint_half_size = sim.definitions[owner.kind].size * 0.5
	return submerged

func has_target_priority() -> bool:
	return true

func target_priority(sim, victim: Dictionary) -> int:
	# 优先刺击已经覆盖的目标，其次沿泥追敌。其余沿用普通索敌。
	if owner.pos.distance_to(victim.pos) <= sim.attack_reach(owner, victim, sim._weapon_stats(owner)):
		return 2
	return int(sim.sludge.contains(owner.team, victim.pos))

func before_action(ctx: Dictionary) -> void:
	var sim = ctx.sim
	var left: int = state.sludge_exposed_until_tick - sim.tick
	if left <= 0 or ctx.weapon_engaged:return
	# 没有贴身目标时尽量在泥中等到重新潜行，仍可沿泥追击。
	if sim.sludge.contains(owner.team, owner.pos):
		if ctx.target.is_empty() or not sim.sludge.contains(owner.team, ctx.target.pos):
			ctx.handled = true
		return
	# 被清泥或推离泥地后，只退向剩余显形时间内靠正常移速能赶到的泥面。
	if sim.sludge.pixels.is_empty() and sim.sludge.cells.is_empty():return
	var step: float = sim._march_speed(owner) * ctx.dt
	if step <= 0:return
	var nearest := INF
	var goal := Vector2.ZERO
	for pixel in Sludge.disk(sim, owner.pos, step * left):
		var point := Sludge.center(pixel)
		var distance: float = owner.pos.distance_squared_to(point)
		if distance < nearest and sim.sludge.contains(owner.team, point):
			nearest = distance
			goal = point
	if nearest < INF:
		ctx.moves[owner.id] = owner.pos.move_toward(goal, step)
		ctx.handled = true

func on_attack(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	state.spine_strike_tick = sim.tick
	state.sludge_exposed_until_tick = sim.tick + ceili(float(config.exposure_seconds) * float(sim.rules.tick_rate))
	# 本次范围命中和反隐判断都要看到已显形的攻击者。
	publish()
	return false
