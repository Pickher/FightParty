extends "res://scripts/skills/skill.gd"
## 有限寿命的定点靶机。只扫描场上仍在飞行的普通弹体，不参与单位索敌。

func on_spawn(sim) -> void:
	sim.point_defenses[owner.team][owner.id] = self

func on_removed(sim) -> void:
	sim.point_defenses[owner.team].erase(owner.id)

func before_target(_ctx: Dictionary) -> bool:
	return true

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
	sim.events.append({"type":"point_defense_intercept", "team":first.owner.team, "source_id":first.owner.id,
			"projectile_id":projectile.id, "projectile_kind":projectile.kind, "from":first.owner.pos, "to":start.lerp(end, first_fraction)})
	return true
