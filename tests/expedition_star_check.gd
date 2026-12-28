extends SceneTree
## 单独调用舰炮、巡航与主炮组件，不推进战场或其他单位。
const Sim = preload("res://scripts/battle_sim.gd")
const Waves = preload("res://scripts/skills/services/gamma_wave_service.gd")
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
	_check_charge()
	_check_air(false)
	_check_air(true)
	_check_ground()
	if not failures:print("PASS expedition star")
	quit(int(failures != 0))

func _aim(sim, ship: Dictionary) -> Dictionary:
	sim._build_buckets()
	sim.tick += 1
	var ctx := {"sim":sim, "unit":ship, "dt":1.0 / sim.rules.tick_rate, "moves":{}, "motion":{},
		"target":{}, "can_act":true, "armed":true, "handled":false}
	check(not sim.skill_system.before_target(ctx), "Turrets and main gun leave flight controls active")
	ctx.target = sim.skill_system.select_target(sim,ship,sim._target(ship))
	sim.skill_system.on_target(ctx)
	ctx.weapon = sim._weapon_stats(ship)
	ctx.goal = sim.base_pos(1-ship.team) if ctx.target.is_empty() else ctx.target.pos
	ctx.distance = ship.pos.distance_to(ctx.goal)
	ctx.reach = sim.attack_reach(ship,ctx.target,ctx.weapon)
	if ctx.target.is_empty():ctx.reach += sim.rules.layout.base_radius
	ctx.weapon_engaged = ctx.distance <= ctx.reach and (not ctx.target.is_empty() or ctx.weapon.attacks_base)
	sim.skill_system.before_action(ctx)
	check(not ctx.armed and ctx.can_act and not ctx.handled, "No extra gun or movement lock")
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
	check(gun.damage == 10 and gun.bonus.heavy == 2 and gun.range == 7.5, "Gun damage and range")
	check(gun.hit_count == 6 and gun.attack_duration == 0.5 and gun.interval == 2, "Three double shots and a two-second reload")
	var enemy: Dictionary = sim.spawn_unit(1,"expedition_assault",CENTER + Vector2.RIGHT * 4)
	check(not stats.skills.has("point_defense") and sim.point_defenses[0].is_empty(), "No interception zone")
	check(sim.expected_damage(gun,enemy) * gun.hit_count == 48, "Six separate armor deductions")
	var ctx := _aim(sim,ship)
	check(ctx.moves.get(ship.id,CENTER).x < CENTER.x, "Back away while focusing one close enemy")
	check(sim.attack_sequences.size() == 6 and sim.attack_sequences.all(func(s):return s.target_id == enemy.id), "Only the ground mounts focus a lone soldier")
	for i in ceili(gun.attack_duration * sim.rules.tick_rate):
		if i > 0:sim.tick += 1
		Sim.AttackSequences.advance(sim,ctx)
	var attacks: Array = sim.events.filter(func(e):return e.type == "attack")
	check(attacks.size() == 36, "One layer fires 36 rounds")
	for pair in 3:
		var burst := attacks.filter(func(e):return e.strike in [pair*2, pair*2+1])
		var origins := {}
		for shot in burst:
			origins[shot.from] = true
			check(is_equal_approx(shot.time,0.1+0.2*pair), "Simultaneous twin barrels")
		check(burst.size() == 12 and origins.size() == 12, "Each pair uses separate muzzle positions")

func _check_split_fire() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(1,STAR,CENTER)
	var ground: Dictionary = sim.spawn_unit(0,"expedition_assault",CENTER + Vector2.LEFT * 4)
	var air: Dictionary = sim.spawn_unit(0,"expedition_transport",CENTER + Vector2.LEFT * 7.5)
	sim.spawn_unit(0,"expedition_demolisher",CENTER + Vector2.LEFT * 7.51)
	var ctx := _aim(sim,ship)
	var targets: Array = sim.attack_sequences.map(func(s):return s.target_id)
	check(targets.size() == 12 and targets.count(ground.id) == 6 and targets.count(air.id) == 6, "Split between in-range air and ground")
	check(ctx.moves.get(ship.id,CENTER) == CENTER, "Hold position with multiple enemies")
	for i in ceili(0.5 * sim.rules.tick_rate):
		if i > 0:sim.tick += 1
		Sim.AttackSequences.advance(sim,ctx)
	check(sim.projectiles.size() == 72, "Both layers fire together")
	for shot in sim.projectiles:
		var victim: Dictionary = sim.by_id[shot.target_id]
		check(shot.weapon.target_layers == [sim.catalog[victim.kind].layer], "No shots spill across layers")

func _check_base() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(0,STAR,sim.base_pos(1) + Vector2.LEFT * 7)
	_aim(sim, ship)
	check(sim.attack_sequences.size() == 6 and sim.attack_sequences.all(func(s):return s.target_id == -2), "Only the ground mounts fire at a base")

func _check_interrupt() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(0,STAR,CENTER)
	for i in 6:
		var position := CENTER + Vector2.RIGHT.rotated(i * TAU / 6) * 5
		sim.spawn_unit(1,"expedition_assault",position)
		sim.spawn_unit(1,"expedition_transport",position)
	var ctx := _aim(sim,ship)
	var targets := {}
	for shot in sim.attack_sequences:
		targets[shot.target_id] = true
	check(targets.size() == 12, "One assigned target per turret")
	sim.skill_system.interrupt(sim,ship)
	Sim.AttackSequences.advance(sim,ctx)
	check(sim.attack_sequences.is_empty() and sim.projectiles.is_empty(), "Interrupt all pending shots")
	check(not ship.has("gamma_aim") and not ship.has("gamma_charge"), "Interruption cancels charge")

