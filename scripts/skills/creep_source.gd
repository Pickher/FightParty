extends "res://scripts/skills/skill.gd"

func on_frame(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if sim.tick < int(state.get("spread_tick", 0)):
		return
	var until: int = sim.tick + ceili(float(config.period) * sim.rules.tick_rate)
	state.spread_tick = until
	sim.support_fields.append({"type":"creep", "pos":owner.pos, "radius":config.radius,
		"multiplier":config.speed_multiplier, "until":until, "team":owner.team})
	# Include the first step of a newly laid patch.
	preload("res://scripts/skills/services/zerg_support_effects.gd").mark_creep(sim, sim.support_fields.back())
