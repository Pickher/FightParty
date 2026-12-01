## 范围技能服务微基准：同一脚本可复制到优化前工作树，比较相同输入与结果 hash。
## godot --headless --path . --script res://tests/area_perf.gd
## 可加 -- --areas=8 --warmup=20 --samples=80；默认依次测 600 单位下的 1/8/32 个区域。
## 只计 Area.advance（含建桶/筛选/伤害入队）；输入恢复、hash、生成单位都在计时外。
## 不推进整局或扣除 HP，避免测量过程中单位死亡/区域过期减少实际工作量。
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
const Area = preload("res://scripts/skills/services/area_service.gd")
const UNIT_COUNT := 600
const AREA_COUNTS := [1,8,32]
var warmup_calls := 20
var sample_calls := 80

class ErrorCounter extends Logger:
	var count := 0
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type!=ERROR_TYPE_WARNING:count+=1
	func _log_message(_message: String, _error: bool) -> void:pass

func _initialize() -> void:
	var errors=ErrorCounter.new()
	OS.add_logger(errors)
	var selected := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--areas="):selected=int(arg.trim_prefix("--areas="))
		elif arg.begins_with("--warmup="):warmup_calls=int(arg.trim_prefix("--warmup="))
		elif arg.begins_with("--samples="):sample_calls=int(arg.trim_prefix("--samples="))
		else:
			printerr("AREA PERF FAIL: unknown argument ",arg)
			quit(1)
			return
	if warmup_calls<0 or sample_calls<=0 or (selected!=0 and not AREA_COUNTS.has(selected)):
		printerr("AREA PERF FAIL: invalid areas, warmup or sample count")
		quit(1)
		return
	print("AREA PERF CPU Area.advance only; engine=",Engine.get_version_info().string,
		"; warmup=",warmup_calls,"; samples=",sample_calls,"; identical restored inputs; setup/reset/hash excluded")
	for count in AREA_COUNTS:
		if selected==0 or selected==count:
			if not run_case(count):
				quit(1)
				return
	quit(1 if errors.count>0 else 0)

func run_case(area_count: int) -> bool:
	var sim=Sim.new(42,{"structures":false,"start_minerals":0,"first_wave_seconds":1000000.0})
	var kinds := ["rifle","marauder","immortal","viking"]
	var moves: Dictionary = {}
	for i in range(UNIT_COUNT):
		var point := Vector2(70.0+float(i%30)*2.0,40.0+float(i/30)*2.0)
		if not point.is_equal_approx(sim.clamp_to_field(point)):
			printerr("AREA PERF FAIL: spawn outside field: ",point)
			return false
		var unit: Dictionary=sim.spawn_unit(i%2,kinds[i%kinds.size()],point)
		# 稀疏闪现和普通跨桶移动：索引必须以 moves 为准。
		if i%29==0:
			var destination := (i+211)%UNIT_COUNT
			moves[unit.id]=Vector2(70.0+float(destination%30)*2.0,40.0+float(destination/30)*2.0)
		else:
			moves[unit.id]=point+Vector2(float(i%3-1)*0.4,float(i%5-2)*0.2)
	var source := {"id":0,"team":0,"kind":"high_templar","pos":Vector2(100,60)}
	var config := {"radius":4.0,"damage":80.0,"duration":2.0,"effect":"storm",
		"target_layers":["ground","air"],"intersect_body":true}
	for i in range(area_count):
		# 每个领域至少覆盖一个活着的敌人，数量增多时散布在整个阵列内。
		var target: Dictionary=sim.units[2*((i*37+150)%300)+1]
		Area.launch(sim,source,moves[target.id],config)
	sim.tick=20
	var templates: Array=sim.skill_areas.duplicate(true)
	var samples: Array[float] = []
	var total_usec := 0
	var first_hash := ""
	var final_hash := ""
	var victims := 0
	var hit_entries := 0
	var raw_damage := 0.0
	for call in range(warmup_calls+sample_calls):
		# 与首个已生效脉冲完全相同的输入；不把逐次增长的状态混进测量。
		sim.skill_areas=templates.duplicate(true)
		sim.events.clear()
		sim.pending_effects.clear()
		sim.damage_done=[0.0,0.0]
		var hits: Dictionary = {}
		var base_hits: Array = [0.0,0.0]
		var begin := Time.get_ticks_usec()
		Area.advance(sim,1.0/float(sim.rules.tick_rate),moves,hits,base_hits)
		var spent := Time.get_ticks_usec()-begin
		if call>=warmup_calls:
			total_usec+=spent
			samples.append(float(spent)/1000.0)
		if hits.is_empty() or sim.skill_areas.size()!=area_count or float(sim.damage_done[0])<=0.0:
			printerr("AREA PERF FAIL: missing live areas or nonzero damage, areas=",area_count)
			return false
		# 初次/末次结果必须相同；结果序列化和覆盖统计均不计入耗时。
		if call==0 or call==warmup_calls+sample_calls-1:
			final_hash=result_hash(sim,hits,base_hits)
			if call==0:first_hash=final_hash
			victims=hits.size()
			hit_entries=0
			raw_damage=0.0
			for entries in hits.values():
				for hit in entries:
					hit_entries+=1
					raw_damage+=float(hit.raw) if hit is Dictionary else float(hit)
	if first_hash!=final_hash:
		printerr("AREA PERF FAIL: restored input produced changing output, areas=",area_count)
		return false
	samples.sort()
	print("AREA PERF units=%d areas=%d avg/p95/max=%.3f/%.3f/%.3f ms/call; hit_victims=%d hit_entries=%d queued_raw=%.3f; sha256=%s" % [
		UNIT_COUNT,area_count,float(total_usec)/1000.0/sample_calls,samples[ceili(sample_calls*0.95)-1],samples[-1],
		victims,hit_entries,raw_damage,final_hash])
	return true

func result_hash(sim, hits: Dictionary, base_hits: Array) -> String:
	# 保留原命中/字典插入顺序及浮点二进制值，不能只比较命中数量。
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes({"hits":hits,"base_hits":base_hits,"damage_done":sim.damage_done,
		"areas":sim.skill_areas,"events":sim.events,"pending_effects":sim.pending_effects}))
	return digest.finish().hex_encode()