func _check_charge() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(0,STAR,CENTER)
	var target: Dictionary = sim.spawn_unit(1,"expedition_transport",CENTER + Vector2.RIGHT * 9)
	sim.spawn_unit(1,"expedition_assault",CENTER + Vector2.RIGHT * 5)
	var ctx := _aim(sim,ship)
	check(ship.gamma_aim == target.pos and sim.attack_sequences.size() == 6, "Charge largest threat while guns fire")
	target.pos.y += 1
	sim.tick += ceili(2.5 * sim.rules.tick_rate) - 1
	sim.skill_system.before_target(ctx)
	check(sim.gamma_waves.is_empty() and ship.gamma_aim == target.pos, "Track through charge")
	sim.tick += 1
	sim.skill_system.before_target(ctx)
	check(sim.gamma_waves.size() == 1 and not ship.has("gamma_aim"), "Release at 2.5 seconds")
	var goal: Vector2 = target.pos
	target.pos.y += 2
	sim.tick += int(15 * sim.rules.tick_rate) - 1
	sim.skill_system.before_target(ctx)
	check(not ship.has("gamma_aim") and sim.gamma_waves.front().goal == goal, "Cooldown and fixed flight direction")
	sim.tick += 1
	sim.skill_system.before_target(ctx)
	check(ship.has("gamma_aim"), "Next charge after cooldown")
	sim.debug_clear_units()
	check(sim.gamma_waves.is_empty(), "Clear active waves")

func _resolve(sim) -> Dictionary:
	sim._build_buckets()
	var frame := {"dt":1.0 / sim.rules.tick_rate, "hits":{}, "moves":{}, "motion_margin":0.0}
	for i in 100:
		if sim.gamma_waves.is_empty():break
		sim.tick += 1
		Waves.advance(sim,frame)
	check(sim.gamma_waves.is_empty(), "Finite flight")
	return frame.hits

func _damage(hits: Dictionary, victim: Dictionary) -> float:
	if not hits.has(victim.id):return 0.0
	check(hits[victim.id].size() == 1 and hits[victim.id][0].ignore_armor, "One spell hit per victim")
	return hits[victim.id][0].raw

func _check_air(dodge: bool) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(0,STAR,CENTER)
	var target: Dictionary = sim.spawn_unit(1,"expedition_transport",CENTER + Vector2.RIGHT * 7)
	var path: Dictionary = sim.spawn_unit(1,STAR,CENTER + Vector2(4,0.35))
	var behind: Dictionary = sim.spawn_unit(1,STAR,CENTER + Vector2(7.1,0))
	var beyond: Dictionary = sim.spawn_unit(1,STAR,CENTER + Vector2(13,0))
	sim.spawn_unit(1,"expedition_assault",path.pos)
	sim.spawn_unit(0,STAR,path.pos)
	Waves.launch(sim,ship,sim.catalog[STAR].skills.gamma_wave,target.id,target.pos,"air")
	if dodge:target.pos.y += 2
	var hits := _resolve(sim)
	check(hits.size() == 2 and _damage(hits,path) == 100, "Only hostile aircraft along the path")
	check(_damage(hits,target) == (0 if dodge else 300), "No guaranteed hit or extra path damage")
	check(_damage(hits,behind) == (50 if dodge else 0), "Split the step crossing the aim point")
	check(not hits.has(beyond.id), "No more than double travel distance from muzzle")

func _check_ground() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var ship: Dictionary = sim.spawn_unit(0,STAR,CENTER)
	var goal := CENTER + Vector2.RIGHT * 7
	var target: Dictionary = sim.spawn_unit(1,"expedition_assault",goal)
	var inner: Dictionary = sim.spawn_unit(1,"expedition_assault",goal + Vector2(0.5,0))
	var middle: Dictionary = sim.spawn_unit(1,"expedition_assault",goal + Vector2(0,1))
	var outer: Dictionary = sim.spawn_unit(1,"expedition_assault",goal + Vector2(0,1.5))
	sim.spawn_unit(0,"expedition_assault",goal)
	sim.spawn_unit(1,"expedition_transport",goal)
	for x in range(-2,3):
		for y in range(-2,3):sim.place_sludge(1,goal + Vector2(x,y))
	Waves.launch(sim,ship,sim.catalog[STAR].skills.gamma_wave,target.id,goal,"ground")
	target.pos.y += 2
	var hits := _resolve(sim)
	check(hits.size() == 3 and not hits.has(target.id), "No guaranteed hit after leaving the blast")
	check(_damage(hits,inner)==300 and _damage(hits,middle)==150 and _damage(hits,outer)==75, "Three flak rings")
	check(sim.sludge_cells.size() == 16 and not sim.sludge_cells.has(Vector2i(goal)+Vector2i.ONE), "Melt nine tiles including corners")
	sim.debug_clear_units()
	check(sim.gamma_blasts.is_empty() and sim.sludge_cells.is_empty(), "Clear residual blast and sludge")
