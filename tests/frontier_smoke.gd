extends SceneTree
## 只装配开局、手动触发出兵和经济判定，不调用 step 或推进战斗时钟。
const Sim = preload("res://scripts/battle_sim.gd")
const Catalog = preload("res://scripts/catalog.gd")
const AI = preload("res://scripts/commander_ai.gd")
const Frontier = preload("res://scripts/frontier.gd")
var failures := 0

func check(ok: bool, description: String) -> void:
	if not ok:
		printerr("FAIL: ",description)
		failures += 1

func _initialize() -> void:
	call_deferred("_run")

func _manifest(sim, team: int) -> Array:
	var troops := []
	for unit in sim.units:
		if unit.team==team and unit.has("force_id"):
			troops.append([unit.kind,sim.mirror_point(1-team,unit.pos),unit.hp,unit.shield])
	return troops

func _check_assault() -> void:
	var sim = Sim.new(42,{"frontier":true,"forces":["expedition","expedition"]})
	sim.debug_spawn(0)
	var squad: Array = sim.units.filter(func(u):return u.kind == "expedition_assault")
	check(squad.size() == 3,"Three assault troops")
	if squad.size() != 3:return
	var soldier: Dictionary = squad[0]
	var stats: Dictionary = sim.catalog[soldier.kind]
	check(stats.spawn_count == 3 and not stats.skills.has("stimulant"),"No stimulant on assault troops")
	check(stats.hp == 50 and stats.damage == 9 and stats.range == 5,"Assault rifle and health")
	var cycle := float(stats.interval) + float(stats.attack_duration)
	check(is_equal_approx(cycle,0.64),"Assault rifle matches the boosted rifle cycle")
	sim.debug_spawn(0)
	var ids := squad.map(func(u):return u.id)
	check(squad.all(func(u):return u.squad_ids == ids),"Later reinforcements keep separate squads")
	var goal: Vector2 = soldier.pos + Vector2.RIGHT * 0.1
	var march := {"sim":sim,"unit":soldier,"moves":{soldier.id:goal},"target":{},"weapon_engaged":false}
	squad[1].pos = soldier.pos - Vector2.RIGHT * 5
	sim.skill_system.after_action(march)
	check(soldier.pos.x < march.moves[soldier.id].x and march.moves[soldier.id].x < goal.x,"Leader slows for stragglers")
	march.target = {"id":-2}
	march.moves[soldier.id] = goal
	sim.skill_system.after_action(march)
	check(march.moves[soldier.id] == goal,"Independent target pursuit")

	# 只给受伤组件传入独立时钟，战场保持在第 0 步。
	var injury = sim.skill_system.get_component(soldier,"injury")
	var clock := {"catalog":sim.catalog,"rules":sim.rules,"tick":0}
	var ctx := {"sim":clock,"unit":soldier}
	var delay := int(5 * sim.rules.tick_rate)
	soldier.hp = 24
	injury.on_survived(ctx)
	clock.tick = delay - 1
	soldier.hp = 25
	injury.on_survived(ctx)
	soldier.hp = 23
	clock.tick = delay
	injury.on_survived(ctx)
	clock.tick = 2 * delay - 1
	soldier.hp = 20
	injury.on_survived(ctx)
	check(injury.attack_rate(sim) == 1.0 and sim._movement_speed(soldier) == 2.25,"Healing interrupts the countdown")
	clock.tick += 1
	injury.on_survived(ctx)
	injury.publish()
	check(soldier.get("injured",false) and sim.skill_system.attack_rate(sim,soldier) == 0.5 and sim._movement_speed(soldier) == 1.125,"Five continuous seconds below half")
	check(is_equal_approx(cycle / sim.skill_system.attack_rate(sim,soldier),1.28),"Injury halves the new fire rate")
	check(sim._movement_speed(squad[1]) == 2.25 and sim.skill_system.attack_rate(sim,squad[1]) == 1.0,"Unaffected squad mates")
	soldier.hp = 25
	injury.on_survived(ctx)
	injury.publish()
	check(not soldier.get("injured",false) and sim._movement_speed(soldier) == 2.25 and injury.attack_rate(sim) == 1.0,"Recover at half health")
	check(sim.tick == 0,"No combat steps during skill checks")

