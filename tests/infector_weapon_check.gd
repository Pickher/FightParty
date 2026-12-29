extends SceneTree
## 仅驱动指定的光束、伤害、范围与行军组件，不调用整场战斗步。
const Sim = preload("res://scripts/battle_sim.gd")
const Status = preload("res://scripts/skills/services/status_service.gd")
const KIND := "assimilator_infector"
const CENTER := Vector2(74, 36)
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Infector weapon: ", label)

func _initialize() -> void:
	_check_debug()
	_check_spray()
	_check_buildings()
	for team in [0, 1]:
		_check_burst(team)
		_check_march(team)
	if failures == 0:print("PASS infector weapons, interaction and dispatch")
	quit(int(failures != 0))

func _check_debug() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var funds: Array = sim.minerals.duplicate()
	var stats: Dictionary = sim.catalog[KIND]
	check(stats.cost == 420 and stats.spawn_count == 2 and stats.status == "force", "Pack")
	check(stats.armor_type == "light" and stats.armor == 1 and stats.hp == 65, "Survivability")
	check(sim.debug_infector().is_empty(), "Debug deployment")
	var unit: Dictionary = sim.units.back()
	check(unit.kind == KIND and unit.force_id == "assimilator" and unit.hp == 65, "One infector")
	check(sim.minerals == funds and sim.wave == 0 and sim.tick == 0, "No economy or wave changes")
	check(not sim.kind_error(0, KIND).is_empty(), "No regular purchase")
	var replay = Sim.new(sim.journal.seed, sim.journal.settings)
	check(replay.apply_action(sim.journal.actions.back()).is_empty() and replay.units.back().pos == unit.pos, "Replay")
	sim.debug_clear_units()
	check(sim.skill_areas.is_empty(), "Debug clear skips death effects")

func _context(sim, unit: Dictionary) -> Dictionary:
	return {"sim":sim, "unit":unit, "weapon":sim._weapon_stats(unit), "dt":1.0 / float(sim.rules.tick_rate),
		"weapon_engaged":true, "handled":false, "hits":{}, "pending_slows":{}, "base_hits":[0.0, 0.0]}

func _spray(ctx: Dictionary, target: Dictionary, ticks: int) -> void:
	var beam = Sim.AttackTypes.for_weapon(ctx.weapon)
	for i in ticks:
		ctx.sim.tick += 1
		ctx.sim.active_beams.clear()
		beam.tick(ctx, ctx.unit, ctx.weapon, target, target.id)
		ctx.sim.skill_system.after_action(ctx)

func _check_spray() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var unit: Dictionary = sim.spawn_unit(0, KIND, CENTER)
	var light: Dictionary = sim.spawn_unit(1, "expedition_assault", CENTER + Vector2(4, 0))
	var heavy: Dictionary = sim.spawn_unit(1, "expedition_demolisher", CENTER + Vector2(5.5, 0))
	var air: Dictionary = sim.spawn_unit(1, "expedition_transport", CENTER + Vector2(1, 0))
	sim._build_buckets()
	var ctx := _context(sim, unit)
	check(sim.attack_reach(unit, heavy, ctx.weapon) == 5.5 and sim._target(unit).id == light.id, "Nearest ground target")
	check(not sim._can_hit_unit(unit, air, ctx.weapon), "Cannot shoot air")
	var hz := int(sim.rules.tick_rate)
	var period := roundi(0.2 * hz)
	_spray(ctx, light, period - 1)
	check(ctx.hits.is_empty() and sim.active_beams[0].mode == "acid_spray", "Continuous stream before first tick")
	_spray(ctx, light, hz - period + 1)
	check(unit.spray_start_tick == 1, "Pulses keep a continuous visual clock")
	check(ctx.hits[light.id].size() == 5 and sim.damage_done[0] == 25.0, "Five hits in one second")
	for hit in ctx.hits[light.id]:
		var lost := Sim.Shield.absorb(sim, light, hit.raw, hit.ignore_armor, hit.shield_bonus, hit.armor_multiplier)
		check(lost == 5 and hit.raw == 6, "Half armor per hit")
		Status.on_damage(sim, light, hit)
	check(Status.acid_stacks(light, 0) == 5, "One stack per pulse")
	heavy.pos = CENTER + Vector2(2, 0)
	check(sim._target(unit).id == light.id, "Do not switch to closer target during spray")
	light.cloaked = true
	check(sim._target(unit).id == heavy.id, "Cloaking breaks lock")
	_spray(ctx, heavy, roundi(0.3 * hz))
	check(sim.active_beams.is_empty() and not unit.has("spray_start_tick"), "Wait on retarget")
	_spray(ctx, heavy, period - 1)
	check(not ctx.hits.has(heavy.id), "No early heavy hit")
	_spray(ctx, heavy, 1)
	check(unit.spray_start_tick == sim.tick - period + 1, "Retarget starts a new spray clock")
	var heavy_hit: Dictionary = ctx.hits[heavy.id][0]
	check(heavy_hit.raw == 8 and sim.expected_damage(ctx.weapon, heavy) == 6.5, "Heavy bonus before half armor")
	check(sim.damage_done[0] == 31.5, "Damage estimate uses the same armor factor")
	for interrupt in [false, true]:
		_spray(ctx, heavy, period - 1)
		if interrupt:
			sim.skill_system.interrupt(sim, unit)
		else:
			ctx.weapon_engaged = false
			sim.skill_system.before_action(ctx)
			ctx.weapon_engaged = true
		check(unit.locked_target_id == 0 and unit.beam_state.accumulator == 0.0 and not unit.has("spray_start_tick"), "Discard partial pulse")
		ctx.hits.clear()
		_spray(ctx, heavy, period - 1)
		check(ctx.hits.is_empty(), "Resumed spray needs a full period")
		_spray(ctx, heavy, 1)
		check(ctx.hits[heavy.id].size() == 1, "Resumed spray")

