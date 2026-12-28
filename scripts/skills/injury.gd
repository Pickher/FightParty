extends "res://scripts/skills/skill.gd"
const Status = preload("res://scripts/skills/services/status_service.gd")

## 每名成员独立计时。每步伤害、治疗与自然恢复结算后才判断血线。
func _init() -> void:
	view_fields = ["injured"]

## 用药保留低血计时，立刻撤下移速、攻速和画面上的受伤标记。
func suppress() -> void:
	if state.get("injured", false):
		state.suppressed = true
		state.erase("injured")
		publish()

func resume(sim) -> void:
	state.erase("suppressed")
	_update_injury(sim)
	publish()

func on_survived(ctx: Dictionary) -> void:
	# 已受伤者在药效到期时按当时血线判定。仅因其他减益用药者仍照常计时。
	if not state.get("suppressed", false):
		_update_injury(ctx.sim)

func _update_injury(sim) -> void:
	var threshold := float(sim.catalog[owner.kind].hp) * float(config.hp_ratio)
	if float(owner.hp) >= threshold:
		state.clear()
		return
	if not state.has("injury_tick"):
		state.injury_tick = sim.tick + ceili(float(config.delay) * float(sim.rules.tick_rate))
	if sim.tick >= int(state.injury_tick) and not Status.is_protected(owner, sim.tick):
		state.injured = true

func movement_multiplier(_sim) -> float:
	return float(config.speed_multiplier) if state.get("injured", false) else 1.0

func attack_rate(_sim) -> float:
	return float(config.attack_multiplier) if state.get("injured", false) else 1.0
