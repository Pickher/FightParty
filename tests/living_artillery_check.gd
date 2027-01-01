extends SceneTree
## 仅调用炮击选点、发射序列与弹体组件，手动指定出膛和落地时间。
const Sim = preload("res://scripts/battle_sim.gd")
const Projectiles = preload("res://scripts/skills/services/projectile_service.gd")
const MOTHER := "assimilator_mother"
const TROOPER := "expedition_assault"
const HEAVY := "expedition_demolisher"
const CENTER := Vector2(74,36)
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("Living artillery: ", message)

func _initialize() -> void:
	_check_blast()
	_check_lead(false)
	_check_lead(true)
	_check_focus()
	_check_interrupt()
	_check_base()
	if not failures:print("PASS living artillery")
	quit(int(failures != 0))

func _aim(sim, unit: Dictionary, motion := {}) -> Dictionary:
	sim._build_buckets()
	var ctx := {"sim":sim, "unit":unit, "motion":motion, "dt":1.0 / sim.rules.tick_rate,
		"moves":{}, "hits":{}, "base_hits":[0.0,0.0], "pending_slows":{}, "motion_margin":0.0,
		"armed":true, "handled":false, "can_act":true, "target":sim._target(unit)}
	sim.skill_system.on_target(ctx)
	ctx.weapon = sim._weapon_stats(unit)
	ctx.goal = ctx.target.get("pos",sim.base_pos(1-unit.team))
	ctx.reach = ctx.weapon.range + (sim.rules.layout.base_radius if ctx.target.is_empty() else 0)
	ctx.distance = unit.pos.distance_to(ctx.goal)
	ctx.weapon_engaged = ctx.distance <= ctx.reach
	sim.skill_system.before_action(ctx)
	return ctx

func _queue(ctx: Dictionary) -> void:
	var sim = ctx.sim
	sim._tick_attack_clock(ctx.unit,ctx.dt)
	var ready: bool = sim.unit_model(ctx.unit).ready_to_fire(ctx.weapon,ctx.target.get("id", -2),ctx.armed and ctx.weapon_engaged)
	check(ready, "Weapon is ready")
	if ready:Sim.AttackSequences.launch(ctx,ctx.unit)
	sim.skill_system.after_action(ctx)

func _impact(ctx: Dictionary) -> void:
	var sim = ctx.sim
	sim._build_buckets()
	sim.tick = ceili(sim.projectiles[0].impact_time * sim.rules.tick_rate)
	Projectiles.advance(sim,ctx)
	check(sim.projectiles.is_empty(), "One impact clears the shell")

func _check_blast() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	sim.tick = 1
	var mother: Dictionary = sim.spawn_unit(0,MOTHER,CENTER)
	var point := CENTER + Vector2(10,0)
	var first: Dictionary = sim.spawn_unit(1,TROOPER,point + Vector2(0,0.75))
	var second: Dictionary = sim.spawn_unit(1,TROOPER,point - Vector2(0,0.75))
	var interruption: Dictionary = sim.spawn_unit(1,"point_defense_drone",CENTER + Vector2(5,0))
	sim.skill_system.get_component(interruption,"point_defense").config.max_projectile_damage = 100
	sim.spawn_unit(1,HEAVY,CENTER + Vector2(4,0))
	sim.spawn_unit(1,TROOPER,CENTER + Vector2(11.9,0))
	sim.spawn_unit(0,TROOPER,point)
	sim.spawn_unit(1,"expedition_transport",point)
	var ctx := _aim(sim,mother)
	check(ctx.weapon.range == 12 and ctx.weapon.interval == 1.5 and ctx.weapon.attack_duration == 0, "Timing and range")
	_queue(ctx)
	check(mother.brood_ammo == 4 and ctx.moves.get(mother.id,CENTER).x < CENTER.x, "Retreat without spending before launch")
	Sim.AttackSequences.advance(sim,ctx)
	check(mother.brood_ammo == 3 and mother.shell_launch_tick == sim.tick, "One rat consumed at launch")
	var shot: Dictionary = sim.projectiles[0]
	check(shot.goal.is_equal_approx(point) and is_equal_approx(shot.impact_time,10.0/24.0), "Aim between packed troopers")
	var edge: Dictionary = sim.spawn_unit(1,HEAVY,point + Vector2(0,1.19))
	sim.spawn_unit(1,HEAVY,point + Vector2(0,-1.21))
	_impact(ctx)
	check(ctx.hits == {first.id:[43.0],second.id:[43.0],edge.id:[45.0]}, "Full damage to touching enemies only")
	check(sim.events.all(func(e):return e.type != "point_defense_intercept"), "Uninterceptable")

