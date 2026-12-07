extends "res://scripts/skills/skill.gd"
## 阵营共享探测。带监察模式的侦测单位停驻后扩大范围，其他探测器始终使用固定半径。

func _init() -> void:
	priority = 80
	view_fields = ["watch_state"]

func on_spawn(sim) -> void:
	if int(config.get("min_level", 1)) <= 1:
		_register(sim)
	if config.has("deployed_radius"):
		state.watch_state = "mobile"

func on_tower_upgrade(sim, level: int) -> void:
	if level == int(config.get("min_level", 1)):
		_register(sim)

func _mobile_radius(sim) -> float:
	if config.has("range_bonus"):
		return float(sim.definitions[owner.kind].primary_weapon_data.range) + float(config.range_bonus)
	return float(config.radius)

func _register(sim) -> void:
	sim.detectors[owner.team][owner.id] = {"unit": owner, "radius": _mobile_radius(sim)}

func on_removed(sim) -> void:
	sim.detectors[owner.team].erase(owner.id)

func on_frame(ctx: Dictionary) -> void:
	if not state.has("watch_state"):
		return
	var sim = ctx.sim
	match state.watch_state:
		"deploying", "packing":
			if sim.tick < state.until_tick:
				return
			var deployed: bool = state.watch_state == "deploying"
			state.watch_state = "deployed" if deployed else "mobile"
			sim.detectors[owner.team][owner.id].radius = config.deployed_radius if deployed else _mobile_radius(sim)
		"mobile":
			if _has_nearby(sim, false, config.deploy_enemy_range, true) and _has_nearby(sim, true, config.deploy_ally_range, true):
				_start_morph(sim, "deploying")
		"deployed":
			if not _has_nearby(sim, true, config.release_ally_range, false) or not _has_nearby(sim, false, config.release_enemy_range, false):
				_start_morph(sim, "packing")

func _start_morph(sim, next_state: String) -> void:
	state.watch_state = next_state
	state.until_tick = sim.tick + ceili(float(config.morph_seconds) * float(sim.rules.tick_rate))

func before_target(_ctx: Dictionary) -> bool:
	return state.has("watch_state") and state.watch_state != "mobile"

## 原图的搜寻范围延伸到目标碰撞边缘；友方侦测器不能相互触发驻留。
func _has_nearby(sim, allied: bool, radius: float, entering: bool) -> bool:
	var side := int(owner.team) if allied else 1 - int(owner.team)
	for unit in sim.nearby_team(owner.pos, radius + sim.max_body_radius, side, owner.team):
		if unit.id == owner.id or unit.hp <= 0 or sim.has_tag(unit, "hallucination") or sim.has_tag(unit, "worker"):
			continue
		if owner.pos.distance_squared_to(unit.pos) > (radius + sim.body_radius(unit)) ** 2:
			continue
		if allied:
			if sim.is_structure(unit) or sim.detectors[side].has(unit.id):
				continue
			if entering and sim.catalog[unit.kind].get("status", "") == "summoned":
				continue
		elif sim.tick < int(unit.get("invulnerable_until_tick", 0)):
			continue
		return true
	return false
