extends "res://scripts/skills/skill.gd"
## 每名成员独立计时。每步伤害、治疗与自然恢复结算后才判断血线。
func _init() -> void:
	view_fields = ["injured"]

func on_survived(ctx: Dictionary) -> void:
	var sim = ctx.sim
	var threshold := float(sim.catalog[owner.kind].hp) * float(config.hp_ratio)
	if float(owner.hp) >= threshold:
		state.clear()
		return
	if not state.has("injury_tick"):
		state.injury_tick = sim.tick + ceili(float(config.delay) * float(sim.rules.tick_rate))
	if sim.tick >= int(state.injury_tick):
		state.injured = true

func movement_multiplier(_sim) -> float:
	return float(config.speed_multiplier) if state.get("injured", false) else 1.0

func attack_rate(_sim) -> float:
	return float(config.attack_multiplier) if state.get("injured", false) else 1.0
