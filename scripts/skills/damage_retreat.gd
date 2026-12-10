extends "res://scripts/skills/skill.gd"

func _init() -> void:
	priority = 10

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	var last_hit := int(owner.get("last_hit_tick", -1))
	if ctx.get("support_attacking", false):
		state.last_hit = last_hit
		state.erase("until")
		return false
	if last_hit >= 0 and last_hit > int(state.get("last_hit", -1)):
		state.last_hit = last_hit
		if sim.tick >= int(state.get("until", 0)):
			state.until = sim.tick + ceili(float(config.duration) * float(sim.rules.tick_rate))
			# 复用确定性种子，给撤退落点约三格横向离散。
			var phase := posmod(int(owner.id) * 104729 + last_hit * 8191, 65521)
			var layout: Dictionary = sim.rules.layout
			var offset := (2.0 * float(phase) / 65520.0 - 1.0) * float(config.scatter)
			state.destination = sim.mirror_point(int(owner.team), Vector2(float(layout.spawn_x), float(layout.spawn_y) + offset))
	if sim.tick >= int(state.get("until", 0)):
		return false
	var speed: float = minf(float(config.speed_cap), sim._movement_speed(owner) * float(config.speed_multiplier))
	ctx.moves[owner.id] = owner.pos.move_toward(state.destination, speed * float(ctx.dt))
	return true
