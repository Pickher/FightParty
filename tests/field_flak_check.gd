extends SceneTree
## 单独核对架设、盲区和已出膛的榴弹，不推进整场对战。
const Sim = preload("res://scripts/battle_sim.gd")
const Projectiles = preload("res://scripts/skills/services/projectile_service.gd")
const KIND := "expedition_flak"
const AIR := "expedition_transport"
const GROUND := "expedition_assault"
const HEAVY := "expedition_demolisher"
const CENTER := Vector2(74,36)
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("Siege crew: ", message)

func _initialize() -> void:
	for team in 2:
		_check_deployment(team)
		_check_structures(team)
	_check_shells()
	if not failures:print("PASS siege crew")
	quit(int(failures != 0))

func _decision(sim, crew: Dictionary, motion := {}) -> Dictionary:
	sim._build_buckets()
	var weapon: Dictionary = sim._weapon_stats(crew)
	var ctx := {"sim":sim, "dt":1.0 / sim.rules.tick_rate, "unit":crew, "moves":{}, "motion":motion,
		"weapon":weapon, "reach":weapon.range, "can_act":true, "handled":false}
	sim.skill_system.get_component(crew, "support_escort").on_frame(ctx)
	check(not sim.skill_system.before_target(ctx), "Escort must allow targeting")
	ctx.target = sim._target(crew)
	ctx.goal = sim.march_goal(crew) if ctx.target.is_empty() else ctx.target.pos
	var at_base: bool = ctx.target.is_empty() and ctx.goal.is_equal_approx(sim.base_pos(1-crew.team))
	if at_base:ctx.reach += sim.rules.layout.base_radius
	var distance: float = crew.pos.distance_to(ctx.goal)
	ctx.weapon_engaged = (not ctx.target.is_empty() or (at_base and weapon.attacks_base)) and distance >= weapon.min_range and distance <= ctx.reach
	sim.skill_system.before_action(ctx)
	return ctx

func _check_deployment(team: int) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var crew: Dictionary = sim.spawn_unit(team, KIND, CENTER)
	var stats: Dictionary = sim.catalog[KIND]
	var cargo: Dictionary = sim.catalog[AIR].skills.airlift
	var ship := {"team":team}
	check(stats.tags.has("biological") and not stats.tags.has("mechanical") and stats.layer == "ground", "Biological ground crew")
	check(stats.spawn_count == 1 and stats.cost == 780 and not sim.kind_error(team,KIND).is_empty(), "Single force crew outside shop")
	check(stats.attacks_base and stats.attacks_structures and stats.target_layers == ["ground"], "Siege weapon only attacks ground")
	sim.spawn_unit(team, GROUND, CENTER + forward * 2)
	sim.spawn_unit(1-team, AIR, CENTER + forward * 5)
	var close: Dictionary = sim.spawn_unit(1-team, GROUND, CENTER + forward * 2.99)
	var ctx := _decision(sim, crew)
	check(ctx.target.is_empty() and ctx.handled and (ctx.moves[crew.id] - CENTER).dot(forward) < 0, "Ignore aircraft and blind zone, keep behind escort")
	var first: Dictionary = sim.spawn_unit(1-team, GROUND, CENTER + forward * 3)
	var second: Dictionary = sim.spawn_unit(1-team, GROUND, CENTER + forward * 12)
	ctx = _decision(sim, crew)
	check(ctx.target.id == first.id and crew.siege_state == "mobile" and not ctx.can_act, "Minimum inclusive, close soldier does not count as third")
	sim.tick += ceili(0.5 * sim.rules.tick_rate)
	ctx = _decision(sim, crew)
	check(crew.siege_state == "deploying" and not ctx.can_act and sim._movement_speed(crew) == 0, "Confirmed scan, cannot move or fire")
	sim.tick += ceili(1.5 * sim.rules.tick_rate) - 1
	check(not _decision(sim,crew).can_act, "No fire before setup finishes")
	sim.tick += 1
	check(_decision(sim,crew).can_act and crew.siege_state == "deployed", "Ready after setup")
	check(not sim.airlift.available(ship,crew,cargo), "No boarding with deployed weapon")
	crew.locked_target_id = first.id
	crew.engage_id = first.id
	first.pos = CENTER + forward * 2
	sim.tick += 1
	ctx = _decision(sim, crew)
	check(crew.locked_target_id == 0 and ctx.can_act and ctx.target.id == second.id, "Drop close lock and acquire outer boundary")
	sim.engage_radius = 30
	check(sim.engage_target(crew).id == second.id, "Reject stale engagement in blind zone")
	second.pos = CENTER + forward * 14
	ctx = _decision(sim, crew, {second.id:-forward})
	check(not ctx.can_act and crew.siege_state == "deployed", "Hold for inbound ground troops beyond firing range")
	ctx = _decision(sim, crew, {close.id:-forward})
	check(not ctx.can_act and crew.siege_state == "packing", "Blind-zone approach does not keep gun deployed")
	sim.tick += int(sim.rules.tick_rate)
	_decision(sim,crew)
	check(crew.siege_state == "mobile" and sim.airlift.available(ship,crew,cargo), "Pack before boarding")
	close.pos = CENTER + forward * 4
	first.pos = CENTER + forward * 6
	second.pos = CENTER + forward * 8
	check(not _decision(sim,crew).can_act and crew.siege_state == "deploying", "Three valid ground targets trigger immediate setup")