func _check_lead(kill_target: bool) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	sim.tick = 1
	var mother: Dictionary = sim.spawn_unit(1,MOTHER,CENTER)
	var victim: Dictionary = sim.spawn_unit(0,TROOPER,CENTER - Vector2(10,0))
	var ctx := _aim(sim,mother,{victim.id:Vector2(0,2.25)/sim.rules.tick_rate})
	_queue(ctx)
	Sim.AttackSequences.advance(sim,ctx)
	var shot: Dictionary = sim.projectiles[0]
	check(shot.goal.y > victim.pos.y + 0.9, "Lead a moving enemy")
	mother.hp = 0
	sim.skill_system.death({"sim":sim,"dead":mother})
	sim.units.erase(mother)
	sim.brood_carriers[mother.id].settle_loads(sim)
	sim.skill_system.prune(sim,sim.units)
	sim._prune_unit_instances()
	check(sim.units.filter(func(u):return u.kind == "assimilator_bomb_rat").size() == 3,
		"An airborne rat is not released with the remaining stock")
	victim.pos.y += 3
	if kill_target:
		sim.units.erase(victim)
		Projectiles.target_died(sim,victim)
	var newcomer: Dictionary = sim.spawn_unit(0,TROOPER,mother.shell_aim)
	_impact(ctx)
	check(ctx.hits == {newcomer.id:[43.0]}, "Fixed impact after target evasion or death and source removal")

func _check_focus() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	sim.tick = 1
	var first: Dictionary = sim.spawn_unit(0,MOTHER,CENTER + Vector2(0,2))
	var second: Dictionary = sim.spawn_unit(0,MOTHER,CENTER - Vector2(0,2))
	var far: Dictionary = sim.spawn_unit(1,TROOPER,CENTER + Vector2(11,0))
	var near: Dictionary = sim.spawn_unit(1,TROOPER,CENTER + Vector2(6,0))
	far.hp = 41
	sim.spawn_unit(1,TROOPER,CENTER + Vector2(11.5,0)).cloaked = true
	sim.spawn_unit(1,TROOPER,CENTER + Vector2(12.1,0))
	first.locked_target_id = near.id
	var ctx := _aim(sim,first)
	check(ctx.target.id == far.id, "Reassess the rear line without selecting unseen or out-of-range enemies")
	_queue(ctx)
	check(_aim(sim,second).target.id == near.id, "Reserve lethal damage already queued this step")
	Sim.AttackSequences.advance(sim,ctx)
	check(_aim(sim,second).target.id == near.id, "Reserve lethal damage in flight")
	sim.units.erase(near)
	check(not _aim(sim,second).armed, "Wait rather than overspend on the last enemy")

func _check_interrupt() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	sim.tick = 1
	var mother: Dictionary = sim.spawn_unit(0,MOTHER,CENTER)
	sim.spawn_unit(1,HEAVY,CENTER + Vector2(10,0))
	var ctx := _aim(sim,mother)
	_queue(ctx)
	mother.interference_until_tick = 2
	Sim.AttackSequences.advance(sim,ctx)
	check(mother.brood_ammo == 4 and sim.projectiles.is_empty(), "Interruption before discharge saves the rat")
	sim.tick = 2
	var ammo = sim.skill_system.get_component(mother,"brood_ammo")
	for i in 4:ammo.consume(sim)
	ctx = _aim(sim,mother)
	ctx.moves[mother.id] = CENTER + Vector2.RIGHT
	sim.skill_system.after_action(ctx)
	check(not ctx.armed and not ctx.moves.has(mother.id), "Empty launcher holds position")

func _check_base() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	sim.tick = 1
	var mother: Dictionary = sim.spawn_unit(0,MOTHER,sim.base_pos(1) - Vector2(10,0))
	var ctx := _aim(sim,mother)
	_queue(ctx)
	Sim.AttackSequences.advance(sim,ctx)
	var near: Dictionary = sim.spawn_unit(1,TROOPER,sim.base_pos(1) + Vector2(0,0.95))
	_impact(ctx)
	check(ctx.base_hits == [0.0,35.0] and ctx.hits == {near.id:[43.0]}, "Base and nearby soldier each hit once")
