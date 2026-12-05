extends "res://scripts/skills/skill.gd"

## 刷新一模拟步的友军隐形，重叠力场共存，母舰自身不受自己的力场影响。
func on_frame(ctx: Dictionary) -> void:
	for ally in ctx.sim.nearby_team(owner.pos, float(config.radius), int(owner.team)):
		if ally.id != owner.id and ally.hp > 0:
			ally.cloak_field_until_tick = ctx.sim.tick + 1
