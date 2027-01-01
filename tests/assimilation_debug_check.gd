extends SceneTree
## 停在第 0 步检查面板触控、同化者派遣和战报重放，使用隔离的 user://。
const Sim = preload("res://scripts/battle_sim.gd")
var failures := 0
var game

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("Assimilation debug: ", message)

func _tap(rect: Rect2) -> void:
	var point: Vector2 = game._ui_origin() + rect.get_center() * game._ui_scale()
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = point
		event.pressed = pressed
		game._gui_input(event)
	await process_frame
	await process_frame

func _run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	for action in ["menu_start","setup_reset","setup_confirm","debug"]:
		game.handle_action(action)
	await process_frame
	await process_frame
	var buttons := {}
	for button in game.buttons:
		if not button.action.begins_with("debug"):continue
		check(Rect2(172,64,1096,772).encloses(button.rect), "Panel bounds " + button.action)
		for rect in buttons.values():
			check(not button.rect.intersects(rect), "Button overlap " + button.action)
		buttons[button.action] = button.rect
	for action in ["debug_minerals","debug_both","debug_ally","debug_enemy","debug_clear","debug_restore",
			"debug_breaker","debug_transport","debug_firebike","debug_medic","debug_flak","debug_star",
			"debug_mudbeast","debug_infector","debug_mudtongue","debug_mother","debug_bomb_rat","debug_coroner","debug_sprayer","debug"]:
		check(buttons.has(action), "Button " + action)
	var sim = game.sim
	var funds: Array = sim.minerals.duplicate()
	var wave: int = sim.next_wave_tick
	var base_count: int = sim.units.size()
	# 先占用空中席位，再连续派出母体和爆鼠。
	for key in ["coroner","mother","mother","bomb_rat","bomb_rat","sprayer","sprayer"]:
		var action: String = "debug_" + key
		var at: int = sim.units.size()
		await _tap(buttons[action])
		check(sim.journal.actions.back().type == action, "Record " + action)
		check(sim.units.size() == at + (2 if key == "mother" else 1), "Spawn count " + key)
		var unit: Dictionary = sim.units[at]
		check(unit.kind == "assimilator_" + key and sim.catalog[unit.kind].name in game.debug_message, "Spawn " + key)
		if key == "mother":
			check(unit.brood_ammo == 4 and sim.units[at + 1].kind == "assimilator_coroner", "Ammo and escort")
		for ally in sim.units.slice(at):
			check(ally.team == 0 and ally.force_id == "assimilator" and sim.by_id.has(ally.id), "Registered ally")
			for other in sim.units:
				if ally.id == other.id or sim.catalog[ally.kind].layer != sim.catalog[other.kind].layer:continue
				check(ally.pos.distance_to(other.pos) >= sim.body_radius(ally) + sim.body_radius(other), "Separate slots")
	check(sim.formations == [[],[]] and sim.minerals == funds and sim.next_wave_tick == wave, "No cost or wave change")
	var replay = Sim.new(sim.journal.seed,sim.journal.settings)
	for action in sim.journal.actions:
		check(replay.apply_action(action).is_empty(), "Replay " + action.type)
	check(sim.units.size() == replay.units.size(), "Replay count")
	for unit in sim.units:
		var copy: Dictionary = replay.by_id.get(unit.id,{})
		check(copy.get("kind") == unit.kind and copy.pos == unit.pos, "Replay identity and position")
	await _tap(buttons.debug_clear)
	check(sim.units.size() == base_count and sim.by_id.size() == base_count, "Clear all dispatches")
	check(sim.assimilation.factories.is_empty() and sim.assimilation.carriers.is_empty(), "Clear factory and escort registrations")
	check(sim.brood_carriers.is_empty() and sim.sludge.pixels.is_empty(), "Clear ammunition and sludge")
	await _tap(buttons.debug)
	check(not game.debug_open and sim.tick == 0 and replay.tick == 0, "No battle ticks")
	sim.finished = true
	var legacy = Sim.new(42, {"frontier":false})
	for action in ["debug_mother","debug_coroner","debug_bomb_rat","debug_sprayer"]:
		check(not sim.apply_action({"type":action}).is_empty(), "Disabled after match " + action)
		check(not legacy.apply_action({"type":action}).is_empty(), "Disabled in legacy rules " + action)
	game.queue_free()
	await process_frame
	if not failures:print("PASS assimilation debug taps, replay and reset")
	quit(int(failures != 0))
