extends "res://scripts/skills/skill.gd"
## 只抵消真正会致死的一击。生命值已经扣除了本步先前各次命中的伤害。

func prevent_fatal(sim, remaining_hp: float, hp_damage: float) -> float:
	if hp_damage <= 0.0:
		return hp_damage
	if sim.tick < int(state.get("protected_until", 0)):
		return 0.0
	if bool(state.get("spent", false)) or remaining_hp <= 0.0 or hp_damage < remaining_hp:
		return hp_damage
	state.spent = true
	state.protected_until = sim.tick + ceili(float(config.duration) * float(sim.rules.tick_rate))
	return 0.0

func on_survived(ctx: Dictionary) -> void:
	if ctx.sim.tick < int(state.get("protected_until", 0)):
		var max_hp: float = ctx.sim.catalog[owner.kind].hp
		owner.hp = minf(max_hp, float(owner.hp) + float(config.healing_per_second) * float(ctx.dt))
