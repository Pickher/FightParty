# 真实窗口、正常生命值、真实双方兵营波次。保留 main._process、绘制、音效和存档。
# godot --path . --script res://tests/live_battle_perf.gd -- --count=600 --hold=20
# 运行前应隔离 XDG_DATA_HOME；此测试照常写 user:// 设置和波次战报。
# 默认 idle 5s，等首次交战最多 180s，交战后采 20s；截图在计时段外。
extends SceneTree
const Catalog = preload("res://scripts/catalog.gd")

class FixedRosterGame:
	extends "res://scripts/main.gd"
	# 双方兵营固定，避免 AI 在压力测量中另买高级兵或防御塔。
	func _ai_shop() -> void:pass

var game
var requested_count := 600
var kind := "rifle"
var idle_seconds := 5.0
var max_wait_seconds := 180.0
var combat_seconds := 20.0
var hold_seconds := 0.0
var wave_seconds := 45.0
var output_dir := "res://build/live-perf"
var run_started := 0
var timeline: Array = []
var count_buckets: Dictionary = {}
var counted_tick := -1
var counts := [0,0]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--count="):requested_count=int(arg.trim_prefix("--count="))
		elif arg.begins_with("--kind="):kind=arg.trim_prefix("--kind=")
		elif arg.begins_with("--idle="):idle_seconds=float(arg.trim_prefix("--idle="))
		elif arg.begins_with("--max-wait="):max_wait_seconds=float(arg.trim_prefix("--max-wait="))
		elif arg.begins_with("--combat="):combat_seconds=float(arg.trim_prefix("--combat="))
		elif arg.begins_with("--hold="):hold_seconds=float(arg.trim_prefix("--hold="))
		elif arg.begins_with("--wave-seconds="):wave_seconds=float(arg.trim_prefix("--wave-seconds="))
		elif arg.begins_with("--output-dir="):output_dir=arg.trim_prefix("--output-dir=")
		else:
			abort("unknown argument: "+arg)
			return
	if DisplayServer.get_name()=="headless":
		abort("a real display is required; do not use --headless")
		return
	var catalog: Dictionary=Catalog.units()
	if not catalog.has(kind) or requested_count<2 or idle_seconds<=0 or max_wait_seconds<=0 or combat_seconds<=0 or hold_seconds<0 or wave_seconds<=0:
		abort("invalid kind, count or durations")
		return
	var pack := maxi(1,int(catalog[kind].get("spawn_count",1)))
	var groups := ceili(float(requested_count)/(2.0*pack))
	if groups>int(Catalog.rules().columns)*int(Catalog.rules().rows):
		abort("requested roster exceeds barracks capacity")
		return
	output_dir=ProjectSettings.globalize_path(output_dir) if output_dir.begins_with("res://") else output_dir
	if not output_dir.is_absolute_path():output_dir=ProjectSettings.globalize_path("res://"+output_dir)
	if DirAccess.make_dir_recursive_absolute(output_dir)!=OK:
		abort("cannot create output directory: "+output_dir)
		return
	var stamp := Time.get_datetime_string_from_system(true).replace(":","").replace("-","")
	var prefix := output_dir.path_join("live-%s-%d-%s" % [kind,groups*pack*2,stamp])
	game=load("res://scenes/main.tscn").instantiate()
	game.set_script(FixedRosterGame)
	root.add_child(game)
	await process_frame
	game.race_choices=[str(catalog[kind].race),str(catalog[kind].race)]
	game.match_settings={"start_minerals":groups*int(catalog[kind].cost),"first_wave_seconds":1.0,"wave_seconds":wave_seconds}
	game.handle_action("setup_confirm")
	game.ai.pool=[kind]
	game.ai.config={}
	game._ai_configure_gas()
	game.camera_center=Vector2(float(game.sim.rules.world_width)*0.5,float(game.sim.rules.world_height)*0.5)
	game._set_camera_scale(game.CLOSE_PIXELS_PER_CELL)
	game.camera_follow=false
	for i in range(3):await RenderingServer.frame_post_draw
	run_started=Time.get_ticks_usec()
	var phases: Array = []
	print("LIVE BATTLE PERF START kind=",kind," groups/team=",groups," units/wave=",groups*pack*2,
		" display=",DisplayServer.get_name()," GPU=",RenderingServer.get_video_adapter_name()," size=",DisplayServer.window_get_size())
	phases.append(await sample_phase("idle",idle_seconds,false))
	await capture(prefix+"-idle.png")
	# 使用真实购买入口、实际组人数、原出生区及自动波次；不改 HP/攻击/移动。
	for team in range(2):
		game.sim.economy.gas[team]=groups*int(catalog[kind].get("gas_cost",0))
		game.sim.economy.cores[team]=groups*int(catalog[kind].get("core_cost",0))
		for cell in range(groups):
			var error: String=game.sim.buy(team,kind,cell)
			if not error.is_empty():
				abort("buy failed: "+error)
				return
	game.handle_action("start")
	# 使用常用近景追战镜头；不以全图缩小单位来掩盖绘制成本。
	game.camera_center=Vector2(float(game.sim.rules.world_width)*0.5,float(game.sim.rules.world_height)*0.5)
	game._set_camera_scale(game.CLOSE_PIXELS_PER_CELL)
	game.camera_follow=true
	phases.append(await sample_phase("approach",max_wait_seconds,true))
	var contacted: bool=game.sim.revealed
	if contacted and not game.sim.finished:
		phases.append(await sample_phase("combat",combat_seconds,false))
	await capture(prefix+"-battle.png")
	var by_count: Dictionary = {}
	for key in count_buckets:
		var bucket: Dictionary=count_buckets[key]
		by_count[key]=stats(bucket.frames,bucket.ticks)
	var report := {"engine":Engine.get_version_info().string,"display":DisplayServer.get_name(),
		"gpu":RenderingServer.get_video_adapter_name(),"renderer":ProjectSettings.get_setting("rendering/renderer/rendering_method"),
		"window_size":[DisplayServer.window_get_size().x,DisplayServer.window_get_size().y],
		"camera_scale":game._camera_scale(),"camera_follow":game.camera_follow,"max_fps":Engine.max_fps,
		"kind":kind,"requested_units_per_wave":requested_count,"actual_units_per_wave":groups*pack*2,
		"groups_per_team":groups,"test_start_minerals":groups*int(catalog[kind].cost),"normal_hp":true,
		"first_wave_seconds":1.0,"wave_seconds":wave_seconds,"contacted":contacted,"contact_timeout":not contacted,
		"ended":game.sim.finished,"end_tick":game.sim.tick,"end_wave":game.sim.wave,
		"phases":phases,"by_unit_count":by_count,"timeline":timeline,
		"notes":"Real main._process and rendering/audio/save I/O. Only extra AI purchases disabled. Frame intervals use frame_post_draw wall time, not monitor scanout. Count buckets use larger combat-unit count at interval boundaries. Screenshots and report writes are outside samples; first-wave setup shortened to 1s."}
	var file := FileAccess.open(prefix+".json",FileAccess.WRITE)
	if file==null:
		abort("cannot write report: "+prefix+".json")
		return
	file.store_string(JSON.stringify(report,"  "))
	file.close()
	print("LIVE BATTLE PERF REPORT ",prefix,".json")
	print("LIVE BATTLE PERF SCREENSHOT ",prefix,"-battle.png")
	if hold_seconds>0:
		print("LIVE BATTLE PERF HOLD ",hold_seconds," seconds; gameplay continues, sampling finished")
		var until := Time.get_ticks_usec()+int(hold_seconds*1000000.0)
		while Time.get_ticks_usec()<until:await RenderingServer.frame_post_draw
	game.queue_free()
	await process_frame
	game=null
	quit()

