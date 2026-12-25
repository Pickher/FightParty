extends "res://scripts/skills/skill.gd"

func multiplier(sim, weapon: Dictionary, target: Dictionary) -> float:
	if config.is_empty():return 1.0
	# 相邻两次出手之间包含本轮发射过程。只看冷却会让长出手武器在下一轮前丢失增伤。
	var cycle := float(weapon.interval) + float(weapon.windup) + float(weapon.attack_duration) + float(weapon.backswing)
	var window := ceili(cycle * float(sim.rules.tick_rate)) + 2
	if int(state.get("ramp_target",0)) != int(target.id) or sim.tick - int(state.get("ramp_last_tick",0)) > window:
		state.ramp_target=target.id
		state.ramp_start_tick=sim.tick
	state.ramp_last_tick=sim.tick
	return minf(float(config.max_multiplier),1.0+float(config.per_second)*float(sim.tick-int(state.ramp_start_tick))/float(sim.rules.tick_rate))

func damage_multiplier(ctx: Dictionary) -> float: return multiplier(ctx.sim,ctx.weapon,ctx.target)

func _init() -> void:
	view_fields=["ramp_target","ramp_start_tick","ramp_last_tick"]
