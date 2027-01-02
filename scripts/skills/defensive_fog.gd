extends "res://scripts/skills/skill.gd"
## 毒雾固定在受击处，脱离施法者独立计时。周期伤害和同队去重交给范围服务。
const Areas = preload("res://scripts/skills/services/area_service.gd")
const EFFECT := "defensive_fog"

func _init() -> void:
	view_fields = ["fog_ready_tick"]

func on_spawn(_sim) -> void:
	state.fog_ready_tick = 0

static func _active(area: Dictionary, tick: int) -> bool:
	return area.config.get("effect") == EFFECT and tick < area.expires_tick

static func allied_clouds(sim, team: int) -> Array[Dictionary]:
	var clouds: Array[Dictionary] = []
	for area in sim.skill_areas:
		if area.team == team and _active(area, sim.tick):clouds.append(area)
	return clouds

static func _inside(area: Dictionary, point: Vector2) -> bool:
	return point.distance_squared_to(area.pos) <= area.config.radius * area.config.radius

## 只减免从同一片己方雾外打到雾内的伤害。每次命中最多减免一次。
static func multiplier(sim, team: int, origin: Vector2, impact: Vector2) -> float:
	for area in sim.skill_areas:
		if area.team == team and _active(area,sim.tick) and _inside(area,impact) and not _inside(area,origin):
			return 1.0 - float(area.config.damage_reduction)
	return 1.0

## 雾尚未生成时，也用预计雾区的边界判定来袭攻击是否来自远处。
static func can_trigger(sim, victim: Dictionary, origin: Vector2, impact: Vector2) -> bool:
	if not victim.has("fog_ready_tick") or sim.tick < victim.fog_ready_tick:return false
	var radius: float = sim.definitions[victim.kind].skills[EFFECT].radius
	return origin.distance_squared_to(impact) > radius * radius

func try_cast(sim, point := Vector2.INF) -> bool:
	if owner.hp <= 0 or sim.tick < state.fog_ready_tick or sim.is_interfered(owner):return false
	if not point.is_finite():point=owner.pos
	# 只要自己已经在雾内就不重复施放，包括本步刚由另一只验尸官释放的雾。
	for area in sim.skill_areas:
		if _active(area,sim.tick) and (_inside(area,point) or _inside(area,owner.pos)):return false
	if not pay_energy(sim):return false
	state.fog_ready_tick = sim.tick + ceili(config.cooldown * sim.rules.tick_rate)
	var zone := {"effect":EFFECT, "duration":config.duration, "radius":config.radius,
		"damage_reduction":config.damage_reduction, "target_layers":["air"], "immune_same_kind":true,
		"combat_requires_target":true,
		"damage_type":"spell", "damage":config.damage_per_second * config.duration,
		"bonus_tags":{"biological":config.biological_bonus * config.duration}}
	Areas.launch(sim, owner, point, zone)
	var area: Dictionary = sim.skill_areas.back()
	area.expires_tick = sim.tick + ceili(config.duration * sim.rules.tick_rate)
	sim.events.append({"type":"skill_used","skill":id,"id":owner.id,"team":owner.team,
		"pos":point,"expires_tick":area.expires_tick})
	return true

func on_survived(ctx: Dictionary) -> void:
	var impact: Vector2 = ctx.get("ranged_impact",Vector2.INF)
	if impact.is_finite():try_cast(ctx.sim, impact)
