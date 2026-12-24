extends SceneTree
## 只验证调试面板、资源和指令，时钟停在第 0 步。请使用隔离的 user://。
const Sim = preload("res://scripts/battle_sim.gd")
var game
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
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
	check(_troops(0)==4 and _troops(1)==3 and sim.formations==[[],[]],"Empty rosters give temporary starter packs")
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
	check(sim.resource_error({"gas":1},sim.wallet(0))!="" and sim.resource_error({"cores":1},sim.wallet(0))!="","Other resources still required")
	game.paused = true
	await _tap("debug")
	await _tap("debug_minerals")
	check(sim.cancel_evolution(0,[{"cell":54,"member":0}])=="" and sim.minerals==funds,"Undo a free evolution after disabling unlimited minerals")
	check(sim.sell(0,54)=="" and sim.minerals==funds,"Sell a free group without profit")
	await _tap("debug_minerals")
	check(sim.buy(0,"zergling",54)=="" and sim.evolve_recruit(0,54,1)=="","Prepare a mixed roster")
	await _tap("debug_ally")
	check(_troops(0)==4 and _troops(1)==0 and sim.is_deployed(0,54),"Ally only")
	check(sim.units.any(func(u):return u.kind=="baneling"),"Preserve evolution")
	await _tap("debug_enemy")
	check(_troops(0)==4 and _troops(1)==3,"Enemy only")
	await _tap("debug_both")
	check(_troops(0)==8 and _troops(1)==6,"Add both without removing survivors")
	check(sim.next_wave_tick==next_wave and sim.wave==0 and sim.tick==0 and sim.journal.waves.is_empty(),"No clock or economy advancement")
	var recorded: Array = JSON.parse_string(JSON.stringify(sim.journal.actions))
	var copy = Sim.new(42,sim.journal.settings)
	for action in recorded:
		check(copy.apply_action(action)=="","Replay command " + action.type)
	check(copy.units.size()==sim.units.size() and copy.minerals==sim.minerals and copy.formations==sim.formations,"Same command results")
	sim.projectiles.append({"debug":true})
	sim.spawn_queue.append({"debug":true})
	game.handle_action("debug_clear")
	check(sim.projectiles.is_empty() and sim.spawn_queue.is_empty() and sim.units.size()==3,"Clear pending attacks and summons")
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
	print("Debug panel failures: ",failures)
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
