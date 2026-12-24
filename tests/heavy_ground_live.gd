## 600 人混编窗口对照，导入资源后在项目根目录运行
## godot --path . --resolution 1152x720 --disable-vsync --fixed-fps 20 --script res://tests/heavy_ground_live.gd
## 每个画面帧推进一个模拟步，记录真实墙钟耗时。不能把固定步的 20 当作实测 FPS。
## 将同一份脚本复制到合入新模型前的版本即可对照。两版终局单位数和摘要应相同。
extends SceneTree

class TimedSim extends "res://scripts/battle_sim.gd":
	var sim_us := 0
	func step() -> Array:
		var begin := Time.get_ticks_usec()
		var events_out := super.step()
		sim_us += Time.get_ticks_usec() - begin
		return events_out

## 固定阵容，测试不追加 AI 购买或写入战报。
class Match extends "res://scripts/main.gd":
	func _ai_shop() -> void:
		pass
	func _save_journal() -> void:
		pass

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Run this benchmark in a window with --fixed-fps 20")
		quit(1)
		return
	var game = load("res://scenes/main.tscn").instantiate()
	# 替换脚本前释放尚未挂入场景的旧播放器。
	game.speaker.free()
	game.set_script(Match)
	root.add_child(game)
	await process_frame
	game.sim = TimedSim.new(42,{"structures":false,"races":["terran","terran"],"first_wave_seconds":100000.0})
	var battle = game.sim
	battle.tick = 100
	battle.revealed = true
	var center := Vector2(98,59)
	# 每边 270 名陆战队员，前排雷兽、赫克、寡妇雷各 10。直接生成以固定两边的交战距离。
	for team in 2:
		var side := -1 if team == 0 else 1
		for i in 10:
			var y := (i-4.5)*2.4
			battle.spawn_unit(team,"ultralisk",center + Vector2(side*2.3,y))
			battle.spawn_unit(team,"herc",center + Vector2(side*4.2,y-0.6))
			battle.spawn_unit(team,"widow_mine",center + Vector2(side*5.45,y+0.5))
		for i in 270:
			battle.spawn_unit(team,"rifle",center + Vector2(side*(6.9+floori(i/18.0)*1.1), ((i%18)-8.5)*1.15))
	battle._build_buckets()
	game.setup_open = false
	game.started = true
	game.accumulator = 0.0
	game.camera_follow = false
	game.camera_center = center
	game._set_camera_scale(24.0)
	var layer = game.medivac_visual.get("heavy_ground")
	print("adapter=",RenderingServer.get_video_adapter_name()," units=",battle.units.size()," size=",DisplayServer.window_get_size(), " view=",game._camera_rect())
	for i in 8:
		await RenderingServer.frame_post_draw
	var started: int = battle.tick
	battle.sim_us = 0
	var start := Time.get_ticks_usec()
	var previous := start
	var frames: Array[float] = []
	var live_models: Array[int] = []
	for i in 30:
		await RenderingServer.frame_post_draw
		var t := Time.get_ticks_usec()
		frames.append((t-previous)/1000.0)
		previous=t
		live_models.append(layer.entries.size() if layer != null else 0)
	var ms := float(previous - start)/1000.0
	var n: int = battle.tick - started
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes([battle.units, battle.projectiles, battle.attack_sequences, battle.kills, battle.damage_done]))
	frames.sort()
	print("ticks=",started,"-",battle.tick," models=",live_models.min(),"-",live_models.max(), " final_units=",battle.units.size()," digest=",digest.finish().hex_encode())
	print("frames=",frames.size()," ms/frame=",ms/30.0," sim_ms/frame=",battle.sim_us/30000.0," non_sim_ms/frame=",(ms-battle.sim_us/1000.0)/30.0, " p95=",frames[28])
	var good: bool = n == frames.size() and (layer == null or live_models.max() > 0)
	if n != frames.size():
		printerr("Expected one step per frame. Use --fixed-fps 20.")
	if layer != null and live_models.max() == 0:
		printerr("No heavy ground models were loaded. Check imported assets and 3D support.")
	game.queue_free()
	await process_frame
	quit(0 if good else 1)
