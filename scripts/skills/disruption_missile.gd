extends "res://scripts/skills/targeted_spell.gd"
const Status = preload("res://scripts/skills/services/status_service.gd")
const Projectiles = preload("res://scripts/skills/services/projectile_service.gd")

## 追踪弹只在命中时施加状态。用普通弹体队列，使已发射的导弹在施法者阵亡后继续飞行。
func on_frame(ctx: Dictionary) -> void:
	if not state.get("spent", false):
		super.on_frame(ctx)

func cast(sim, target: Dictionary) -> void:
	state.spent = true
	var delivery := {"type":"projectile", "flight":"distance", "speed":config.launch_speed, "launch_delay":config.get("launch_delay", 0.0),
			"acceleration":config.acceleration, "max_speed":config.max_speed, "tracking":true, "interceptable":false}
	var weapon := {"id":id, "delivery":delivery, "damage":0, "splash":config.get("radius", 0.0),
			"target_layers":["ground", "air"], "attacks_structures":false, "apply_impact_effects":true}
	var sequence := {"source_id":owner.id, "team":owner.team, "kind":owner.kind, "target_id":target.id,
			"weapon":weapon, "impact_skills":{id:config}, "damage_multiplier":1.0}
	var seconds := float(delivery.launch_delay) + Projectiles.flight_seconds(delivery, owner.pos.distance_to(target.pos))
	reserve(sim, target, sim.tick + ceili(seconds * float(sim.rules.tick_rate)) + 1)
	Projectiles.launch(sim, sequence, owner.pos, target.pos, 0, 0.0)
	sim.mark_engaged(owner)
	sim.events.append({"type":"skill_used","skill":id,"id":owner.id,"target":target.id,"team":owner.team})

func eligible(sim, unit: Dictionary) -> bool:
	return unit.hp > 0 and not Status.is_protected(unit, sim.tick) and not sim.is_structure(unit) and sim.tick >= int(unit.get("invulnerable_until_tick", 0))

func reserve(_sim, _target: Dictionary, _until: int) -> void:
	pass