func sample_phase(label: String, seconds: float, stop_at_contact: bool) -> Dictionary:
	await RenderingServer.frame_post_draw
	var started := Time.get_ticks_usec()
	var previous := started
	var start_tick: int=game.sim.tick
	var previous_tick := start_tick
	var next_log := started
	var frames: Array[float] = []
	var previous_count := combat_count()
	var minimum := previous_count
	var maximum := previous_count
	while Time.get_ticks_usec()-started<int(seconds*1000000.0):
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var interval := float(now-previous)/1000.0
		frames.append(interval)
		var current := combat_count()
		minimum=mini(minimum,current)
		maximum=maxi(maximum,current)
		var bucket_key := count_band(maxi(previous_count,current))
		if not count_buckets.has(bucket_key):count_buckets[bucket_key]={"frames":[],"ticks":0}
		count_buckets[bucket_key].frames.append(interval)
		count_buckets[bucket_key].ticks+=game.sim.tick-previous_tick
		if now>=next_log:
			timeline.append({"wall_seconds":float(now-run_started)/1000000.0,"phase":label,
				"tick":game.sim.tick,"wave":game.sim.wave,"friendly":counts[0],"enemy":counts[1],
				"frame_ms":interval,"revealed":game.sim.revealed,"camera_scale":game._camera_scale()})
			next_log=now+1000000
		previous=now
		previous_count=current
		previous_tick=game.sim.tick
		if (stop_at_contact and game.sim.revealed) or (game.started and game.sim.finished):break
	var result := stats(frames,game.sim.tick-start_tick)
	result.phase=label
	result.start_tick=start_tick
	result.end_tick=game.sim.tick
	result.units_min=minimum
	result.units_max=maximum
	result.units_end=previous_count
	result.end_wave=game.sim.wave
	print("LIVE BATTLE PERF PHASE ",JSON.stringify(result))
	return result

func combat_count() -> int:
	if counted_tick!=int(game.sim.tick):
		counts=[0,0]
		for unit in game.sim.units:
			if not game.sim.is_structure(unit):counts[int(unit.team)]+=1
		counted_tick=game.sim.tick
	return int(counts[0])+int(counts[1])

func count_band(count: int) -> String:
	if count==0:return "0"
	if count<=100:return "1-100"
	if count<=300:return "101-300"
	if count<=600:return "301-600"
	return "601+"

func stats(frames: Array, ticks: int) -> Dictionary:
	var ordered: Array=frames.duplicate()
	ordered.sort()
	var total := 0.0
	var over50 := 0
	var over100 := 0
	for frame in frames:
		total+=float(frame)
		if frame>50.0:over50+=1
		if frame>100.0:over100+=1
	var n := ordered.size()
	return {"frames":n,"wall_seconds":total/1000.0,"fps":float(n)*1000.0/maxf(total,0.001),
		"p50_ms":ordered[maxi(0,ceili(n*0.50)-1)] if n else 0.0,
		"p95_ms":ordered[maxi(0,ceili(n*0.95)-1)] if n else 0.0,
		"p99_ms":ordered[maxi(0,ceili(n*0.99)-1)] if n else 0.0,
		"max_ms":ordered[-1] if n else 0.0,"over_50ms":over50,"over_100ms":over100,
		"ticks_advanced":ticks,"ticks_per_wall_second":float(ticks)*1000.0/maxf(total,0.001)}

func capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var error := root.get_texture().get_image().save_png(path)
	if error!=OK:printerr("LIVE BATTLE PERF screenshot failed: ",path," code=",error)

func abort(message: String) -> void:
	printerr("LIVE BATTLE PERF FAIL: "+message)
	quit(1)
