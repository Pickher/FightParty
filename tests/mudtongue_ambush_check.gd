extends SceneTree
## 单独调用索敌、攻击时钟和技能组件，手动给定时间点和泥面，不推进对战。
const Sim = preload("res://scripts/battle_sim.gd")
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")
const TONGUE := "assimilator_mudtongue"
const SOLDIER := "expedition_assault"
const CENTER := Vector2(74.5, 36.5)
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("Mudtongue: ", message)

func _initialize() -> void:
	_check_spawn()
	_check_terrain()
	_check_burst()
	_check_large_target()
	_check_edge()
	if not failures:print("PASS mudtongue ambush")
	quit(int(failures != 0))

func _check_spawn() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var funds: Array = sim.minerals.duplicate()
	var stats: Dictionary = sim.catalog[TONGUE]
	check(stats.cost == 480 and stats.spawn_count == 1 and stats.status == "force", "One per pack")
	check(stats.hp == 145 and stats.armor_type == "light" and stats.armor == 1, "Health and armor")
	check(sim.definitions[TONGUE].size.is_equal_approx(Vector2(1.8,1.6)), "Footprint dimensions")
	check(sim.debug_mudtongue().is_empty() and sim.units.size() == 1 and sim.units[0].hp == stats.hp, "Single debug spawn at full health")
	var replay = Sim.new(42, {"frontier":true, "structures":false})
	check(replay.apply_action(sim.journal.actions.back()).is_empty() and replay.units[0].kind == TONGUE, "Replay")
	check(sim.minerals == funds and sim.formations == [[],[]] and sim.tick == 0, "No economic changes")

func _check_terrain() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var tongue: Dictionary = sim.spawn_unit(0, TONGUE, CENTER)
	var enemy: Dictionary = sim.spawn_unit(1, SOLDIER, CENTER + Vector2.RIGHT)
	sim._build_buckets()
	check(sim._march_speed(tongue) == 0.5 and not sim.is_cloaked(tongue), "Dry ground")
	sim.place_sludge(1, CENTER)
	check(sim._march_speed(tongue) == 0.5 and sim.is_visible_to(1,tongue), "Enemy sludge")
	var pixel := Vector2i((CENTER * Sludge.SCALE).floor())
	sim.sludge.paint(0, pixel, 5, 0)
	check(sim.is_cloaked(tongue) and sim._march_speed(tongue) == 2.25, "Own mud wins in overlap")
	check(sim._target(enemy).is_empty() and sim.is_visible_to(0,tongue), "Cloaked on entry")
	sim.reveal_unit(tongue, 1.0 / sim.rules.tick_rate)
	check(sim._target(enemy).get("id") == tongue.id, "Revealed by detection")
	sim.tick = 1
	check(not sim.is_visible_to(1,tongue), "Concealed when reveal expires")
	sim.sludge.expire(5)
	check(sim.is_visible_to(1,tongue) and sim._march_speed(tongue) == 0.5, "Expired mud")
	sim.place_sludge(0, CENTER)
	tongue.root_until_tick = 2
	check(sim._march_speed(tongue) == 0.0, "Root is respected")
	sim.tick = 2
	sim.melt_sludge(CENTER,1)
	check(not sim.is_cloaked(tongue) and sim._march_speed(tongue) == 0.5, "Melt immediately exposes")

func _ctx(sim, unit: Dictionary, target: Dictionary) -> Dictionary:
	var weapon: Dictionary = sim._weapon_stats(unit)
	return {"sim":sim, "unit":unit, "target":target, "goal":target.get("pos",unit.pos),
		"dt":1.0 / float(sim.rules.tick_rate), "weapon":weapon, "moves":{}, "hits":{},
		"base_hits":[0.0,0.0], "pending_slows":{}, "motion_margin":0.0, "handled":false,
		"weapon_engaged":not target.is_empty() and unit.pos.distance_to(target.pos) <= sim.attack_reach(unit,target,weapon)}

func _attack(ctx: Dictionary, paint_after_launch := false) -> void:
	var sim = ctx.sim
	sim.skill_system.before_action(ctx)
	sim._tick_attack_clock(ctx.unit, ctx.dt)
	check(not ctx.handled and sim.unit_model(ctx.unit).ready_to_fire(ctx.weapon, ctx.target.id, ctx.weapon_engaged), "Can strike")
	Sim.AttackSequences.launch(ctx,ctx.unit)
	if paint_after_launch:sim.place_sludge(ctx.unit.team, ctx.unit.pos)
	Sim.AttackSequences.advance(sim,ctx)

