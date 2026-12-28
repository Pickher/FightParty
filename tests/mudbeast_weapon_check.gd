extends SceneTree
## 只驱动攻击序列，手动指定命中时的位置，不推进整场对战。
const Sim = preload("res://scripts/battle_sim.gd")
const KIND := "assimilator_mudbeast"
const CENTER := Vector2(74, 36)
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("Mudbeast weapon: ", message)

func _initialize() -> void:
	_check_stats()
	for scenario in ["leave", "hide", "die"]:
		_check_sweep(scenario)
	_check_base()
	if failures == 0: print("PASS mudbeast weapon")
	quit(int(failures != 0))

func _check_stats() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var beast: Dictionary = sim.spawn_unit(0, KIND, CENTER)
	var stats: Dictionary = sim.catalog[KIND]
	check(stats.cost == 500 and stats.spawn_count == 2 and stats.status == "force", "Force pack")
	check(beast.hp == 300 and stats.armor_type == "special" and stats.armor == 1, "Special armor")
	check(sim.expected_damage(sim.catalog.expedition_demolisher, beast) == 11, "No heavy bonus")
	check(sim.raw_damage(sim.catalog.expedition_firebike, KIND) == 10, "No light bonus")
	var weapon: Dictionary = sim._weapon_stats(beast)
	check(is_equal_approx(sim.attack_reach(beast, {}, weapon), 1.4), "Radius includes body")
	check(is_equal_approx(weapon.attack_duration + weapon.interval, 1.8), "Full attack cycle")

func _check_sweep(scenario: String) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var beast: Dictionary = sim.spawn_unit(0, KIND, CENTER)
	var first: Dictionary = sim.spawn_unit(1, "expedition_assault", CENTER + Vector2(1.7, 0))
	var rear: Dictionary = sim.spawn_unit(1, "expedition_assault", CENTER - Vector2(1.9, 0))
	var building: Dictionary = sim.spawn_unit(1, "treasury", CENTER + Vector2(0, 2.3))
	sim.spawn_unit(0, "expedition_assault", CENTER - Vector2(0, 1.6))
	sim.spawn_unit(1, "expedition_transport", CENTER)
	sim._build_buckets()
	var dt := 1.0 / float(sim.rules.tick_rate)
	var ctx := {"sim":sim, "dt":dt, "unit":beast, "target":first, "goal":first.pos,
		"weapon":sim._weapon_stats(beast), "hits":{}, "base_hits":[0.0, 0.0],
		"moves":{}, "motion_margin":0.21, "pending_slows":{}}
	sim.tick = 1
	Sim.AttackSequences.launch(ctx, beast)
	for i in range(1, roundi(0.4 / dt)):
		sim.tick = i
		Sim.AttackSequences.advance(sim, ctx)
	check(ctx.hits.is_empty(), "No early hit")
	# 接触瞬间，后方单位进入范围，原目标移出、隐身或离场。
	ctx.moves[rear.id] = CENTER - Vector2(1.7, 0)
	match scenario:
		"leave": ctx.moves[first.id] = CENTER + Vector2(1.9, 0)
		"hide": first.cloaked = true
		"die":
			sim.units.erase(first)
			sim._build_buckets()
	sim.tick += 1
	Sim.AttackSequences.advance(sim, ctx)
	check(ctx.hits.get(rear.id, []) == [10.0] and ctx.hits.get(building.id, []) == [10.0], "Rear and building hit once")
	check(ctx.hits.has(first.id) == (scenario == "hide"), "Only physical presence matters on impact")
	check(ctx.hits.size() == (3 if scenario == "hide" else 2), "No friendly fire or air hits")
	var shots: Array = sim.events.filter(func(e): return e.type == "attack")
	check(shots.size() == 1 and is_equal_approx(shots[0].time, 0.4) and shots[0].to == CENTER, "One centered attack")

func _check_base() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var center: Vector2 = sim.base_pos(0) + Vector2.RIGHT * (sim.rules.layout.base_radius + 1.3)
	var beast: Dictionary = sim.spawn_unit(1, KIND, center)
	sim._build_buckets()
	var ctx := {"sim":sim, "dt":0.4, "unit":beast, "target":{}, "goal":sim.base_pos(0),
		"weapon":sim._weapon_stats(beast), "moves":{}, "motion_margin":0.0, "base_hits":[0.0, 0.0]}
	Sim.AttackSequences.launch(ctx, beast)
	Sim.AttackSequences.advance(sim, ctx)
	check(ctx.base_hits == [10.0, 0.0], "Enemy base receives one hit")
