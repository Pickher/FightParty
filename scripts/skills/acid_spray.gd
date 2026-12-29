extends "res://scripts/skills/skill.gd"
func _init() -> void:
	view_fields = ["spray_start_tick"]

## 酸液需要连续喷射一个周期。保留旧目标编号，让光束服务在转火时计入换敌等待。
func before_action(ctx: Dictionary) -> void:
	if not ctx.weapon_engaged:
		_stop()

func after_action(ctx: Dictionary) -> void:
	if not ctx.weapon_engaged:return
	# 光束在本次行动中登记。转火冷却期间没有液流，重新出液时才开始计时。
	var beams: Array = ctx.sim.active_beams
	if beams.is_empty() or beams.back().source_id != owner.id:
		state.clear()
	elif state.get("target_id") != beams.back().target_id:
		state.target_id = beams.back().target_id
		state.spray_start_tick = ctx.sim.tick

func on_interrupted(_sim) -> void:
	_stop()

func _stop() -> void:
	state.clear()
	if owner.has("beam_state"):
		owner.beam_state.accumulator = 0.0
	owner.locked_target_id = 0
