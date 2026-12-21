extends "res://scripts/skills/skill.gd"
## 施法时预留目标，全员本步行动和伤亡结算完毕后才临时改变战斗阵营。
const Sequences = preload("res://scripts/skills/services/attack_sequence_service.gd")
const AttackCycle = preload("res://scripts/units/attack_cycle.gd")
const IMMUNE_TAGS := ["massive", "heroic", "detector", "worker", "frenzied", "unstoppable", "hallucination", "neural_immune"]

func _init() -> void:
	priority = 20
	view_fields = ["neural_target_id", "neural_until_tick"]

func _eligible(sim, enemy: Dictionary) -> bool:
	if enemy.team == owner.team or enemy.hp < config.min_hp or enemy.hp <= 0 or sim.is_structure(enemy):
		return false
	if enemy.has("neural_controller_id") or enemy.has("neural_target_id") or enemy.get("owner_dependent", false):
		return false
	if sim.tick < int(enemy.get("invulnerable_until_tick", 0)) or sim.definitions[enemy.kind].skills.has("detector"):
		return false
	for tag in IMMUNE_TAGS:
		if sim.has_tag(enemy, tag):
			return false
	return true

func _find_target(sim) -> Dictionary:
	var best: Dictionary = {}
	var best_rank: Array = []
	for enemy in sim.visible_enemies_near(owner.pos, config.search_range, owner.team):
		if not _eligible(sim, enemy):
			continue
		var base: Dictionary = sim.catalog[sim.evolution_sources.get(enemy.kind, enemy.kind)]
		var value := float(base.cost) / maxi(1, int(base.get("spawn_count", 1)))
		if sim.evolution_sources.has(enemy.kind):
			value += float(base.evolution_cost)
		var distance: float = owner.pos.distance_to(enemy.pos)
		# 能立即控制的优先，再按单体矿价、距离、稳定编号选取。
		var rank := [int(distance > config.range), -value, distance, int(enemy.id)]
		if best_rank.is_empty() or rank < best_rank:
			best = enemy
			best_rank = rank
	return best

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if state.has("neural_target_id"):
		sim.mark_engaged(owner)
		sim._tick_attack_clock(owner, ctx.dt)
		return true
	if owner.has("neural_controller_id") or owner.get("last_spell_tick", -1) == sim.tick or not can_pay_energy(sim):
		return false
	var victim := _find_target(sim)
	if victim.is_empty():
		return false
	var gap: float = owner.pos.distance_to(victim.pos) - float(config.range)
	if gap > 0.0:
		# 搜索圈大于施法圈。遵守定身、移速和地面碰撞，走到射程内才扣能。
		var stride := minf(gap + 0.00001, sim._march_speed(owner) * float(ctx.dt))
		var direction: Vector2 = owner.pos.direction_to(victim.pos)
		if sim.definitions[owner.kind].layer == "ground":
			direction = (direction + sim._separation(owner) * 0.65).limit_length(1.0)
			if ctx.has("combat_detour_goals"):
				ctx.combat_detour_goals[owner.id] = victim.pos
		ctx.moves[owner.id] = sim.clamp_to_field(owner.pos + direction * stride)
		sim._tick_attack_clock(owner, ctx.dt)
		return true
	if not pay_energy(sim):
		return false
	owner.last_spell_tick = sim.tick
	state.neural_target_id = victim.id
	state.neural_until_tick = sim.tick + ceili(float(config.duration) * float(sim.rules.tick_rate))
	victim.neural_controller_id = owner.id
	sim.neural_links[owner.id] = {"target_id":victim.id, "until":state.neural_until_tick, "team":victim.team, "active":false}
	sim.mark_engaged(owner)
	sim._tick_attack_clock(owner, ctx.dt)
	sim.events.append({"type":"skill_used", "skill":id, "id":owner.id, "target":victim.id, "team":owner.team})
	return true

func on_interrupted(sim) -> void:
	if sim.neural_links.has(owner.id):
		sim.neural_links[owner.id].cancelled = true

func on_removed(sim) -> void:
	on_interrupted(sim)

static func _switch_team(sim, unit: Dictionary, team: int, changed: Dictionary) -> void:
	sim.skill_system.interrupt(sim, unit)
	sim.unit_model(unit).cancel_attack()
	unit.team = team
	unit.locked_target_id = 0
	unit.attack_target_id = 0
	unit.erase("engage_id")
	unit.erase("march_stage")
	unit.erase("beam_state")
	sim.ground_detours.erase(unit.id)
	changed[unit.id] = team

static func _clear_friendly_fire(sim, changed: Dictionary) -> void:
	# 未出手的段和旧锁立即取消。已射出的弹体保持发射快照，按命中时敌我关系过滤。
	for shooter in sim.units:
		if changed.get(shooter.locked_target_id, -1) == shooter.team:
			shooter.locked_target_id = 0
	var kept: Array = []
	for shot in sim.attack_sequences:
		if changed.has(shot.source_id):
			continue
		if changed.get(shot.target_id, -1) != shot.team:
			kept.append(shot)
			continue
		var old := Sequences.source_and_state(sim, shot)
		if not old.is_empty() and old.state.attack_serial == shot.serial:
			AttackCycle.cancel_attack(old.state)
			old.state.locked_target_id = 0
	sim.attack_sequences = kept

## 在移除死亡单位和加入召唤物之后调用。这里只按 ID 保存联系，不复制或重新生成受控单位。
static func settle(sim) -> void:
	if sim.neural_links.is_empty():
		return
	var changed := {}
	for caster_id in sim.neural_links.keys():
		var link: Dictionary = sim.neural_links[caster_id]
		var caster = sim.unit_instances.get(caster_id)
		var target = sim.unit_instances.get(link.target_id)
		var ended: bool = (caster == null or target == null or sim.tick >= link.until or link.get("cancelled", false)
				or sim.is_interfered(caster.state))
		if not ended:
			if not link.active:
				target.state.neural_original_team = link.team
				_switch_team(sim, target.state, caster.state.team, changed)
				link.active = true
			continue
		if target != null:
			target.state.erase("neural_controller_id")
			target.state.erase("neural_original_team")
			if link.active:
				_switch_team(sim, target.state, link.team, changed)
		if caster != null:
			var component = sim.skill_system.get_component(caster.state, "neural_parasite")
			if component != null:
				component.state.erase("neural_target_id")
				component.state.erase("neural_until_tick")
				sim.skill_system.publish(caster.state)
		sim.neural_links.erase(caster_id)
	if not changed.is_empty():
		_clear_friendly_fire(sim, changed)
		sim._build_buckets()
