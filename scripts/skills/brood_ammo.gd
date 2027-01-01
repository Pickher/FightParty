extends "res://scripts/skills/skill.gd"
## 一只母体只有一份弹仓。孵化和装填都不占用转化生产线。
var reservations := {}
var pending: Array[int] = []
var _release_count := 0

func _init() -> void:
	view_fields = ["brood_ammo", "brood_alert", "brood_progress_ticks"]

func on_spawn(sim) -> void:
	state.brood_ammo = int(config.initial)
	state.brood_progress_ticks = 0
	state.brood_alert = false
	state.safe_since = -1
	sim.brood_carriers[owner.id] = self

func on_removed(sim) -> void:
	sim.brood_carriers.erase(owner.id)

func on_death(_ctx: Dictionary) -> void:
	# 此时本步已发射的弹药已扣除，尚未入仓的爆鼠仍在地面。
	_release_count = state.brood_ammo
	state.brood_ammo = 0
	state.brood_progress_ticks = 0
	reservations.clear()
	pending.clear()

func consume(_sim) -> bool:
	if state.brood_ammo <= 0:return false
	state.brood_ammo -= 1
	publish()
	return true

func can_reserve(rat_id: int) -> bool:
	return not state.brood_alert and (reservations.has(rat_id) or state.brood_ammo + reservations.size() < config.capacity)

func can_reach(sim, rat: Dictionary) -> bool:
	# 允许跟随移动中的母体装填，结算前后使用同一段体表距离。
	return owner.pos.distance_to(rat.pos) <= sim.body_radius(owner) + sim.body_radius(rat) + config.load_margin

func _watch(sim) -> void:
	var radius: float = config.safe_radius if state.brood_alert else config.alert_radius
	for threat in sim.visible_enemies_near(owner.pos, radius, owner.team):
		if threat.hp <= 0 or sim.is_structure(threat) or sim.definitions[threat.kind].layer != "ground":continue
		state.safe_since = -1
		state.brood_alert = true
		reservations.clear()
		return
	if not state.brood_alert:return
	if state.safe_since < 0:state.safe_since = sim.tick
	if sim.tick - state.safe_since >= ceili(config.safe_seconds * sim.rules.tick_rate):
		state.brood_alert = false
		state.safe_since = -1

func on_frame(ctx: Dictionary) -> void:
	var sim = ctx.sim
	_watch(sim)
	if state.brood_ammo >= config.capacity:return
	state.brood_progress_ticks += 1
	if state.brood_progress_ticks < ceili(config.production_seconds * sim.rules.tick_rate):return
	state.brood_progress_ticks = 0
	state.brood_ammo += 1
	# 自产优先。撤销最后一个多余预约，地面爆鼠不会因此消失。
	if state.brood_ammo + reservations.size() > config.capacity:
		reservations.erase(reservations.keys().back())
	sim.events.append({"type":"brood_hatched", "id":owner.id, "team":owner.team, "ammo":state.brood_ammo})

## 攻击和伤亡统一结算后，只有仍然活着且完成装填的爆鼠才进仓。入仓不计死亡。
func settle_loads(sim) -> void:
	# 伤亡结算已腾出母体的位置。现在生成普通爆鼠，避免被幸存者列表覆盖。
	if _release_count > 0:
		for rat in sim.assimilation.spawn_near(sim,owner.team,config.rat_kind,owner.pos,_release_count):
			sim.events.append({"type":"brood_released", "id":owner.id, "rat_id":rat.id,
				"team":owner.team, "from":owner.pos, "to":rat.pos})
		_release_count = 0
		return
	for rat_id in pending:
		var rat: Dictionary = sim.by_id.get(rat_id,{})
		if owner.hp <= 0 or rat.is_empty() or rat.hp <= 0 or rat.team != owner.team:continue
		if not reservations.has(rat_id) or state.brood_alert or state.brood_ammo >= config.capacity:continue
		if sim.is_interfered(owner) or sim.is_interfered(rat):continue
		if not can_reach(sim,rat):continue
		reservations.erase(rat_id)
		state.brood_ammo += 1
		sim.units.erase(rat)
		sim.by_id.erase(rat_id)
		sim.events.append({"type":"brood_loaded", "id":owner.id, "rat_id":rat_id,
			"team":owner.team, "ammo":state.brood_ammo, "from":rat.pos, "to":owner.pos})
	pending.clear()