func _check_demolisher() -> void:
	var sim = Sim.new(42,{"frontier":true,"forces":["expedition","expedition"]})
	sim.debug_spawn(0)
	var troops: Array = sim.units.filter(func(u):return u.kind == "expedition_demolisher")
	check(troops.size() == 4,"Four demolishers per expedition wave")
	if troops.is_empty():return
	var unit: Dictionary = troops[0]
	var weapon: Dictionary = sim._weapon_stats(unit)
	check(sim.kind_error(0,unit.kind) != "" and unit.hp == 125,"Free force unit only")
	check(weapon.target_layers == ["ground"] and weapon.range == 6 and weapon.splash == 0,"Single-target ground grenade")
	var ctx := {"sim":sim,"unit":unit,"can_act":true,"armed":true,"weapon_engaged":true,"self_costs":{},"handled":false}
	unit.hp = 40
	sim.skill_system.before_action(ctx)
	check(ctx.self_costs.is_empty(),"Overload requires more than 40 HP")
	unit.hp = 41
	sim.skill_system.before_action(ctx)
	check(ctx.self_costs.get(unit.id) == 20 and sim.skill_system.attack_rate(sim,unit) == 1.5 and sim._movement_speed(unit) == 3.375,"Overload cost and speed")
	check(unit.get("stim_until_tick") == 15 * sim.rules.tick_rate,"Overload lasts 15 seconds")
	# 按射弹发射时保存的技能配置判定，重甲加伤和命中减速互相独立。
	var impact := {"source_id":unit.id,"kind":unit.kind,"team":0,"source":unit.pos,
		"weapon":weapon,"impact_skills":sim.skill_system.impact_configs(unit)}
	for kind in ["expedition_assault","expedition_demolisher","ultralisk"]:
		var victim: Dictionary = sim.spawn_unit(1,kind,Vector2(80,36))
		var slows := {}
		sim.skill_system.wave_hit(sim,impact,victim,{},slows)
		check(sim.raw_damage(weapon,kind) == (12 if kind == "expedition_assault" else 26),"Armor bonus: "+kind)
		if kind == "expedition_demolisher":
			check(slows.get(victim.id,{}).get("multiplier") == 0.5 and slows[victim.id].until_tick == 2 * sim.rules.tick_rate + 1,"Heavy targets slowed for two seconds")
		else:
			check(slows.is_empty(),"No slow on light or massive targets: "+kind)

