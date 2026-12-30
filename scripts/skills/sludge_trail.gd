extends "res://scripts/skills/skill.gd"
## 每个分泌者仅保留本次扩散圆内各点的接触起点。单位离开后由地表独立计时。
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")
var _entered: Dictionary = {}
var _last_tick := -1

func _init() -> void:
	view_fields = ["sludge_coverage", "sludge_fast", "sludge_heading"]

func on_spawn(sim) -> void:
	state.sludge_heading = Vector2.RIGHT if owner.team == 0 else Vector2.LEFT
	_sample(sim)
	spread(sim, owner.pos)

func _sample(sim) -> void:
	state.sludge_coverage = sim.sludge.coverage(sim, owner.team, owner.pos, config.radius)
	state.sludge_fast = state.sludge_coverage >= config.coverage_threshold and sim.sludge.contains(owner.team, owner.pos)

func on_frame(ctx: Dictionary) -> void:
	_sample(ctx.sim)
	ctx.sim.sludge.emitters.append(self)

func movement_multiplier(sim) -> float:
	if not state.sludge_fast or sim.is_interfered(owner):return 1.0
	return float(config.fast_speed) / float(sim.definitions[owner.kind].speed)

func spread(sim, point: Vector2) -> void:
	var delta := point - Vector2(owner.pos)
	if sim.teleports.has(owner.id) or sim.tick > _last_tick + 1:
		_entered.clear()
	elif not delta.is_zero_approx():
		state.sludge_heading = delta.normalized()
	_last_tick = sim.tick
	var now := {}
	var rate := float(sim.rules.tick_rate)
	var end_tick: int = sim.tick + ceili(float(config.duration) * rate)
	for pixel in Sludge.disk(sim, point, config.radius):
		var since: int = _entered.get(pixel, sim.tick)
		# 已被融化的地面重新计算扩散进度，不能用清理前积累的时间瞬间补满。
		if sim.sludge.was_melted(pixel, sim.tick - 1):since = sim.tick
		now[pixel] = since
		var offset := Sludge.center(pixel) - point
		var distance := offset.length()
		# 沿运动反方向最快，两侧次之，正前方最慢。停步时保留最后航向。
		var facing := offset.normalized().dot(state.sludge_heading)
		var seconds := lerpf(config.side_seconds, config.front_seconds if facing > 0.0 else config.rear_seconds, absf(facing))
		var reach := float(config.radius) * float(sim.tick - since) / (rate * seconds)
		# 中心至少盖住脚下，避免在细格交点出生或快速行进时断开泥迹。
		if distance <= maxf(reach, sqrt(0.5) / Sludge.SCALE) + 0.00001 or sim.sludge.contains(owner.team, Sludge.center(pixel)):
			sim.sludge.paint(owner.team, pixel, end_tick, sim.tick)
	_entered = now

func on_death(ctx: Dictionary) -> void:
	if not config.has("death_radius"):return
	var sim = ctx.sim
	var end_tick: int = sim.tick + ceili(float(config.death_duration) * float(sim.rules.tick_rate))
	for pixel in Sludge.disk(sim, owner.pos, config.death_radius):
		sim.sludge.paint(owner.team, pixel, end_tick, sim.tick)
