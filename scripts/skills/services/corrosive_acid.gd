extends RefCounted
## 同队所有来源共用一条持续伤害。挂在 dots 上，沿用净化、伤害归属和残局判定。
const KIND := "corrosive_acid"

static func find_group(unit: Dictionary, team: int) -> Dictionary:
	for dot in unit.get("dots", []):
		if dot.get("kind") == KIND and dot.team == team:
			return dot
	return {}

static func add(sim, source: Dictionary, target: Dictionary, config: Dictionary, stacks: int) -> void:
	var dot := find_group(target, source.team)
	if dot.is_empty():
		dot = {"kind":KIND, "team":source.team, "stacks":0}
		if not target.has("dots"):
			target.dots = []
		target.dots.append(dot)
	dot.cloaked = sim.is_cloaked(source)
	dot.stacks = mini(int(dot.stacks) + stacks, int(config.max_stacks))
	dot.damage_per_stack = float(config.damage_per_stack)
	dot.decay_stacks = maxi(1, int(config.decay_stacks))
	dot.sludge_decay_stacks = maxi(1, int(config.sludge_decay_stacks))
	# 即使满层也刷新整个状态。先完整保留 grace，再经过一个衰减周期才首次扣层。
	var hz := float(sim.rules.tick_rate)
	dot.period = maxi(1, ceili(float(config.decay_interval) * hz))
	dot.next_decay_tick = sim.tick + ceili(float(config.grace) * hz) + dot.period
	_update(dot)

static func _update(dot: Dictionary) -> void:
	dot.rate = dot.damage_per_stack * dot.stacks
	# 脚下地形可能改变。until_tick 是最迟失效边界，提前掉完时立即移除。
	var slowest := mini(dot.decay_stacks, dot.sludge_decay_stacks)
	var remaining := ceili(float(dot.stacks) / slowest)
	dot.until_tick = dot.next_decay_tick + (remaining - 1) * dot.period + 1

## 登机期间不受地面淤泥保护，返回时补算过去的衰减，不补扣舱内伤害。
static func catch_up(dot: Dictionary, tick_id: int) -> bool:
	if tick_id > int(dot.next_decay_tick):
		var missed := ceili(float(tick_id - dot.next_decay_tick) / dot.period)
		dot.next_decay_tick += missed * dot.period
		dot.stacks -= missed * dot.decay_stacks
		if dot.stacks <= 0:
			return false
		_update(dot)
	return true

static func decay(sim, unit: Dictionary) -> void:
	for i in range(unit.dots.size() - 1, -1, -1):
		var dot: Dictionary = unit.dots[i]
		if dot.get("kind") != KIND or sim.tick < int(dot.next_decay_tick):
			continue
		dot.stacks -= dot.sludge_decay_stacks if sim.sludge.contains(dot.team, unit.pos) else dot.decay_stacks
		if dot.stacks <= 0:
			unit.dots.remove_at(i)
		else:
			dot.next_decay_tick += dot.period
			_update(dot)
