## 真实窗口，按 low_tier_perf.gd 的阵容预热 500 步，再交给主场景推进。
## 运行前隔离 XDG_DATA_HOME。镜头跟随战斗，保留正常的补步、绘制和音效。
extends SceneTree
const Scenario = preload("res://tests/low_tier_perf.gd")

class FixedRosterGame extends "res://scripts/main.gd":
	# 固定双方兵营，避免 AI 加购其他兵种或防御塔。
	func _ai_shop() -> void:
		pass

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("A display is required")
		quit(1)
		return
	var game = load("res://scenes/main.tscn").instantiate()
	# main 脚本初始化时就创建播放器，到 _ready 才挂入树。换脚本前释放旧实例。
	game.speaker.free()
	game.set_script(FixedRosterGame)
	root.add_child(game)
	await process_frame
	game.race_choices = Scenario.OPTIONS.races.duplicate()
	game.match_settings = Scenario.OPTIONS.duplicate(true)
	game.handle_action("setup_confirm")
	if not Scenario.buy_formation(game.sim):
		quit(1)
		return
	print("GPU=", RenderingServer.get_video_adapter_name(), " size=", DisplayServer.window_get_size())
	for i in 500:
		game.sim.step()
	game.handle_action("start")
	game.camera_center = Vector2(98,59)
	game._set_camera_scale(game.CLOSE_PIXELS_PER_CELL)
	game.camera_follow = true
	while game.sim.tick < 520 and not game.sim.finished:
		await RenderingServer.frame_post_draw
	var t0: int = game.sim.tick
	var start := Time.get_ticks_usec()
	var previous := start
	var frames: Array[float] = []
	while game.sim.tick < 600 and not game.sim.finished:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		frames.append((now - previous) / 1000.0)
		previous = now
	if game.sim.tick < 600 or frames.is_empty() or not game.sim.revealed:
		printerr("Battle did not cover the combat sample")
		quit(1)
		return
	var elapsed := (previous-start)/1000000.0
	frames.sort()
	print("ticks=", t0, " to ", game.sim.tick, " revealed=", game.sim.revealed_tick,
			" frames=", frames.size(), " elapsed=", elapsed, " fps=", frames.size()/elapsed,
			" p95_ms=", frames[ceili(frames.size()*.95)-1], " ticks/s=", (game.sim.tick-t0)/elapsed)
	game.queue_free()
	await process_frame
	quit()