func _check_buildings() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var unit: Dictionary = sim.spawn_unit(0, KIND, CENTER)
	var building: Dictionary = sim.spawn_unit(1, "treasury", CENTER + Vector2.RIGHT * 5)
	sim._build_buckets()
	var ctx := _context(sim, unit)
	_spray(ctx, building, roundi(0.2 * sim.rules.tick_rate))
	Status.on_damage(sim, building, ctx.hits[building.id][0])
	check(Status.acid_stacks(building, 0) == 0, "Building receives direct damage only")
	_spray(ctx, {"id":-2, "pos":sim.base_pos(1)}, roundi(0.5 * sim.rules.tick_rate))
	check(ctx.base_hits == [0.0, 6.0], "Direct base damage")

func _check_burst(team: int) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var unit: Dictionary = sim.spawn_unit(team, KIND, CENTER)
	var enemy := 1 - team
	var near: Dictionary = sim.spawn_unit(enemy, "expedition_assault", CENTER + Vector2(1.39, 0))
	sim.spawn_unit(enemy, "expedition_assault", CENTER - Vector2(1.41, 0))
	sim.spawn_unit(enemy, "expedition_transport", CENTER)
	sim.spawn_unit(enemy, "treasury", CENTER)
	sim.spawn_unit(team, "expedition_assault", CENTER)
	var second: Dictionary = sim.spawn_unit(team, KIND, CENTER)
	sim._build_buckets()
	Status.add_acid(sim, unit, near, sim.catalog[KIND].skills.corrosive_acid, 1)
	for dead in [unit, second]:
		dead.hp = 0
		sim.skill_system.death({"sim":sim, "dead":dead})
		sim.units.erase(dead)
	sim.skill_system.prune(sim, sim.units)
	sim._build_buckets()
	var hits := {}
	var dt := 1.0 / float(sim.rules.tick_rate)
	check(sim.skill_areas.size() == 2 and sim.skill_areas[0].pos == CENTER, "Two independent bursts at death position")
	sim.tick += 1
	Sim.AreaService.advance(sim, dt, {}, hits, [0.0, 0.0])
	check(hits.keys() == [near.id] and hits[near.id].size() == 2, "Circle touches enemy body, excludes ally, air, structures and far targets")
	for hit in hits[near.id]:
		check(hit.raw == 6 and hit.ignore_armor and hit.source.team == team, "Burst damage and attribution")
		Status.on_damage(sim, near, hit)
	check(Status.acid_stacks(near, team) == 7, "Three stacks per burst shared with spray")
	check(sim.skill_areas.is_empty() and sim.sludge.pixels.is_empty(), "No lingering area or sludge")

func _check_march(team: int) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var unit: Dictionary = sim.spawn_unit(team, KIND, CENTER)
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var goal := CENTER + forward * 10
	var next := CENTER + forward * 0.1
	var ctx := {"unit":unit, "sim":sim, "target":{}, "goal":goal, "moves":{unit.id:next}, "weapon_engaged":false}
	sim._build_buckets()
	sim.skill_system.after_action(ctx)
	check(ctx.moves[unit.id] == next and sim._movement_speed(unit) == 2.25, "Independent advance")
	sim.place_sludge(team, CENTER)
	check(is_equal_approx(sim._movement_speed(unit), 2.7), "Friendly sludge acceleration")
	sim.spawn_unit(team, "assimilator_mudbeast", CENTER + forward)
	sim._build_buckets()
	sim.skill_system.after_action(ctx)
	var advance: float = forward.dot(ctx.moves[unit.id] - CENTER)
	check(advance > 0.0 and advance < 0.1, "Stay behind nearby sludge trail without freezing")
	ctx.target = {"id":999}
	ctx.moves[unit.id] = next
	sim.skill_system.after_action(ctx)
	check(ctx.moves[unit.id] == next, "Pursue independently in combat")
