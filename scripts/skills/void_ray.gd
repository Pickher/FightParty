extends "res://scripts/skills/skill.gd"
## 先知只为附近友军正在交手的一波部队开启武器，波次固定到退回护航为止。

var beam: Dictionary
var approach_id := 0
var ally_id := 0
var retaliation_by_kind: Dictionary = {}

func _init() -> void:
	priority = 5
	view_fields = ["void_ray_active", "void_ray_wave", "energy_regen"]

func on_spawn(sim) -> void:
	beam = sim.definitions[owner.kind].weapons[config.mode_id].to_data()
	state.void_ray_active = false

func _ground_unit(sim, unit: Dictionary) -> bool:
	return (unit.hp > 0 and sim.tick >= int(unit.get("invulnerable_until_tick", 0))
			and sim.catalog[unit.kind].layer == "ground" and not sim.is_structure(unit))

func _in_combat(sim, ally: Dictionary) -> bool:
	var last_combat := maxi(int(ally.get("last_engaged_tick", -1000000)), int(ally.last_hit_tick))
	return sim.tick - last_combat <= sim.rules.tick_rate

## 以最近一个有战斗对象的友军为准。既接受已锁定敌人，也接受刚受袭而尚未还手的友军。
func _contact(sim) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	for ally in sim.nearby_team(owner.pos, config.ally_range, owner.team):
		if ally.id == owner.id or ally.hp <= 0 or sim.is_structure(ally):
			continue
		if not _in_combat(sim, ally):
			continue
		var distance: float = owner.pos.distance_squared_to(ally.pos)
		if distance >= best_distance:
			continue
		var target: Dictionary = sim.by_id.get(ally.locked_target_id, {})
		if target.is_empty() or target.team == owner.team or not _ground_unit(sim, target) or not sim.is_visible_to(owner.team, target):
			target = {}
			var nearest := INF
			var reach := maxf(float(config.ally_range), float(sim._search_stats(ally).range))
			for enemy in sim.visible_enemies_near(ally.pos, reach, ally.team):
				if not _ground_unit(sim, enemy):
					continue
				var separation: float = enemy.pos.distance_squared_to(ally.pos)
				if separation < nearest or (separation == nearest and enemy.id < target.id):
					target = enemy
					nearest = separation
		if not target.is_empty():
			best = target
			best_distance = distance
			ally_id = ally.id
	return best

func _prepare_approach(sim) -> void:
	if owner.energy > float(config.activation_energy):
		if approach_id != 0:
			var ally: Dictionary = sim.by_id.get(ally_id, {})
			var target: Dictionary = sim.by_id.get(approach_id, {})
			if (not ally.is_empty() and ally.hp > 0 and _in_combat(sim, ally)
					and owner.pos.distance_squared_to(ally.pos) <= float(config.ally_range) ** 2
					and not target.is_empty() and _ground_unit(sim, target) and sim.is_visible_to(owner.team, target)):
				return
		var contact := _contact(sim)
		if not contact.is_empty():
			approach_id = contact.id
			state.void_ray_wave = contact.wave_id
			return
	if approach_id != 0:
		_close()

## 所有开启射线的先知共用一次步初统计。固定建筑不属于出兵波次。
func _wave_members(ctx: Dictionary) -> Array:
	if not ctx.has("void_ray_enemy_waves"):
		var waves: Array[Dictionary] = [{}, {}]
		for unit in ctx.sim.units:
			if unit.hp <= 0 or ctx.sim.is_structure(unit):
				continue
			var team: Dictionary = waves[unit.team]
			if not team.has(unit.wave_id):
				team[unit.wave_id] = []
			team[unit.wave_id].append(unit)
		ctx.void_ray_enemy_waves = waves
	return ctx.void_ray_enemy_waves[1 - int(owner.team)].get(state.void_ray_wave, [])

func on_frame(ctx: Dictionary) -> void:
	var sim = ctx.sim
	if not state.void_ray_active:
		_prepare_approach(sim)
		return
	var members := _wave_members(ctx)
	if members.is_empty():
		_close()
		return
	_drain(ctx)
	if not state.void_ray_active:
		return
	# 射程外先飞向已知交战点；目标死亡后只从同一波、当前可见的地面敌军中选替代。
	var target: Dictionary = sim.by_id.get(approach_id, {})
	if not target.is_empty() and _ground_unit(sim, target) and sim.is_visible_to(owner.team, target):
		return
	approach_id = 0
	var nearest := INF
	for enemy in members:
		if not _ground_unit(sim, enemy) or not sim.is_visible_to(owner.team, enemy):
			continue
		var distance: float = owner.pos.distance_squared_to(enemy.pos)
		if distance < nearest or (distance == nearest and enemy.id < approach_id):
			approach_id = enemy.id
			nearest = distance

func _drain(ctx: Dictionary) -> void:
	ctx.sim.spend_energy(owner, minf(float(owner.energy), float(config.energy_per_second) * float(ctx.dt)))
	if owner.energy <= 0.0:
		_close()

func _close() -> void:
	state.void_ray_active = false
	state.erase("void_ray_wave")
	state.erase("energy_regen")
	approach_id = 0
	ally_id = 0
	owner.locked_target_id = 0
	owner.erase("beam_state")

func on_interrupted(_sim) -> void:
	if state.void_ray_active or approach_id != 0:
		_close()

func before_target(ctx: Dictionary) -> bool:
	ctx.support_attacking = approach_id != 0
	return false

## 借用本步武器索敌与射程判定。接近期间可以移动，首次能够开火时才付费。
func before_action(ctx: Dictionary) -> void:
	if state.void_ray_active or approach_id == 0:
		return
	if owner.energy <= float(config.activation_energy):
		# 天启也可能在同一步先消耗能量。
		_close()
		ctx.handled = true
		return
	if not ctx.weapon_engaged or not ctx.can_act or not ctx.armed or ctx.target.is_empty():
		ctx.armed = false
		return
	if not pay_energy(ctx.sim):
		_close()
		ctx.handled = true
		return
	state.void_ray_active = true
	state.energy_regen = 0.0
	ctx.sim.events.append({"type":"skill_used", "skill":id, "id":owner.id, "team":owner.team})
	_drain(ctx)

func modify_weapon(_sim, weapon: Dictionary) -> Dictionary:
	return beam if approach_id != 0 or state.void_ray_active else weapon

func can_target(sim, victim: Dictionary) -> bool:
	return state.has("void_ray_wave") and victim.get("wave_id", -1) == state.void_ray_wave and _ground_unit(sim, victim)

func select_target(sim, target: Dictionary) -> Dictionary:
	if approach_id != 0 and target.is_empty():
		var contact: Dictionary = sim.by_id.get(approach_id, {})
		if not contact.is_empty() and sim._can_hit_unit(owner, contact, beam):
			return contact
	return target

func has_target_priority() -> bool:
	return approach_id != 0 or state.void_ray_active

func target_priority(sim, victim: Dictionary) -> int:
	var in_range: bool = owner.pos.distance_squared_to(victim.pos) <= float(beam.range) ** 2
	var preferred: bool = sim.definitions[victim.kind].armor_type == "light" and can_retaliate(sim, victim, "air", retaliation_by_kind)
	return 1 + 2 * int(in_range) + int(preferred)

func contributes_damage() -> bool:
	return state.void_ray_active
