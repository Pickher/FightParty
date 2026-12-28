extends SceneTree
## 单独调用舰炮、巡航与近防组件，不推进战场或其他单位。
const Sim = preload("res://scripts/battle_sim.gd")
const Defense = preload("res://scripts/skills/point_defense.gd")
const STAR := "expedition_star"
const CENTER := Vector2(74,36)
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("Expedition star: ", message)

func _initialize() -> void:
	_check_battery()
	_check_split_fire()
	_check_base()
	_check_interrupt()
	_check_defense()
	if not failures:print("PASS expedition star")
	quit(int(failures != 0))

func _aim(sim, ship: Dictionary) -> Dictionary:
	sim._build_buckets()
	sim.tick += 1
	var ctx := {"sim":sim, "unit":ship, "dt":1.0 / sim.rules.tick_rate, "moves":{}, "motion":{},
		"target":{}, "can_act":true, "armed":true, "handled":false}
	check(not sim.skill_system.before_target(ctx), "Turrets and defense leave flight controls active")
	ctx.target = sim.skill_system.select_target(sim,ship,sim._target(ship))
	sim.skill_system.on_target(ctx)
	ctx.weapon = sim._weapon_stats(ship)
	ctx.goal = sim.base_pos(1-ship.team) if ctx.target.is_empty() else ctx.target.pos
	ctx.distance = ship.pos.distance_to(ctx.goal)
	ctx.reach = sim.attack_reach(ship,ctx.target,ctx.weapon)
	if ctx.target.is_empty():ctx.reach += sim.rules.layout.base_radius
	ctx.weapon_engaged = ctx.distance <= ctx.reach and (not ctx.target.is_empty() or ctx.weapon.attacks_base)
	sim.skill_system.before_action(ctx)
	check(not ctx.armed and ctx.can_act and not ctx.handled, "No seventh gun or movement lock")
	sim.skill_system.after_action(ctx)
	return ctx

func _check_battery() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(0,STAR,CENTER)
	var stats: Dictionary = sim.catalog[STAR]
	check(stats.cost == 1380 and stats.spawn_count == 1 and not sim.kind_error(0,STAR).is_empty(), "Force-only flagship")
	check(stats.layer == "air" and stats.tags.has("mechanical") and stats.armor_type == "heavy", "Armored aircraft")
	check(ship.hp == 540 and stats.armor == 4 and stats.speed == 2, "Hull and cruise speed")
	var gun: Dictionary = stats.skills.independent_weapons.weapons[0].weapon
	check(stats.skills.mobile_attack.preferred_distance == 7 and stats.skills.independent_weapons.mobile, "Mobile battery standoff")
	check(gun.damage == 10 and gun.bonus.heavy == 3 and gun.range == 7.5, "Gun damage and range")
	check(gun.hit_count == 2 and gun.attack_duration == 0.3 and gun.interval == 1.7, "Twin barrels, two-second cycle")
	var enemy: Dictionary = sim.spawn_unit(1,"expedition_assault",CENTER + Vector2.RIGHT * 4)
	var ctx := _aim(sim,ship)
	check(ctx.moves.get(ship.id,CENTER).x < CENTER.x, "Back away while focusing one close enemy")
	check(sim.attack_sequences.size() == 6 and sim.attack_sequences.all(func(s):return s.target_id == enemy.id), "All mounts focus one enemy")
	for i in ceili(gun.attack_duration * sim.rules.tick_rate):
		if i > 0:sim.tick += 1
		Sim.AttackSequences.advance(sim,ctx)
	var attacks: Array = sim.events.filter(func(e):return e.type == "attack")
	var first := attacks.filter(func(e):return e.strike == 0)
	var second := attacks.filter(func(e):return e.strike == 1)
	var origins := {}
	for shot in first:
		origins[shot.from] = true
	check(origins.size() == 6, "Each pair fires from its own position")
	check(attacks.size() == 12 and first.size() == 6 and second.size() == 6 and first.back().time < second.front().time, "Two distinct six-shot bursts")

func _check_split_fire() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(1,STAR,CENTER)
	var ground: Dictionary = sim.spawn_unit(0,"expedition_assault",CENTER + Vector2.LEFT * 4)
	var air: Dictionary = sim.spawn_unit(0,"expedition_transport",CENTER + Vector2.LEFT * 7.5)
	sim.spawn_unit(0,"expedition_demolisher",CENTER + Vector2.LEFT * 7.51)
	var ctx := _aim(sim,ship)
	var targets: Array = sim.attack_sequences.map(func(s):return s.target_id)
	check(targets.size() == 6 and targets.count(ground.id) == 3 and targets.count(air.id) == 3, "Split between in-range air and ground")
	check(ctx.moves.get(ship.id,CENTER) == CENTER, "Hold position with multiple enemies")

func _check_base() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(0,STAR,sim.base_pos(1) + Vector2.LEFT * 7)
	_aim(sim, ship)
	check(sim.attack_sequences.size() == 6 and sim.attack_sequences.all(func(s):return s.target_id == -2), "All mounts can fire at an undefended base")

func _check_interrupt() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(0,STAR,CENTER)
	for i in 6:
		sim.spawn_unit(1,"expedition_assault",CENTER + Vector2.RIGHT.rotated(i * TAU / 6) * 5)
	var ctx := _aim(sim,ship)
	var targets := {}
	for shot in sim.attack_sequences:
		targets[shot.target_id] = true
	check(targets.size() == 6, "One assigned target per turret")
	sim.skill_system.interrupt(sim,ship)
	Sim.AttackSequences.advance(sim,ctx)
	check(sim.attack_sequences.is_empty() and sim.projectiles.is_empty(), "Interrupt all pending shots")
	sim.debug_clear_units()
	check(sim.point_defenses[0].is_empty(), "Clearing the ship removes its interception zone")

func _check_defense() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(0,STAR,CENTER)
	var start := CENTER + Vector2.RIGHT * 6
	var shot := {"id":1, "team":1, "kind":"expedition_flak", "pos":CENTER, "launch_time":0.0, "impact_time":0.5,
		"weapon":sim.definitions.expedition_flak.primary_weapon_data}
	check(not Defense.intercept(sim,shot,start), "Flak shell penetrates defense")
	shot.kind = "gale_special"
	shot.weapon = sim.definitions.gale_special.primary_weapon_data.duplicate(true)
	shot.weapon.damage = 30
	check(not Defense.intercept(sim,shot,start), "Thirty damage is not interceptable")
	shot.weapon.damage = 29
	shot.impact_time = 0.0
	check(not Defense.intercept(sim,shot,start), "Instant shots bypass defense")
	shot.impact_time = 0.5
	shot.pos = CENTER + Vector2.RIGHT * 4.1
	check(not Defense.intercept(sim,shot,start), "Outside the four-tile radius")
	shot.pos = CENTER + Vector2.RIGHT * 3.9
	shot.team = ship.team
	check(not Defense.intercept(sim,shot,start), "Friendly shot passes through")
	shot.team = 1
	check(Defense.intercept(sim,shot,start), "Intercept an incoming light projectile")
	shot.id += 1
	sim.tick += int(sim.rules.tick_rate) - 1
	check(not Defense.intercept(sim,shot,start), "Cooldown has not expired")
	sim.tick += 1
	check(Defense.intercept(sim,shot,start) and ship.energy == 0, "Ready after one second with no energy")
