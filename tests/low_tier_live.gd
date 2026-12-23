## 真实窗口，按 low_tier_perf.gd 的阵容预热 500 步，再交给主场景推进。
## 运行前隔离 XDG_DATA_HOME。默认跟随战斗，可传 -- center / away / pan。
## 正常窗口、补步和绘制。额外记录扣除 sim.step 后的帧耗时（含界面和渲染等待）。
extends SceneTree
const Scenario = preload("res://tests/low_tier_perf.gd")

class TimedSim extends "res://scripts/battle_sim.gd":
	var simulation_usec := 0
	func step() -> Array:
		var start := Time.get_ticks_usec()
		var result := super.step()
		simulation_usec += Time.get_ticks_usec() - start
		return result

class FixedRosterGame extends "res://scripts/main.gd":
	var limit := 520
	var mode := "follow"
	var presentation_usec := 0

	func advance_tick() -> void:
		# 预热和采样的最后一帧可能跨过边界，不把下一段的模拟步计入本段。
		if sim.tick >= limit:
			return
		var start := Time.get_ticks_usec()
		var previous: int = sim.simulation_usec
		super.advance_tick()
		presentation_usec += Time.get_ticks_usec() - start - (sim.simulation_usec - previous)

	func _process(delta: float) -> void:
		if started and mode == "pan":
			# 每 40 步从交战点到后方再回来，按模拟时间确定路径。
			camera_center.x = lerpf(98.0, 30.0, pingpong((sim.tick - 520) / 20.0, 1.0))
		super._process(delta)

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
	game.sim = TimedSim.new(42, Scenario.OPTIONS.duplicate(true))
	var args := OS.get_cmdline_user_args()
	game.mode = args[0] if not args.is_empty() else "follow"
	if game.mode not in ["center", "away", "pan", "follow"]:
		printerr("Expected center, away, pan or follow")
		quit(1)
		return
	if not Scenario.buy_formation(game.sim):
		quit(1)
		return
	print("GPU=", RenderingServer.get_video_adapter_name(), " size=", DisplayServer.window_get_size())
	for i in 500:
		game.sim.step()
	if game.sim.units.size() != 602:
		printerr("Expected 600 soldiers and two treasuries")
		quit(1)
		return
	game.handle_action("start")
	game.camera_center = Vector2(30 if game.mode == "away" else 98,59)
	game._set_camera_scale(game.CLOSE_PIXELS_PER_CELL)
	game.camera_follow = game.mode == "follow"
	while game.sim.tick < 520 and not game.sim.finished:
		await RenderingServer.frame_post_draw
	game.limit = 600
	game.sim.simulation_usec = 0
	game.presentation_usec = 0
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
	var ticks: int = game.sim.tick - t0
	var state := HashingContext.new()
	state.start(HashingContext.HASH_SHA256)
	state.update(var_to_bytes([game.sim.units, game.sim.bases, game.sim.projectiles,
			game.sim.attack_sequences, game.sim.kills, game.sim.damage_done]))
	print("camera=", game.mode, " units=", game.sim.units.size(), " digest=", state.finish().hex_encode())
	print("sim_ms/tick=", game.sim.simulation_usec / 1000.0 / ticks,
			" presentation_ms/tick=", game.presentation_usec / 1000.0 / ticks,
			" non_sim_ms/frame=", (elapsed * 1000.0 - game.sim.simulation_usec / 1000.0) / frames.size())
	print("ticks=", t0, " to ", game.sim.tick, " revealed=", game.sim.revealed_tick,
			" frames=", frames.size(), " elapsed=", elapsed, " fps=", frames.size()/elapsed,
			" p95_ms=", frames[ceili(frames.size()*.95)-1], " ticks/s=", (game.sim.tick-t0)/elapsed)
	game.queue_free()
	await process_frame
	quit()