func _check_burst() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var tongue: Dictionary = sim.spawn_unit(0, TONGUE, CENTER)
	for x in range(-1,2):
		for y in range(-1,2):sim.place_sludge(0, CENTER + Vector2(x,y))
	var targets := []
	for offset in [Vector2(0.89,0),Vector2(-0.89,0),Vector2(0,0.79),Vector2(0,-0.79)]:
		targets.append(sim.spawn_unit(1, SOLDIER, CENTER + offset))
	for offset in [Vector2(0.91,0),Vector2(0,0.81),Vector2(0.75,0.65)]:
		sim.spawn_unit(1, SOLDIER, CENTER + offset)
	sim.spawn_unit(0,SOLDIER,CENTER)
	sim.spawn_unit(1,"expedition_transport",CENTER)
	sim._build_buckets()
	var rate := int(sim.rules.tick_rate)
	sim.tick = 1
	var ctx := _ctx(sim, tongue, targets[0])
	check(is_equal_approx(ctx.weapon.interval,1.2) and sim.is_cloaked(tongue), "Initial cloak and interval")
	check(sim.raw_damage(ctx.weapon, "expedition_demolisher") == 36, "No armor type bonus")
	_attack(ctx)
	check(ctx.hits.size() == targets.size(), "Only soldiers standing on the ellipse")
	for victim in targets:check(ctx.hits.get(victim.id,[]) == [36.0], "Full damage once per target")
	check(tongue.spine_strike_tick == 1 and tongue.sludge_exposed_until_tick == 1 + 3*rate, "Immediate reveal")
	check(sim.is_visible_to(1,tongue) and sim._target(targets[0]).get("id") == tongue.id, "Targetable after strike")
	var shots: Array = sim.events.filter(func(e):return e.type == "attack")
	check(shots.size() == 1 and shots[0].from == CENTER and shots[0].time == 0.0, "No windup")
	# 只走武器时钟。显形期间继续出刺，计时从第二击刷新。
	var repeat := roundi(1.2 * rate)
	for i in range(2,repeat):
		sim.tick = i
		sim._tick_attack_clock(tongue, ctx.dt)
		check(not sim.unit_model(tongue).ready_to_fire(ctx.weapon,targets[0].id,true), "Respects cooldown")
		check(sim._march_speed(tongue) == 2.25, "Same speed while exposed")
	sim.tick = repeat
	var second := _ctx(sim, tongue, targets[0])
	_attack(second)
	check(second.hits.size() == targets.size() and tongue.sludge_exposed_until_tick == repeat + 3*rate, "Repeated burst")
	sim.tick += 1
	sim._tick_attack_clock(tongue,ctx.dt)
	var wait := _ctx(sim,tongue,{})
	sim.skill_system.before_action(wait)
	check(wait.handled and wait.moves.is_empty(), "Wait on mud if the fight ends")
	tongue.pos = CENTER + Vector2(1.6,0)
	var back := _ctx(sim,tongue,{})
	sim.skill_system.before_action(back)
	check(back.handled and back.moves.get(tongue.id,tongue.pos).x < tongue.pos.x, "Seek nearby mud while exposed")
	tongue.pos = CENTER
	sim.tick = repeat + 3*rate - 1
	check(not sim.is_cloaked(tongue), "No reset on re-entry")
	sim.tick += 1
	check(sim.is_cloaked(tongue), "Auto-conceal exactly at deadline")

func _check_large_target() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var beast: Dictionary = sim.spawn_unit(1,"assimilator_mudbeast",CENTER)
	var tongues := []
	for side in [-1,1]:
		var start := CENTER + Vector2(side*0.96,0)
		sim.place_sludge(0,start)
		tongues.append(sim.spawn_unit(0,TONGUE,start))
		# 较近的小目标尚未站在背上。
		sim.spawn_unit(1,SOLDIER,start + Vector2(0,0.87))
	sim._build_buckets()
	sim.tick = 1
	for tongue in tongues:
		check(sim._target(tongue).get("id") == beast.id, "Prefer a large target already above")
		var ctx := _ctx(sim,tongue,beast)
		_attack(ctx)
		check(ctx.hits == {beast.id:[36.0]}, "Independent strikes on one large target")
	check(sim.damage_done[0] == 70, "Both strikes apply armor once")

func _check_edge() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var tongue: Dictionary = sim.spawn_unit(0,TONGUE,CENTER)
	var soldier: Dictionary = sim.spawn_unit(1,SOLDIER,CENTER + Vector2(1.2,0))
	sim._build_buckets()
	sim.tick = 1
	var dry := _ctx(sim,tongue,soldier)
	sim.place_sludge(0,CENTER)
	check(not _ctx(sim,tongue,soldier).weapon_engaged, "Must get under target on mud")
	sim.sludge.clear()
	_attack(dry,true)
	check(dry.hits.get(soldier.id) == [36.0] and not sim.is_cloaked(tongue), "Newly laid mud cannot cancel a contact strike")
	tongue.pos.x = 74.99995
	soldier.pos.x = 76.1
	check(_ctx(sim,tongue,soldier).weapon_engaged, "Contact at blocked mud edge")
