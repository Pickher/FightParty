extends "res://scripts/skills/skill.gd"
## 主动法术共享决策顺序。每步只处理一项有效施法，有吞噬能力时可先补能。

func configure(skill_id: String, unit: Dictionary, parameters: Dictionary) -> void:
	super.configure(skill_id, unit, parameters)
	priority = int(config.get("cast_priority", priority))

func on_frame(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if owner.get("last_spell_tick", -1) == sim.tick or sim.tick < int(state.get("ready_tick", 0)):
		return
	var target := find_target(sim)
	if target.is_empty():
		return
	if not can_pay_energy(sim):
		# 无可用供体时，留给后续花费更低的法术；一次吞噬不足时下步再判断。
		var consume = sim.skill_system.get_component(owner, "consume")
		if consume == null or not consume.refill(ctx):
			return
		owner.last_spell_tick = sim.tick
	if not pay_energy(sim):
		return
	owner.last_spell_tick = sim.tick
	state.ready_tick = sim.tick + ceili(float(config.get("cooldown", 0)) * sim.rules.tick_rate)
	cast(sim, target)

func find_target(_sim) -> Dictionary:
	return {}

func cast(_sim, _target: Dictionary) -> void:
	pass
