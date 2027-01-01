extends "res://scripts/skills/skill.gd"
## 队首是正在转化的尸体。转化时钟与火炮、弹药孵化各自独立。
func _init() -> void:
	view_fields = ["conversion_queue", "conversion_started_tick", "conversion_ready_tick"]

func on_spawn(sim) -> void:
	state.conversion_queue = []
	state.conversion_started_tick = 0
	state.conversion_ready_tick = 0
	sim.assimilation.factories[owner.id] = self

func on_removed(sim) -> void:
	sim.assimilation.remove_factory(self)

func on_death(_ctx: Dictionary) -> void:
	state.conversion_queue.clear()
	state.conversion_started_tick = 0
	state.conversion_ready_tick = 0

func free_slots() -> int:
	return 1 + int(config.waiting_slots) - state.conversion_queue.size()

func accept(sim, corpse: Dictionary) -> void:
	var recipe: Dictionary = config.recipes[corpse.kind]
	state.conversion_queue.append({"corpse_id":corpse.id, "kind":recipe.kind,
		"duration_ticks":ceili(float(recipe.seconds) * sim.rules.tick_rate)})
	if state.conversion_queue.size() == 1:
		_start(sim)

func _start(sim) -> void:
	var job: Dictionary = state.conversion_queue.front()
	state.conversion_started_tick = sim.tick
	state.conversion_ready_tick = sim.tick + job.duration_ticks
	sim.events.append({"type":"assimilation_started", "id":owner.id, "team":owner.team,
		"corpse_id":job.corpse_id, "kind":job.kind, "ready_tick":state.conversion_ready_tick})

func advance(sim) -> void:
	if state.conversion_queue.is_empty() or sim.tick < state.conversion_ready_tick:return
	var job: Dictionary = state.conversion_queue.front()
	var point: Vector2 = sim.assimilation.exit_point(sim, owner, job.kind)
	# 只在母体边缘出舱。出口被堵时留在队首等待，不穿过挡路者。
	if point == Vector2.INF:return
	var unit: Dictionary = sim.spawn_unit(owner.team, job.kind, point)
	unit.force_id = "assimilator"
	sim.events.append({"type":"assimilation_complete", "id":owner.id, "team":owner.team,
		"corpse_id":job.corpse_id, "kind":job.kind, "unit_id":unit.id, "from":owner.pos, "to":point})
	state.conversion_queue.pop_front()
	state.conversion_started_tick = 0
	state.conversion_ready_tick = 0
	if not state.conversion_queue.is_empty():
		_start(sim)
