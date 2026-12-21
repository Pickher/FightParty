extends SceneTree
## 直接调用技能和召唤队列，检查产卵、孵化和召唤物的双武器。
const Sim = preload("res://scripts/battle_sim.gd")
const Summons = preload("res://scripts/skills/services/summon_service.gd")

var failed := false

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		printerr("Infested hatch: " + message)

func _initialize() -> void:
	for team in [0, 1]:
		_check_hatch(team)
	quit(1 if failed else 0)

func _check_hatch(team: int) -> void:
	var sim = Sim.new(23, {"structures":false})
	var rate := int(sim.rules.tick_rate)
	var center := Vector2(98, 59)
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	sim.tick = 37
	# 即使上波公开阵容全是航母，本波也应能孵化。
	sim.revealed = true
	sim.last_formations[1-team] = [{"kind":"carrier", "cell":0}]
	sim.formations[team] = [{"kind":"infestor", "cell":0}]
	sim._spawn_wave()
	var caster: Dictionary = sim.units.front()
	caster.pos = center
	caster.prev = center
	var skill = sim.skill_system.get_component(caster, "infested_hatch")
	if skill == null:
		check(false, "missing infested_hatch")
		return
	var ctx := {"sim":sim, "unit":caster}
	var flyer: Dictionary = sim.spawn_unit(1-team, "viking", center + forward * 9.0)
	caster.energy = 50
	sim._build_buckets()
	check(sim._weapon_stats(caster).range == 9, "caster approaches within hatch range")
	sim.tick = int(caster.born) + rate * 5 - 1
	check(not skill.before_target(ctx), "initial cooldown starts at birth")
	sim.tick += 1
	caster.neural_target_id = flyer.id
	check(not skill.before_target(ctx), "neural channel prevents egg laying")
	caster.erase("neural_target_id")
	flyer.cloaked = true
	check(not skill.before_target(ctx), "unseen enemies do not trigger a cast")
	flyer.cloaked = false
	flyer.pos += forward * 0.05
	sim._build_buckets()
	check(not skill.before_target(ctx) and caster.energy == 50 and sim.spawn_queue.is_empty(), "no cast past nine cells")
	flyer.pos = center + forward * 9.0
	sim._build_buckets()
	check(skill.before_target(ctx) and caster.energy == 25 and sim.spawn_queue.size() == 1, "one visible aircraft on the boundary triggers a single egg")
	if sim.spawn_queue.is_empty():
		return
	var egg: Dictionary = sim.spawn_queue[0]
	check(egg.pos == center and egg.laid_tick == sim.tick and egg.hatch_tick == sim.tick + rate, "egg records original position and both timestamps")
	caster.pos += forward
	sim.tick += rate - 1
	Summons.flush(sim)
	check(sim.spawn_queue.size() == 1 and not skill.before_target(ctx) and caster.energy == 25, "egg and weapon wait a full second")
	sim.tick += 1
	check(skill.before_target(ctx) and caster.energy == 0, "second egg consumes the last 25 energy")
	Summons.flush(sim)
	check(sim.spawn_queue.size() == 1 and sim.units.size() == 3, "only the first egg is due")
	var soldier: Dictionary = sim.units.back()
	if soldier.kind != "infested_terran":
		check(false, "expected an infested terran")
		return
	check(soldier.team == team and soldier.pos == center and soldier.summoned and not soldier.owner_dependent, "hatching does not follow the moving caster")
	check(soldier.expires_tick == sim.tick + 21 * rate, "timed life starts after hatching")
	var selector = sim.skill_system.get_component(soldier, "weapon_switch")
	if selector == null:
		check(false, "missing weapon selection")
		return
	check(selector.prepare(sim, soldier, flyer) and sim._weapon_stats(soldier).damage == 23, "air weapon")
	var rifle: Dictionary = sim.spawn_unit(1-team, "rifle", center + forward * 4)
	check(selector.prepare(sim, soldier, rifle) and sim._weapon_stats(soldier).damage == 9, "ground weapon")
	sim.tick += rate
	check(not skill.before_target(ctx) and sim.spawn_queue.size() == 1, "zero energy prevents more eggs")
	sim.units.erase(caster)
	Summons.flush(sim)
	var last: Dictionary = sim.units.back()
	check(sim.spawn_queue.is_empty() and last.kind == "infested_terran" and last.pos == caster.pos and last.team == team, "pending egg survives caster death")
