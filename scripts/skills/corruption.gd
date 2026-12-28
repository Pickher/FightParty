extends "res://scripts/skills/skill.gd"
const Status = preload("res://scripts/skills/services/status_service.gd")
## 腐化是一项独立的自动施法，可选中普通武器无法攻击的地面部队。

func before_action(ctx: Dictionary) -> void:
	if not ctx.can_act or ctx.handled or ctx.sim.tick<int(state.get("ready_tick",0)):
		return
	var sim = ctx.sim
	var best: Dictionary = {}
	var nearest := INF
	for target in sim.visible_enemies_near(owner.pos, float(config.scan_range), int(owner.team)):
		if float(target.hp)<=0 or Status.is_protected(target, sim.tick) or sim.is_structure(target) or sim.has_tag(target,"hallucination"):
			continue
		if sim.tick<int(target.get("invulnerable_until_tick",0)) or sim.tick<int(target.get("corruption_until_tick",0)):
			continue
		if maxf(float(target.hp),float(target.shield))<float(config.min_vital) or float(sim.catalog[target.kind].get("food",0))<float(config.min_food):
			continue
		var distance: float = owner.pos.distance_squared_to(target.pos)
		if distance<nearest or (distance==nearest and int(target.id)<int(best.id)):
			best=target
			nearest=distance
	if best.is_empty():return
	var reach := float(config.range)
	if nearest>reach*reach:
		# 飞行时逐步靠近到施法射程，朝地面单位施法也能接敌。
		if sim.unit_model(owner).blocks_movement():return
		var step: float = minf(sqrt(nearest)-reach,sim._movement_speed(owner)*float(ctx.dt))
		ctx.moves[owner.id]=sim.clamp_to_field(owner.pos.move_toward(best.pos,step))
		ctx.handled=true
		return
	var clock: float = float(sim.rules.tick_rate)
	best.corruption_until_tick=sim.tick+ceili(float(config.duration)*clock)
	best.corruption_damage_multiplier=config.damage_multiplier
	state.ready_tick=sim.tick+ceili(float(config.cooldown)*clock)
	sim.mark_engaged(owner)
	sim.events.append({"type":"skill_used","skill":id,"id":owner.id,"target":best.id,"team":owner.team})
