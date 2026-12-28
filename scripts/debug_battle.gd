extends RefCounted
## 对局中的手动调试。操作在两个固定步之间执行，暂停时也能立即刷新。
const AttackCycle = preload("res://scripts/units/attack_cycle.gd")

static func _release_target(state: Dictionary) -> void:
	AttackCycle.cancel_attack(state)
	state.locked_target_id = 0
	state.attack_target_id = 0
	state.erase("beam_state")

static func _clear_structure(sim, unit: Dictionary) -> void:
	_release_target(unit)
	for key in ["engage_id", "dots", "cloud_until", "cloud_held_tick", "slow_until_tick",
			"cloak_field_until_tick", "scan_revealed_until_tick", "revealed_until_tick"]:
		unit.erase(key)
	var batteries = sim.skill_system.get_component(unit, "independent_weapons")
	if batteries != null:
		for mount in batteries.state.mounts:
			_release_target(mount)

## 只发送死亡画面事件。跳过击杀奖励、战损统计和死亡技能，防止清场触发
## 毒爆虫连爆或再次生成单位。永久建筑保留原有生命、塔等级和侦测组件。
static func clear_units(sim) -> Array:
	if sim.finished:
		return []
	var kept: Array = []
	var deaths: Array = []
	for unit in sim.units:
		if sim.is_structure(unit) and sim.catalog[unit.kind].get("status", "") != "summoned":
			_clear_structure(sim, unit)
			kept.append(unit)
			continue
		unit.hp = 0.0
		deaths.append({"type":"death", "id":unit.id, "team":unit.team, "pos":unit.pos})
	for defense in sim.base_defenses:
		_release_target(defense)

	sim.airlift.clear()
	sim.units = kept
	sim.skill_system.prune(sim, kept)
	sim._prune_unit_instances()
	sim.neural_links.clear()
	sim.ground_detours.clear()
	sim.spawn_queue.clear()
	sim.attack_sequences.clear()
	sim.projectiles.clear()
	sim.attack_waves.clear()
	sim.incendiaries.clear()
	sim.gamma_waves.clear()
	sim.gamma_blasts.clear()
	sim.sludge_cells.clear()
	sim.active_beams.clear()
	sim.skill_areas.clear()
	sim.support_fields.clear()
	sim.radar_scans.clear()
	sim.pending_effects.clear()
	sim.aura_modifiers.clear()
	sim.skill_system.incoming_slows.clear()
	sim.teleports.clear()
	sim.self_destruct.clear()
	sim._build_buckets()
	sim.wave_march.prepare(sim)
	sim.skill_system.end_frame(kept)
	sim.events = deaths
	return deaths

## 基地防御层决定生命上限，必须在恢复生命之前启用。关闭建筑的场次只回核心血。
static func restore_structures(sim) -> void:
	if sim.finished:
		return
	var enabled := bool(sim.rules.get("structures", true))
	for team in range(2):
		sim.base_defenses[team].active = enabled
		sim.bases[team] = sim.base_max_hp(team)
	if not enabled:
		return
	var present := [false, false]
	for unit in sim.units:
		if unit.kind == "treasury":
			unit.hp = sim.catalog.treasury.hp
			unit.shield = sim.catalog.treasury.shield
			present[unit.team] = true
	for team in range(2):
		if not present[team]:
			var rebuilt: Dictionary = sim._place_structure(team, "treasury", "treasury")
			rebuilt.debug_restored = true
	sim._build_buckets()
