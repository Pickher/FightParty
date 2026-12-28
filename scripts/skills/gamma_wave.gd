extends "res://scripts/skills/skill.gd"
## 主炮有自己的锁定和冷却。蓄力不占用双联炮的目标、开火时钟或移动。
const Waves = preload("res://scripts/skills/services/gamma_wave_service.gd")

func _init() -> void:
	view_fields = ["gamma_charge", "gamma_aim", "gamma_ready_tick"]

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if sim.tick < int(state.get("gamma_ready_tick", 0)):return false
	if not state.has("target_id"):
		var chosen := _choose_target(sim)
		if chosen.is_empty():return false
		state.target_id = chosen.id
		state.start_tick = sim.tick
		state.gamma_aim = chosen.pos
		state.layer = sim.catalog[chosen.kind].layer
	else:
		var target = sim.by_id.get(state.target_id)
		# 目标离场或隐形时只保留最后可见的坐标，不利用隐藏位置修正炮口。
		if target != null and target.team != owner.team and sim.is_visible_to(owner.team, target):
			state.gamma_aim = target.pos
			state.layer = sim.catalog[target.kind].layer
	ctx.battery_aim = state.gamma_aim
	sim.mark_engaged(owner)
	var ticks := maxi(1, ceili(float(config.charge_seconds) * sim.rules.tick_rate))
	state.gamma_charge = float(sim.tick - state.start_tick) / ticks
	if state.gamma_charge >= 1.0:
		Waves.launch(sim, owner, config, state.target_id, state.gamma_aim, state.layer)
		state.gamma_ready_tick = sim.tick + ceili(float(config.cooldown_seconds) * sim.rules.tick_rate)
		_clear_charge()
	return false

## 优先当前生命与护盾之和最高的可见敌人，同血量选近者，再按编号稳定裁决。
func _choose_target(sim) -> Dictionary:
	var best: Dictionary = {}
	var health := 0.0
	var distance := INF
	for enemy in sim.visible_enemies_near(owner.pos, config.range, owner.team):
		if enemy.hp <= 0:continue
		var hp := float(enemy.hp) + float(enemy.shield)
		var d: float = owner.pos.distance_squared_to(enemy.pos)
		if hp > health or (hp == health and (d < distance or (d == distance and enemy.id < best.id))):
			best = enemy
			health = hp
			distance = d
	return best

func on_interrupted(_sim) -> void:
	_clear_charge()

func _clear_charge() -> void:
	for key in ["target_id", "start_tick", "gamma_aim", "gamma_charge", "layer"]:
		state.erase(key)
