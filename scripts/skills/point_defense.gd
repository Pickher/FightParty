extends "res://scripts/skills/skill.gd"
## 拦截进入防区的敌方弹体。定点靶机独占行动，舰载近防与普通武器并行。
var registered_team: int

func on_spawn(sim) -> void:
	registered_team = owner.team
	sim.point_defenses[registered_team][owner.id] = self

func on_frame(ctx: Dictionary) -> void:
	if owner.team != registered_team:
		on_removed(ctx.sim)
		on_spawn(ctx.sim)

func on_removed(sim) -> void:
	sim.point_defenses[registered_team].erase(owner.id)

func before_target(_ctx: Dictionary) -> bool:
	return not config.get("mobile", false)

static func intercept(sim, projectile: Dictionary, start: Vector2) -> bool:
	var drones: Dictionary = sim.point_defenses[1 - int(projectile.team)]
	if drones.is_empty() or projectile.impact_time <= projectile.launch_time:
		return false
	var weapon: Dictionary = projectile.weapon
	if not bool(weapon.delivery.get("interceptable", true)) or float(weapon.damage) <= 0:
		return false
	var first = null
	var first_fraction := INF
	var end: Vector2 = projectile.pos
	for drone in drones.values():
		if drone.owner.hp <= 0 or float(weapon.damage) >= float(drone.config.max_projectile_damage):
			continue
		if sim.tick < int(drone.state.get("ready_tick",0)) or sim.is_interfered(drone.owner):
			continue
		if not drone.can_pay_energy(sim):
			continue
		var radius := float(drone.config.radius)
		var center: Vector2 = drone.owner.pos
		var hit := 0.0
		if center.distance_squared_to(start) > radius * radius:
			if start.is_equal_approx(end):
				continue
			hit = Geometry2D.segment_intersects_circle(start, end, center, radius)
		if hit >= 0.0 and (hit < first_fraction or (hit == first_fraction and drone.owner.id < first.owner.id)):
			first = drone
			first_fraction = hit
	if first == null or not first.pay_energy(sim):
		return false
	if first.config.has("cooldown"):
		first.state.ready_tick = sim.tick + ceili(float(first.config.cooldown) * float(sim.rules.tick_rate))
	sim.events.append({"type":"point_defense_intercept", "team":first.owner.team, "source_id":first.owner.id,
			"projectile_id":projectile.id, "projectile_kind":projectile.kind, "from":first.owner.pos, "to":start.lerp(end, first_fraction)})
	return true
