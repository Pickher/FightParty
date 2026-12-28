extends SceneTree
## 验证第 0 步调试面板及真实计时交战、正常波次、战报重放。请使用隔离的 user://。
const Sim = preload("res://scripts/battle_sim.gd")
var game
var failures := 0
var checks := 0

func _initialize() -> void:
	preload("res://tests/legacy_front_fixture.gd").install()
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", label)

func _tap(action: String) -> void:
	await process_frame
	await process_frame
	for button in game.buttons:
		if button.action != action:continue
		var p: Vector2 = game._ui_origin() + button.rect.get_center() * game._ui_scale()
		for pressed in [true, false]:
			var event := InputEventScreenTouch.new()
			event.index = 0
			event.position = p
			event.pressed = pressed
			game._gui_input(event)
		return
	check(false,"Missing button " + action)

func _troops(team: int) -> int:
	var total := 0
	for unit in game.sim.units:
		if unit.team == team and not game.sim.is_structure(unit):total += 1
	return total

func _run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.handle_action("menu_start")
	game.handle_action("setup_reset")
	game.handle_action("setup_race:0:zerg")
	game.handle_action("setup_race:1:terran")
	game.handle_action("setup_confirm")
	var sim = game.sim
	var next_wave: int = sim.next_wave_tick
	var funds: Array = sim.minerals.duplicate()
	await _tap("debug")
	check(game.debug_open and game._navigation_blocked(),"Debug blocks battle controls")
	game.handle_action("start")
	check(not game.started, "Covered start button cannot activate")
	await _tap("debug_both")
	var reinforcements := [0,0]
	for side in 2:
		for squad in sim.force_info[sim.forces[side]].squads:
			reinforcements[side] += squad.offsets.size()
	check([_troops(0),_troops(1)]==reinforcements and sim.formations==[[],[]],"Empty rosters give only their chosen force")
	await _tap("debug_firebike")
	check(_troops(0) == reinforcements[0] + 1 and _troops(1) == reinforcements[1], "One temporary ally firebike")
	check(sim.units.back().kind == "expedition_firebike" and sim.units.back().force_id == "expedition", "Firebike belongs to force")
	await _tap("debug_transport")
	check(_troops(0) == reinforcements[0] + 2 and _troops(1) == reinforcements[1], "One temporary ally transport")
	check(sim.units.back().kind == "expedition_transport" and sim.units.back().force_id == "expedition", "Transport belongs to force")
	var transport: Dictionary = sim.units.back()
	await _tap("debug_breaker")
	check(_troops(0) == reinforcements[0] + 3 and _troops(1) == reinforcements[1], "One temporary ally breaker")
	check(sim.units.back().kind == "expedition_breaker" and sim.units.back().force_id == "expedition", "Breaker belongs to force")
	await _tap("debug_medic")
	check(_troops(0) == reinforcements[0] + 4 and _troops(1) == reinforcements[1], "One temporary ally medic")
	check(sim.units.back().kind == "expedition_medic" and sim.units.back().force_id == "expedition", "Medic belongs to force")
	check(sim.journal.actions.back().type == "debug_medic", "Medic dispatch is replayable")
	await _tap("debug_flak")
	check(_troops(0) == reinforcements[0] + 5 and _troops(1) == reinforcements[1], "Flak crew shares one temporary ally unit")
	check(sim.units.back().kind == "expedition_flak" and sim.units.back().force_id == "expedition", "Flak crew belongs to force")
	check(sim.units.back().siege_state == "mobile", "Flak crew arrives packed")
	check(sim.journal.actions.back().type == "debug_flak", "Flak dispatch is replayable")
	await _tap("debug_star")
	var star: Dictionary = sim.units.back()
	check(_troops(0) == reinforcements[0] + 6 and _troops(1) == reinforcements[1], "One temporary ally flagship")
	check(star.kind == "expedition_star" and star.force_id == "expedition", "Flagship belongs to force")
	check(star.pos.distance_to(transport.pos) >= sim.body_radius(star) + sim.body_radius(transport), "Separate air spawns")
	check(transport.cargo_used == 0 and sim.airlift.off_map.is_empty(), "Flagship dispatch does not start airlift")
	check(sim.journal.actions.back().type == "debug_star", "Flagship dispatch is replayable")
	check(sim.formations == [[], []] and sim.minerals == funds and sim.next_wave_tick == next_wave, "Trial costs no minerals, slots or time")
	await _tap("debug_clear")
	check(sim.units.size()==2 and sim.by_id.size()==2,"Keep only treasuries")
	await _tap("debug_minerals")
	check(sim.debug_unlimited_minerals and sim.wallet(1).minerals==funds[1],"Only player minerals are unlimited")
	game._go_back()
	check(not game.debug_open and not game.started,"Back closes the modal without starting the clock")
	await _tap("battle_layout")
	await _tap("debug")
	check(game.debug_open and game.formation_panel.opened,"Open from recruitment")
	await _tap("debug")
	check(not game.debug_open and game.formation_panel.opened,"Return to recruitment")
	game.handle_action("formation:close")
	check(sim.buy(0,"zergling",54)=="" and sim.evolve_recruit(0,54,0)=="","Recruit and evolve with no funds")
	check(sim.refund_value(0,54)==0 and sim.minerals==funds,"Free units never mint minerals")
	check(sim.build_tower(0)=="" and sim.upgrade_tower(0)=="" and sim.minerals==funds,"Free tower and upgrade")
	check(not sim.wallet(0).has("gas") and sim.resource_error({"cores":1},sim.wallet(0))!="","Debug only overrides minerals")
	game.paused = true
	await _tap("debug")
	await _tap("debug_minerals")
	check(sim.cancel_evolution(0,[{"cell":54,"member":0}])=="" and sim.minerals==funds,"Undo a free evolution after disabling unlimited minerals")
	check(sim.sell(0,54)=="" and sim.minerals==funds,"Sell a free group without profit")
	await _tap("debug_minerals")
	check(sim.buy(0,"zergling",54)=="" and sim.evolve_recruit(0,54,1)=="","Prepare a mixed roster")
	await _tap("debug_ally")
	var ally_wave := int(reinforcements[0]) + int(sim.catalog.zergling.spawn_count)
	check(_troops(0)==ally_wave and _troops(1)==0 and sim.is_deployed(0,54),"Ally only")
	check(sim.units.any(func(u):return u.kind=="baneling"),"Preserve evolution")
	await _tap("debug_enemy")
	check(_troops(0)==ally_wave and _troops(1)==reinforcements[1],"Enemy only")
	await _tap("debug_both")
	check(_troops(0)==2*ally_wave and _troops(1)==2*reinforcements[1],"Add both without removing survivors")
	check(sim.next_wave_tick==next_wave and sim.wave==0 and sim.tick==0 and sim.journal.waves.is_empty(),"No clock or economy advancement")
	var recorded: Array = JSON.parse_string(JSON.stringify(sim.journal.actions))
	var copy = Sim.new(42,sim.journal.settings)
	for action in recorded:
		check(copy.apply_action(action)=="","Replay command " + action.type)
	check(copy.units.size()==sim.units.size() and copy.minerals==sim.minerals and copy.formations==sim.formations,"Same command results")
	sim.incendiaries.append({"debug":true})
	sim.projectiles.append({"debug":true})
	sim.spawn_queue.append({"debug":true})
	game.handle_action("debug_clear")
	check(sim.incendiaries.is_empty() and sim.projectiles.is_empty() and sim.spawn_queue.is_empty() and sim.units.size()==3,"Clear pending attacks and summons")
	check(sim.tower_level(0)==2 and sim.formations[0].size()==1,"Tower and barracks preserved")
	for team in 2:
		sim.bases[team]=100
		sim.base_defenses[team].active=false
	var destroyed: Dictionary = sim.units[0]
	sim.units.erase(destroyed)
	sim.unit_instances.erase(destroyed.id)
	sim.skill_system.prune(sim,sim.units)
	sim.units[0].hp=15
	sim.units[0].shield=0
	await _tap("debug_restore")
	await _tap("debug_restore")
	check(sim.units.size()==3 and sim.tower_level(0)==2,"Restore exactly one treasury per side")
	for team in 2:
		check(sim.base_defenses[team].active and sim.bases[team]==sim.base_max_hp(team),"Restore base and its counterattack")
	for unit in sim.units:
		if unit.kind=="treasury":
			check(unit.hp==sim.catalog.treasury.hp and unit.shield==sim.catalog.treasury.shield,"Restore treasury HP and shields")
			check(unit.get("debug_restored",false)==(unit.team==destroyed.team),"Only rebuilt treasury is exempt from new rewards")
	await _tap("debug")
	check(game.paused and not game.debug_open,"Keep preexisting pause")
	game._new_match()
	check(not game.sim.debug_unlimited_minerals and not game.debug_open,"New match resets debug options")
	game.queue_free()
	await process_frame
	await _native_run()
	print("RESULT Debug panel ",checks," checks, ",failures," failures")
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)

