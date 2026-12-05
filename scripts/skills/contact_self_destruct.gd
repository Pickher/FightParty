extends "res://scripts/skills/skill.gd"
## 接触已由普通武器校验；实际打出这一击时才消耗攻击者。

func on_spawn(_sim) -> void:
	if bool(config.get("draw_fire",false)):owner.draw_fire=true

func discovery_radius(_sim, value: float) -> float:
	return maxf(value,float(config.get("scan_range",0)))

func can_target(sim, victim: Dictionary) -> bool:
	for tag in config.get("excluded_tags",[]):
		if sim.has_tag(victim,tag):return false
	return true

func on_attack(ctx: Dictionary) -> bool:
	if not ctx.target.is_empty():
		ctx.sim.self_destruct[owner.id]=true
	return false
