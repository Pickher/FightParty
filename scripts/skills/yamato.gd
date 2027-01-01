extends "res://scripts/skills/skill.gd"

enum TargetTier { FALLBACK, STRUCTURE, UNIT }
const TARGET_FILTER := {"target_layers": ["ground", "air"], "attacks_structures": true}

func step(sim, unit: Dictionary, hits: Dictionary) -> bool:
	var rate: float = float(sim.rules.tick_rate)
	if state.has("yamato_target"):
		var target = sim.by_id.get(int(state.yamato_target))
		if target == null or target.team == unit.team or not sim.is_visible_to(unit.team, target):
			state.erase("yamato_target")
			state.erase("yamato_fire_tick")
			return false
		if sim.tick < int(state.yamato_fire_tick):
			return true
		var raw: float = float(config.damage)
		raw *= sim.queue_hit(hits, target, raw, false, false, 0.0, 1.0, 0, unit, null, unit.pos)
		var weapon := {"damage": raw}
		var amount: float = sim.expected_damage(weapon, target)
		sim.damage_done[int(unit.team)] += amount
		sim.events.append({"type":"attack_hit","id":target.id,"kind":unit.kind,"team":unit.team,"strike":0,"amount":amount})
		sim.events.append({"type":"yamato","from":unit.pos,"to":target.pos,"kind":unit.kind,"team":unit.team})
		state.erase("yamato_target")
		state.erase("yamato_fire_tick")
		state.yamato_ready_tick = sim.tick + ceili(float(config.cooldown_seconds) * rate)
		return true
	if sim.tick < int(state.get("yamato_ready_tick", 0)):
		return false
	var target := _pick_ready_target(sim, unit)
	if target.is_empty():
		return false
	if not pay_energy(sim): return false
	state.erase("fallback_ready_tick")
	state.yamato_target = target.id
	state.yamato_fire_tick = sim.tick + ceili(float(config.channel_seconds) * rate)
	sim.events.append({"type":"yamato_charge","id":unit.id,"target":target.id,"team":unit.team})
	return true

func on_interrupted(_sim) -> void:
	state.erase("yamato_target")
	state.erase("yamato_fire_tick")
	state.erase("fallback_ready_tick")

func _pick_ready_target(sim, unit: Dictionary) -> Dictionary:
	var reach: float = float(config.range)
	var immediate_hp := float(config.min_target_hp)
	var fallback_hp := float(config.get("fallback_min_target_hp", immediate_hp))
	var best: Dictionary = {}
	var best_tier := -1
	var best_health := 0.0
	for other in sim._nearby(unit.pos, reach):
		if other.team == unit.team or not sim._can_hit_unit(unit, other, TARGET_FILTER):
			continue
		var health: float = float(other.hp) + float(other.get("shield", 0.0))
		var tier := TargetTier.FALLBACK
		if health >= immediate_hp:
			tier = TargetTier.STRUCTURE if sim.is_structure(other) else TargetTier.UNIT
		elif health < fallback_hp:
			continue
		if tier > best_tier or (tier == best_tier and
				(health > best_health or (health == best_health and int(other.id) < int(best.id)))):
			best = other
			best_tier = tier
			best_health = health

	# 空场清除等待。高血盾目标随时可以开始引导，低档则在到点时使用当步的最佳目标。
	if best_tier != TargetTier.FALLBACK:
		state.erase("fallback_ready_tick")
		return best
	if not state.has("fallback_ready_tick"):
		var delay_ticks := ceili(float(config.get("fallback_delay_seconds", 0.0)) * float(sim.rules.tick_rate))
		state.fallback_ready_tick = sim.tick + delay_ticks
	return best if sim.tick >= int(state.fallback_ready_tick) else {}

func _init() -> void:
	priority=10
	view_fields=["yamato_target","yamato_fire_tick","yamato_ready_tick"]
func before_target(ctx: Dictionary) -> bool:
	if not step(ctx.sim,owner,ctx.hits):return false
	ctx.sim.mark_engaged(owner)
	ctx.sim._tick_attack_clock(owner,ctx.dt)
	return true

## 引导进度 0～1；不在引导时为 -1。供界面画蓄能光圈。
static func charge(sim, unit: Dictionary) -> float:
	if not unit.has("yamato_target"):
		return -1.0
	var total: float = float(sim.catalog[unit.kind].skills.yamato.channel_seconds) * float(sim.rules.tick_rate)
	return clampf(1.0 - float(int(unit.yamato_fire_tick) - sim.tick) / total, 0.0, 1.0)
