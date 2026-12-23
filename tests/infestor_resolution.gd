# 感染虫召唤与临时控制的完整战斗 tick 回归：已有决战阶段不能提前结算。
# 直接构造决战状态，不改变或测试末波后购买/进化规则。
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
const CENTER := Vector2(98,59)
var failures := 0
var checks := 0

func check(value: bool, reason: String) -> void:
	checks += 1
	if not value:
		failures += 1
		printerr("FAIL: " + reason)

func fixture():
	var s = Sim.new(42, {"structures": false})
	s.wave = int(s.rules.wave_limit)
	s.final_wave_tick = 100
	s.tick = 100
	return s

func has_event(events: Array, name: String, key: String = "", value = null) -> bool:
	return events.any(func(e): return e.type == name and (key == "" or e.get(key) == value))

func egg(team: int) -> void:
	var s = fixture()
	var direction := Vector2.RIGHT if team == 0 else Vector2.LEFT
	# Born 5 seconds before the first simulated tick to satisfy initial cooldown.
	s.tick = 0
	var caster: Dictionary = s.spawn_unit(team, "infestor", CENTER)
	s.tick = 100
	caster.energy = 25
	s.spawn_unit(1-team, "rifle", CENTER + direction * 8.5)
	var events: Array = s.step()
	check(has_event(events, "skill_used", "skill", "infested_hatch") and s.spawn_queue.size() == 1 and not s.finished, "native egg cast")
	if s.spawn_queue.size() != 1:
		return
	var request: Dictionary = s.spawn_queue[0].duplicate()
	caster.hp = -1000
	events = s.step()
	var death_tick: int = s.tick
	check(has_event(events, "death", "id", caster.id) and s.units.size() == 1, "caster actually dies; no allies on field")
	while s.tick < int(request.hatch_tick):
		check(not s.finished and not has_event(events, "ended") and s.spawn_queue.size() == 1, "egg keeps side alive until hatch")
		events = s.step()
		if s.finished:
			check(false, "match ended while processing pending egg")
			return
	var spawned: Array = s.units.filter(func(u): return u.kind == "infested_terran")
	check(s.tick == int(request.hatch_tick) and s.spawn_queue.is_empty() and spawned.size() == 1 and not s.finished, "hatch restores armed side on schedule")
	if spawned.size() == 1:
		check(spawned[0].team == team and spawned[0].pos == request.pos, "same team and egg position")
		spawned[0].hp = -1000
		events = s.step()
		check(has_event(events, "ended", "winner", 1-team) and s.finished, "defeat after hatchling is killed")
		print("EGG team=", team, " caster=", caster.id, " hatchling=", spawned[0].id, " lay=", request.laid_tick, " death=", death_tick, " hatch=", request.hatch_tick, " ended=", s.tick)

func neural(team: int) -> void:
	var s = fixture()
	var direction := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var caster: Dictionary = s.spawn_unit(team, "infestor", CENTER)
	caster.energy = 100
	s.spawn_unit(team, "rifle", CENTER - direction * 4)
	var target: Dictionary = s.spawn_unit(1-team, "immortal", CENTER + direction * 5)
	var original_id: int = target.id
	var events: Array = s.step()
	var cast_tick: int = s.tick
	check(has_event(events, "skill_used", "skill", "neural_parasite") and target.team == team, "native neural cast and team switch")
	check(not s.finished and not has_event(events, "ended"), "temporary team change must not decide victory")
	if s.finished: return
	events = s.step()
	check(target.team == team and not has_event(events, "ended") and not s.finished, "subsequent tick stays alive")
	if s.finished: return
	s.skill_system.interrupt(s, caster)
	events = s.step()
	var return_tick: int = s.tick
	check(target.id == original_id and target.team == 1-team and s.neural_links.is_empty() and not s.finished, "same unit returns in native tick after interrupt")
	target.hp = -1000
	events = s.step()
	check(has_event(events, "ended", "winner", team) and s.finished, "real loss resolves match")
	print("NEURAL team=", team, " caster=", caster.id, " target=", original_id, " cast=", cast_tick, " return=", return_tick, " ended=", s.tick)

func _initialize() -> void:
	for team in [0,1]:
		var s = fixture()
		s.spawn_unit(team, "rifle", CENTER)
		check(has_event(s.step(), "ended", "winner", team) and s.finished, "ordinary no-egg/no-link control")
		egg(team)
		neural(team)
	print("RESULT infestor resolution checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