## 正常运行时间内的真实交战及下一波增援。与无 Debug 的 ui_smoke 分开。
func _native_run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.handle_action("menu_start")
	game.handle_action("setup_reset")
	game.handle_action("setup_race:0:zerg")
	game.handle_action("setup_race:1:terran")
	game.handle_action("setup_pick:start_minerals:600")
	# Scratch-only preparation window: allow staged armies to meet before wave one.
	game.match_settings.first_wave_seconds = 45
	game.handle_action("setup_confirm")
	var sim = game.sim
	check(not sim.debug_unlimited_minerals and not game.started and sim.tick == 0, "Fresh paid setup")
	var cell := 54
	check(sim.buy(0,"zergling",cell) == "", "Buy paid zergling pack")
	check(sim.evolve_recruit(0,cell,0) == "", "Evolve one paid member")
	var paid: int = sim.refund_value(0,cell)
	check(paid > 0 and not sim.is_deployed(0,cell),"Paid group refundable before any spawn")
	var selected := [{"cell":cell,"member":0}]
	check(sim.cancel_evolution(0,selected) == "" and sim.evolve_recruit(0,cell,0) == "", "Paid evolution reversible before appearance")
	var funds: int = sim.minerals[0]
	var first_wave: int = sim.next_wave_tick
	await _tap("debug")
	await _tap("debug_enemy")
	check(sim.refund_value(0,cell) == paid and not sim.is_deployed(0,cell), "Enemy-only spawn preserves paid refund")
	await _tap("debug_ally")
	check(sim.is_deployed(0,cell) and sim.refund_value(0,cell) == 0, "Player appearance locks refund")
	check(sim.cancel_evolution(0,selected) != "" and sim.minerals[0] == funds,"Player appearance locks evolution refund")
	await _tap("debug_clear")
	check(sim.is_deployed(0,cell) and sim.refund_value(0,cell) == 0,"Debug clearing cannot restore refund rights")
	await _tap("debug_both")
	check(sim.tick == 0 and sim.wave == 0 and sim.next_wave_tick == first_wave and sim.minerals[0] == funds, "Immediate deployment does not advance scheduled economy")
	check(not sim.revealed and sim.visible_enemy_formation(1).is_empty(), "Staged enemy roster hidden before contact")
	await _tap("debug")
	game.handle_action("start")
	check(game.started and not game.debug_open,"Close panel and start actual battle")
	var reveal_tick := -1
	var hit_tick := -1
	var wave_events := 0
	var cap: int = first_wave + sim.wave_ticks() - 1
	while sim.tick < cap and not sim.finished:
		game.advance_tick()
		for event in sim.events:
			if event.type == "revealed":reveal_tick = sim.tick
			if event.type == "damage" and hit_tick < 0:hit_tick = sim.tick
			if event.type == "wave":wave_events += 1
		if sim.wave >= 1 and sim.revealed and hit_tick > 0:break
	check(sim.tick > 0 and sim.revealed and reveal_tick > 0 and hit_tick > 0,"Native combat reaches contact and damages a target")
	check(reveal_tick < first_wave and hit_tick < first_wave,"Staged combat can reveal intel before the first scheduled wave")
	check(sim.journal.waves.size() == 1 and sim.wave == 1 and wave_events == 1, "Exactly one ordinary wave after debug staging")
	if not sim.journal.waves.is_empty():
		check(int(sim.journal.waves[0].tick) == first_wave,"Ordinary wave retains original schedule")
	check(not sim.visible_enemy_formation(1).is_empty(),"Native encounter reveals spawned roster")

	# Replay the actual positive-tick command stream, not just the tick-zero actions.
	var journal: Dictionary = JSON.parse_string(JSON.stringify(sim.journal))
	var replay = Sim.new(int(journal.seed),journal.settings)
	var index := 0
	var actions: Array = journal.actions
	while replay.tick <= sim.tick and not replay.finished:
		while index < actions.size() and int(actions[index].tick) == replay.tick:
			check(replay.apply_action(actions[index]) == "", "Native replay action %d" % index)
			index += 1
		if replay.tick == sim.tick:break
		replay.step()
	check(index == actions.size() and replay.tick == sim.tick and replay.wave == sim.wave,"Replay consumes commands through same tick and wave")
	check(replay.minerals == sim.minerals and replay.formations == sim.formations and replay.units.size() == sim.units.size(), "Replay reproduces economy, roster and troop count")
	var same := true
	for u in sim.units:
		var other: Dictionary = replay.by_id.get(u.id,{})
		if other.is_empty() or not is_equal_approx(float(other.hp),float(u.hp)) or not other.pos.is_equal_approx(u.pos):
			same = false
			break
	check(same, "Replay reproduces all live troop positions and HP")
	print("Debug native: reveal=",reveal_tick," hit=",hit_tick," regular wave=",first_wave," replay tick=",replay.tick)
