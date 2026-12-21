extends SceneTree
## 单独检查施法、步末换队和解除，不推进完整对局。
const Sim = preload("res://scripts/battle_sim.gd")
const Neural = preload("res://scripts/skills/neural_parasite.gd")
const CENTER := Vector2(98, 59)
var failed := false

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		printerr("Neural parasite: " + message)

func _initialize() -> void:
	for team in [0, 1]:
		_check_targeting(team)
		for ending in ["timeout", "caster_death", "victim_death", "interrupted"]:
			_check_control(team, ending)
	quit(1 if failed else 0)

func _context(sim, owner: Dictionary) -> Dictionary:
	return {"sim":sim, "unit":owner, "dt":1.0 / sim.rules.tick_rate, "moves":{}, "combat_detour_goals":{}}

func _check_targeting(team: int) -> void:
	var sim = Sim.new(51, {"structures":false})
	var enemy := 1 - team
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var owner: Dictionary = sim.spawn_unit(team, "infestor", CENTER)
	var skill = sim.skill_system.get_component(owner, "neural_parasite")
	if skill == null:
		check(false, "missing neural_parasite")
		return
	var ctx := _context(sim, owner)
	sim.spawn_unit(enemy, "thor", CENTER + forward * 3)
	sim.spawn_unit(enemy, "overseer", CENTER + forward * 2)
	sim.spawn_unit(enemy, "treasury", CENTER + forward * 4)
	var target: Dictionary = sim.spawn_unit(enemy, "immortal", CENTER + forward * 5)
	target.hp = 149
	sim._build_buckets()
	check(not skill.before_target(ctx), "health requirement excludes shields and ignores massive units, detectors and buildings")
	target.hp = 150
	target.pos = CENTER + forward * 9.6
	sim._build_buckets()
	check(not skill.before_target(ctx), "outside search reach")
	target.pos = CENTER + forward * 9.5
	sim._build_buckets()
	owner.energy = 99
	check(not skill.before_target(ctx), "insufficient energy does not start pursuit")
	owner.energy = 100
	owner.root_until_tick = 1
	check(skill.before_target(ctx) and ctx.moves[owner.id] == CENTER, "root prevents pursuit")
	sim.tick += 1
	check(skill.before_target(ctx) and (ctx.moves[owner.id] - CENTER).dot(forward) > 0 and owner.energy == 100,
			"approach from the search ring without prepaying")
	check(ctx.combat_detour_goals.get(owner.id) == target.pos, "pursuit can route around blockers")
	target.pos = CENTER + forward * 6
	var expensive: Dictionary = sim.spawn_unit(enemy, "mortar", CENTER + forward * 7)
	sim._build_buckets()
	check(skill.before_target(ctx) and skill.state.neural_target_id == expensive.id, "most valuable eligible target wins at cast range")

func _check_control(team: int, ending: String) -> void:
	var sim = Sim.new(18, {"structures":false})
	var enemy := 1 - team
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var caster: Dictionary = sim.spawn_unit(team, "infestor", CENTER)
	var backup: Dictionary = sim.spawn_unit(team, "infestor", CENTER + Vector2.UP)
	var shooter: Dictionary = sim.spawn_unit(team, "rifle", CENTER + forward * 2)
	var target: Dictionary = sim.spawn_unit(enemy, "viking_assault", CENTER + forward * 5)
	var former_ally: Dictionary = sim.spawn_unit(enemy, "rifle", CENTER + forward * 6)
	var skill = sim.skill_system.get_component(caster, "neural_parasite")
	if skill == null:
		check(false, "missing neural_parasite")
		return
	var ctx := _context(sim, caster)
	sim.tick = 1
	caster.energy = 100
	shooter.locked_target_id = target.id
	target.locked_target_id = shooter.id
	sim.attack_sequences = [{"source_id":shooter.id,"target_id":target.id,"team":team,"mount":-1,"base_team":-1,"serial":0},
		{"source_id":target.id,"target_id":shooter.id,"team":enemy}]
	sim._build_buckets()
	check(sim.skill_system.before_target(ctx) and caster.energy == 0 and target.team == enemy,
			"cast spends 100 and keeps the original team until settlement")
	var second = sim.skill_system.get_component(backup, "neural_parasite")
	check(not second.before_target(_context(sim, backup)) and backup.energy == 200, "parallel casts cannot claim the same unit")
	Neural.settle(sim)
	check(target.team == team and target.neural_original_team == enemy and target.neural_controller_id == caster.id,
			"controlled unit temporarily joins caster")
	check(sim.attack_sequences.is_empty() and shooter.locked_target_id == 0 and target.locked_target_id == 0,
			"old locks and unfired strikes are cleared on both sides")
	check(sim._target(target).get("id") == former_ally.id, "controlled unit can target its former ally")
	sim.tick += 1
	check(sim.skill_system.before_target(ctx) and ctx.moves.is_empty(), "channel consumes the caster action without moving")
	match ending:
		"timeout":
			sim.tick = 1 + 11 * int(sim.rules.tick_rate) - 1
			Neural.settle(sim)
			check(target.team == team, "control lasts the full duration")
			sim.tick += 1
		"caster_death", "victim_death":
			sim.units.erase(caster if ending == "caster_death" else target)
			sim.skill_system.prune(sim, sim.units)
			sim._prune_unit_instances()
		"interrupted":
			sim.skill_system.interrupt(sim, caster)
	Neural.settle(sim)
	check(sim.neural_links.is_empty(), "channel removed on " + ending)
	if ending != "victim_death":
		check(target.team == enemy and not target.has("neural_controller_id") and not target.has("neural_original_team"),
				"former target restored on " + ending)
	if ending != "caster_death":
		check(not caster.has("neural_target_id") and not caster.skill_states.neural_parasite.has("neural_target_id"),
				"caster and snapshot released on " + ending)