func _check_structures(team: int) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var enemy := 1 - team
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var crew: Dictionary = sim.spawn_unit(team, KIND, sim.base_pos(enemy) - forward * 13)
	var ctx := _decision(sim, crew)
	check(crew.siege_state == "deploying" and not ctx.can_act, "Start setup at the base edge")
	sim.tick += ceili(1.5 * sim.rules.tick_rate)
	ctx = _decision(sim, crew)
	check(ctx.can_act and ctx.weapon_engaged and crew.siege_state == "deployed", "Can shell base after setup")
	var treasury: Dictionary = sim.spawn_unit(enemy, "treasury", crew.pos + forward * 8)
	ctx = _decision(sim, crew)
	check(ctx.target.get("id") == treasury.id and ctx.can_act, "Acquire an enemy structure")

func _check_shells() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var crew: Dictionary = sim.spawn_unit(0, KIND, CENTER)
	var target: Dictionary = sim.spawn_unit(1, HEAVY, CENTER + Vector2.RIGHT * 4)
	var gun: Dictionary = sim._weapon_stats(crew)
	sim._build_buckets()
	sim.tick = 1
	var frame := {"sim":sim, "unit":crew, "weapon":gun, "target":target, "goal":target.pos, "dt":gun.attack_duration,
		"moves":{target.id:CENTER + Vector2.RIGHT * 2}, "hits":{}, "pending_slows":{}, "base_hits":[0.0,0.0]}
	Sim.AttackSequences.launch(frame,crew)
	Sim.AttackSequences.advance(sim,frame)
	check(sim.projectiles.is_empty() and not crew.attack_emitted, "Recheck interpolated distance at muzzle")
	frame.moves.clear()
	Sim.AttackSequences.launch(frame,crew)
	Sim.AttackSequences.advance(sim,frame)
	check(sim.projectiles.size() == 1, "One shell leaves muzzle")
	target.pos = CENTER + Vector2.RIGHT * 2
	var inner: Dictionary = sim.spawn_unit(1, GROUND, target.pos + Vector2.UP * 0.5)
	var middle: Dictionary = sim.spawn_unit(1, HEAVY, target.pos + Vector2.DOWN)
	var outer: Dictionary = sim.spawn_unit(1, GROUND, target.pos + Vector2.UP * 1.5)
	sim.spawn_unit(1, GROUND, target.pos + Vector2.DOWN * 1.51)
	sim.spawn_unit(1, AIR, target.pos)
	sim.spawn_unit(0, GROUND, target.pos)
	sim._build_buckets()
	sim.tick += int(sim.rules.tick_rate)
	Projectiles.advance(sim,frame)
	check(frame.hits.get(target.id) == [60.0], "A shell already in flight follows the target into the blind zone")
	check(frame.hits.size() == 4 and frame.hits.get(inner.id) == [48.0] and frame.hits.get(middle.id) == [30.0]
			and frame.hits.get(outer.id) == [12.0], "Ground splash uses each victim's armor class and excludes aircraft and allies")
