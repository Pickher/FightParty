extends "res://scripts/skills/skill.gd"
## 可移动的埋地单位在地下行军或养伤，只有回到地表才能攻击。

func _init() -> void:
	priority = 30
	view_fields = ["burrowed", "burrow_phase", "burrow_until_tick", "burrow_duration_ticks", "health_regen"]

func on_spawn(sim) -> void:
	state.burrow_phase = "surface"
	state.burrowed = false
	state.recovering = false
	state.burrow_until_tick = 0
	state.burrow_duration_ticks = maxi(1, ceili(float(config.transition_seconds) * sim.rules.tick_rate))

func _start(sim, phase: String) -> void:
	var duration: int = state.burrow_duration_ticks
	# 行军下潜途中遭遇敌人，或出土途中再次残血，按已经完成的深度反向播放。
	if state.burrow_phase in ["digging", "emerging"]:
		duration = clampi(duration - (int(state.burrow_until_tick) - sim.tick), 1, duration)
	state.burrow_phase = phase
	state.burrow_until_tick = sim.tick + duration
	state.burrowed = false
	state.erase("health_regen")
	owner.locked_target_id = 0

func on_frame(ctx: Dictionary) -> void:
	if ctx.sim.tick < state.burrow_until_tick:
		return
	match state.burrow_phase:
		"digging":
			state.burrow_phase = "buried"
			state.burrowed = true
			# 覆盖自然回复，不额外叠加一份回血。
			state.health_regen = float(config.burrow_regen)
		"emerging":
			state.burrow_phase = "surface"

func on_target(ctx: Dictionary) -> void:
	var sim = ctx.sim
	var full: float = sim.definitions[owner.kind].max_hp
	if owner.hp < full * float(config.retreat_ratio):
		state.recovering = true
	elif owner.hp > full * float(config.rejoin_ratio):
		state.recovering = false

	# 复用本次索敌结果。基地不在单位列表里，按基地边缘判断，途经空路点不会出土。
	var contact: bool = not ctx.target.is_empty()
	if not contact:
		var weapon: Dictionary = sim._search_stats(owner)
		var reach: float = sim.discovery_range(owner, weapon) + float(sim.rules.layout.base_radius)
		contact = weapon.attacks_base and owner.pos.distance_squared_to(sim.base_pos(1-owner.team)) <= reach * reach
	# 行军中遇敌后短暂保留接触记录，避免目标在射程边缘进出时反复下潜。
	if contact:
		state.last_contact_tick = sim.tick
	var last_combat := maxi(int(state.get("last_contact_tick", -1000000)), int(owner.last_hit_tick))
	var disengaged: bool = not contact and sim.tick - last_combat > float(config.disengage_seconds) * sim.rules.tick_rate
	if state.burrow_phase == "surface":
		if not state.recovering and not disengaged:
			return
		_start(sim, "digging")
	elif state.burrow_phase == "emerging":
		if state.recovering:
			_start(sim, "digging")
	elif contact and not state.recovering:
		_start(sim, "emerging")

	ctx.armed = false
	# 养伤时遇敌留在地下，避免冲入敌阵。脱战后即使尚未回满也可跟随队伍。
	if not state.burrowed or contact:
		ctx.can_act = false

func movement_multiplier(_sim) -> float:
	return 0.0 if state.burrow_phase in ["digging", "emerging"] else 1.0
