# 主场景回归：确认框打开时跨波，退款从 180 矿变为 0，须按新金额重新确认。
# 用隔离的 user:// 运行：测试会走真实设置与战报保存入口。
extends SceneTree

var game
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("REFUND CONFIRM FAIL: " + message)

func run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.speaker.stream = null
	game.set_process(false)
	for variant in ["before_wave", "reconfirm", "cancel"]:
		game.handle_action("restart")
		game.handle_action("setup_reset")
		game.handle_action("setup_race:0:zerg")
		game.handle_action("setup_race:1:terran")
		game.handle_action("setup_pick:start_minerals:600")
		game.handle_action("setup_confirm")
		check(game.sim.minerals[0] == 600, "starting wallet")
		check(game.sim.recruit(0, "roach", 5) == "", "buy Roach pack")
		game.handle_action("start")
		while game.sim.wave < 1 and game.sim.tick < 300:
			game.advance_tick()
		check(game.sim.wave == 1, "regular wave 1 spawns")
		check(game.sim.evolve_recruit(0, 5, 0) == "", "evolve member of deployed group")
		game.handle_action("erase")
		game.handle_action("cell:5")
		check(game.pending_message.contains("退进化费 180 矿"), "initial quote")
		if variant != "before_wave":
			while game.sim.wave < 2 and game.sim.tick < 1200:
				game.advance_tick()
			check(game.sim.wave == 2, "battle advances while modal is open")
			check(_ravager_is_fielded(), "Ravager spawns while modal is open")
		var before: int = game.sim.minerals[0]
		var action_count: int = game.sim.journal.actions.size()
		game.handle_action("confirm_yes")
		if variant == "before_wave":
			check(game.pending_message.is_empty() and game.sim.formations[0].is_empty(), "unchanged quote confirms once")
			check(game.sim.minerals[0] == before + 180, "unfielded evolution still refunds 180")
			continue
		check(game.pending_message.contains("不退款"), "first confirmation refreshes outdated quote")
		check(game.sim.formations[0].size() == 1 and game.sim.minerals[0] == before, "first click does not remove or charge")
		check(game.sim.journal.actions.size() == action_count, "first click does not record a transaction")
		game.handle_action("confirm_no" if variant == "cancel" else "confirm_yes")
		check(game.pending_message.is_empty(), "second response closes modal")
		check(game.sim.formations[0].is_empty() == (variant == "reconfirm"), "second response controls removal")
		check(game.sim.minerals[0] == before and _ravager_is_fielded(), "no refund and fielded Ravager unaffected")
	print("REFUND CONFIRM: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	game.queue_free()
	await process_frame
	quit(int(failures != 0))

func _ravager_is_fielded() -> bool:
	return game.sim.units.any(func(unit): return unit.team == 0 and unit.kind == "ravager")
