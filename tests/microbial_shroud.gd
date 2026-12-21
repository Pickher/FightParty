extends SceneTree
## 上波公开情报决定新波战术，云的减伤只覆盖空中来源的普通武器。
const Sim = preload("res://scripts/battle_sim.gd")
const Shroud = preload("res://scripts/skills/microbial_shroud.gd")
const CENTER := Vector2(98, 59)
var failed := false

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		printerr("Microbial shroud: " + message)

func _initialize() -> void:
	for team in [0, 1]:
		_check_tactic(team)
		_check_guard(team)
	quit(1 if failed else 0)

func _check_tactic(team: int) -> void:
	var sim = Sim.new(51, {"structures":false})
	var enemy := 1-team
	sim.formations[team] = [{"kind":"infestor", "cell":0}]
	sim.formations[enemy] = [{"kind":"carrier", "cell":0}]
	sim._spawn_wave()
	var first: Dictionary = sim.units.filter(func(u): return u.team==team).front()
	check(first.infestor_tactic == "hatch", "no scouting from the opposing shop")
	sim.revealed = true
	sim.formations[enemy] = [{"kind":"rifle", "cell":0}]
	sim._spawn_wave()
	var second: Dictionary = sim.units.filter(func(u): return u.team==team).back()
	check(first.infestor_tactic=="hatch" and second.infestor_tactic=="shroud", "only the new wave counters the last public carrier")
	sim._spawn_wave()
	check(sim.units.filter(func(u): return u.team==team).back().infestor_tactic=="hatch", "ground army restores hatching next wave")
	check(Shroud.air_share(sim, [{"kind":"viking"}, {"kind":"medivac"}]) == 0, "anti-air and healers do not threaten ground troops")
	check(is_equal_approx(Shroud.air_share(sim, [{"kind":"banshee"},{"kind":"rifle"}]), 450.0 / 670.0), "threat counts paid packs once")

func _check_guard(team: int) -> void:
	var sim = Sim.new(12, {"structures":false})
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	sim.air_threat_share[team] = 0.3
	var source: Dictionary = sim.spawn_unit(team, "infestor", CENTER)
	var second: Dictionary = sim.spawn_unit(team, "infestor", CENTER + Vector2.UP)
	var tank: Dictionary = sim.spawn_unit(team, "roach", CENTER + forward * 10)
	var friend: Dictionary = sim.spawn_unit(team, "zergling", CENTER + forward * 9)
	var flying: Dictionary = sim.spawn_unit(team, "mutalisk", CENTER + forward * 11)
	var distant: Dictionary = sim.spawn_unit(team, "roach", CENTER + forward * 11.1)
	sim._build_buckets()
	var skill = sim.skill_system.get_component(source, "microbial_shroud")
	var backup = sim.skill_system.get_component(second, "microbial_shroud")
	var ctx := {"sim":sim}
	source.neural_target_id = 1000
	skill.before_target(ctx)
	check(source.energy==200, "no concurrent casting while channeling")
	source.erase("neural_target_id")
	skill.before_target(ctx)
	backup.before_target(ctx)
	check(source.energy==197 and second.energy==197 and tank.has("microbial_until_tick") and friend.has("microbial_until_tick"), "frontline protection without duplication")
	check(not flying.has("microbial_until_tick") and not distant.has("microbial_until_tick"), "no air or distant allies")
	skill.before_target(ctx)
	check(source.energy==197, "at most one buff per second")
	var hits := {}
	for kind in ["banshee","rifle"]:
		sim.queue_weapon_hit(hits, tank, {"damage_type":"physical"}, 20, true, 1.0, 0, {"kind":kind})
	sim.queue_weapon_hit(hits, tank, {"damage_type":"spell"}, 20, true, 1.0, 0, {"kind":"mothership"})
	check(hits[tank.id][0] == 10.0 and hits[tank.id][1] == 20.0 and hits[tank.id][2].raw == 20.0, "only physical air weapon damage is halved before armor")
	sim.tick = int(sim.rules.tick_rate) * 15
	check(Shroud.weapon_multiplier(sim, tank, {}, {"kind":"banshee"}) == 1.0, "protection expires")
