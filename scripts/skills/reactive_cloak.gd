extends "res://scripts/skills/skill.gd"
## 受伤后启动隐形，能量耗尽才显形。基础回能仍按单位自身的恢复规则结算。

func _init() -> void:
	view_fields = ["cloaked"]

func on_survived(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if bool(state.get("cloaked", false)):
		var upkeep: float = float(config.energy_per_second) * float(ctx.dt)
		if not sim.spend_energy(owner, upkeep):
			owner.energy = 0.0
			state.cloaked = false
		return
	if sim.tick < int(state.get("ready_tick", 0)) or float(owner.hp) >= float(sim.catalog[owner.kind].hp):
		return
	if float(owner.energy) < float(config.minimum_energy) or not pay_energy(sim):
		return
	state.cloaked = true
	state.ready_tick = sim.tick + ceili(float(config.cooldown) * float(sim.rules.tick_rate))