func _run() -> void:
	_check_assault()
	_check_demolisher()
	var factions := Catalog.races(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 18
	for choices in [["random","random"],["random","prism"],["gale","random"],["forge","forge"]]:
		for trial in 32:
			var ids := Frontier.resolve(choices, factions.keys(), true, rng)
			check(ids[0]!=ids[1],"Exclusive draw")
			if choices[1]=="prism":check(ids[1]=="prism","Reserve the explicit second choice")
	var rosters := {}
	var expected := {"expedition":7}
	var defaults = Sim.new(3,{"frontier":true})
	check(defaults.force_info.keys() == expected.keys(),"Only implemented forces are selectable")
	check(defaults.forces == ["expedition","expedition"],"Both sides default to expedition")
	check(Frontier.resolve(["random","missing"],defaults.force_info.keys(),false,rng) == defaults.forces,"Random and obsolete choices resolve to an available force")
	for faction in factions:
		var ai = AI.new(42,faction)
		var plan: Dictionary = ai.plan_turn({"wallet":{"minerals":600},"own_roster":[],"enemy_public":false,"waves_remaining":30})
		check(not plan.purchases.is_empty() and plan.purchases.all(func(order):return order.kind in ai.pool),"Computer buys its own faction")
		check(ai.pool.size()==5,"Five exclusive recruits")
		for kind in ai.pool:
			check(ai.catalog[kind].race==faction,"Only recruit own faction")
		for force in expected:
			var sim = Sim.new(3,{"frontier":true,"races":[faction,"random"],"forces":[force,force]})
			check(sim.races[0]==faction and sim.races[0]!=sim.races[1],"Exclusive factions")
			check(sim.forces==[force,force],"Mirror forces permitted")
			check(sim.visible_force(0,1)=="" and sim.visible_force(0,0)==force,"Unrevealed opponent")
			check(sim.kind_error(0, "expedition_assault")!="" and sim.kind_error(0,factions[sim.races[1]].ai.opener)!="","No paid force or cross recruitment")
			check(sim.buy(0, factions[faction].ai.opener, 54)=="","Buy opener")
			var wallet: Array = sim.minerals.duplicate()
			var next: int = sim.next_wave_tick
			sim.debug_spawn(1)
			check(_manifest(sim,1).size()==expected[force] and _manifest(sim,0).is_empty(),"Debug for one side")
			check(not sim.is_deployed(0,54) and sim.wave==0 and sim.next_wave_tick==next,"No change to opponent or schedule")
			sim.debug_clear_units()
			sim._spawn_wave()
			var arrivals := _manifest(sim,0)
			check(arrivals.size()==expected[force] and arrivals==_manifest(sim,1),"Symmetric paid and empty camps")
			if rosters.has(force):check(arrivals==rosters[force],"Identical regardless of faction")
			rosters[force] = arrivals
			check(sim.last_formations[0].size()==1 and sim.last_formations[1].is_empty(),"Paid roster stays separate")
			var copy = Sim.new(3,JSON.parse_string(JSON.stringify(sim.journal.settings)))
			for action in sim.journal.actions:
				check(copy.apply_action(action)=="","Reapply draft orders")
			copy._spawn_wave()
			check(copy.forces==sim.forces and copy.races==sim.races and _manifest(copy,1)==arrivals,"Resolved replay")
			check(sim.minerals==wallet and sim.formations[1].is_empty(),"Force costs no funds or slots")
			check(sim.journal.waves[0].forces==[force,force] and sim.journal.settings.races==sim.races,"Journal has resolved draft")
			sim.debug_clear_units()
			sim._spawn_wave()
			check(_manifest(sim,0)==arrivals and sim.formations[0].size()==1,"Force returns after defeat without stacking")
			check(sim.tick==0,"Clock stays stopped")
	var level = Sim.new(7, {"frontier":true})
	check(level.force_modes == ["auto","auto"],"Both forces default to automatic")
	check(level.set_force_strategy(0,"unknown") != "" and level.journal.actions.is_empty(),"Reject an unknown preference")
	var funds: Array = level.minerals.duplicate()
	for mode in ["save","firepower","defense","emergency","auto","defense"]:
		check(level.set_force_strategy(0,mode) == "" and level.force_modes == [mode,"auto"],"Own force preference only")
	check(level.minerals == funds and level.formations == [[],[]],"Preferences do not purchase or deploy troops")
	var restored = Sim.new(7, level.journal.settings)
	for action in level.journal.actions:
		check(restored.apply_action(action) == "","Replay strategy choice")
	check(restored.force_modes == level.force_modes,"Restore selected strategy")
	level._spawn_wave()
	check(_manifest(level,0).size() == expected[level.forces[0]],"Preference keeps the current free reinforcement roster")
	level.set_force_strategy(0,"auto")
	check(level.journal.waves[0].force_modes == ["defense","auto"],"Past wave keeps its own strategy snapshot")
	var well: Vector2 = level.economy.center_pos()
	check(well==Vector2(74,26),"North first")
	for unit in level.units:
		if unit.has("force_id") and unit.team==1:unit.pos=well
	level.economy._capture(level)
	check(level.economy.center_owner==-1,"Force alone cannot capture")
	level.spawn_unit(0,"forge_guard",well+Vector2.RIGHT)
	level.economy._capture(level)
	check(level.economy.center_owner==0 and level.economy.rates(0,1).minerals==34,"Faction captures and earns bonus")
	for i in 3:level._spawn_wave()
	check(level.economy.center_owner==-1 and level.economy.center_pos()==Vector2(74,46),"Wave 4 moves control to south")
	check(level.tick==0 and level.wave==4,"No battle steps")
	# 不写玩家偏好，直接验证两方选择、反选、建局与调试出兵。
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.speaker.stream = null
	game.handle_action("menu_start")
	game.handle_action("setup_reset")
	game.handle_action("setup_race:1:prism")
	game.handle_action("setup_race:0:prism")
	check(game.race_choices==["forge","prism"],"Cannot steal a locked faction")
	game.handle_action("setup_force:0:random")
	game.handle_action("setup_force:1:missing")
	check(game.force_choices == defaults.forces,"Only the available force remains selected")
	game._new_match()
	check(game.sim.forces==defaults.forces and game.sim.races==["forge","prism"],"Actual draft reaches battle")
	game.sim.debug_spawn(-1)
	for team in 2:
		check(_manifest(game.sim,team).size()==expected[game.sim.forces[team]] and game.sim.tick==0,"Empty barracks still field the selected force")
	game.queue_free()
	await process_frame
	print("Frontier checks: ", factions.size() * expected.size(), " pairs, failures: ",failures)
	quit(1 if failures else 0)
