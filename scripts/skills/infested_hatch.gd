extends "res://scripts/skills/skill.gd"
## 感染孵化。卵留在产下时的位置，孵化倒计时和孵化后的寿命互相独立。
const Summons = preload("res://scripts/skills/services/summon_service.gd")

func _init() -> void:
	priority = 30

func on_spawn(sim) -> void:
	state.ready_tick = sim.tick + ceili(float(config.initial_cooldown) * sim.rules.tick_rate)

func _enabled() -> bool:
	return owner.get("infestor_tactic", "hatch") == "hatch"

func modify_weapon(_sim, weapon: Dictionary) -> Dictionary:
	# 让无普攻的宿主走到产卵范围内，避免在更远的控场法术射程处停步。
	if not _enabled() or float(weapon.damage) > 0.0 or float(weapon.range) <= float(config.range):
		return weapon
	var adjusted := weapon.duplicate()
	adjusted.range = config.range
	return adjusted

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if not _enabled() or int(owner.get("neural_target_id", 0)) > 0:
		return false
	if sim.tick < int(state.ready_tick) or not can_pay_energy(sim):
		return false
	for enemy in sim.visible_enemies_near(owner.pos, config.range, owner.team):
		if enemy.hp <= 0 or sim.has_tag(enemy, "hallucination") or sim.tick < int(enemy.get("invulnerable_until_tick", 0)):
			continue
		var accepted := Summons.queue(sim, owner, str(config.kind), 1, owner.pos,
				{"spawn_radius":0.0, "lifetime":config.lifetime})
		if accepted == 0:
			return false
		# 产卵时锁定阵营。施法者死亡或转队不取消已经产下的卵。
		var egg: Dictionary = sim.spawn_queue.back()
		egg.laid_tick = sim.tick
		egg.hatch_tick = sim.tick + ceili(float(config.hatch_delay) * sim.rules.tick_rate)
		pay_energy(sim)
		state.ready_tick = sim.tick + ceili(float(config.cooldown) * sim.rules.tick_rate)
		sim.mark_engaged(owner)
		sim.events.append({"type":"skill_used","skill":id,"id":owner.id,"team":owner.team,"to":owner.pos})
		return true
	return false

func contributes_damage() -> bool:
	return _enabled()
