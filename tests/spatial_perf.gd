# 中文导读：空间查询/密集行军的纯模拟基准；不绘图、不测 FPS、不写玩家存档。
# godot --headless --path . --script res://tests/spatial_perf.gd
# 可加 -- --scenario=rifle_600 --warmup=60 --samples=120；原版/优化版运行同一脚本。
# 单位按正常场内坐标生成，只提高生命上限并保留治疗所需的缺血；护盾参数不变。
# sha256 在计时外计算最终战斗状态，便于检查相同场景是否产生相同结果。
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
const HUGE_HP := 1000000.0
const CASES := {
	"rifle_100":{"count":100,"army":"rifle","support":"","far":false},
	"rifle_300":{"count":300,"army":"rifle","support":"","far":false},
	"rifle_600":{"count":600,"army":"rifle","support":"","far":false},
	"medic_600":{"count":600,"army":"rifle","support":"medic","far":false},
	"sentry_600":{"count":600,"army":"immortal","support":"sentry","far":false},
	"march_600":{"count":600,"army":"rifle","support":"","far":true}
}
var warmup_ticks := 60
var sample_ticks := 120

func _initialize() -> void:
	var selected := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario="):selected=arg.trim_prefix("--scenario=")
		elif arg.begins_with("--warmup="):warmup_ticks=int(arg.trim_prefix("--warmup="))
		elif arg.begins_with("--samples="):sample_ticks=int(arg.trim_prefix("--samples="))
		else:
			printerr("SPATIAL PERF FAIL: unknown argument ",arg)
			quit(1)
			return
	if warmup_ticks<0 or sample_ticks<=0 or (not selected.is_empty() and not CASES.has(selected)):
		printerr("SPATIAL PERF FAIL: invalid scenario, warmup or sample count")
		quit(1)
		return
	print("SPATIAL PERF CPU sim.step only; engine=",Engine.get_version_info().string,
		"; warmup=",warmup_ticks,"; samples=",sample_ticks,"; support=20%; final hash excludes timings")
	for name in CASES:
		if selected.is_empty() or selected==name:
			if not run_case(name,CASES[name]):
				quit(1)
				return
	quit()

func create_sim(config: Dictionary):
	var sim = Sim.new(42,{"structures":false,"start_minerals":0,"first_wave_seconds":1000000.0})
	sim.formations=[[],[]]
	sim.next_wave_tick=1000000000
	var kinds: Array = [config.army]
	if not str(config.support).is_empty():kinds.append(config.support)
	for kind in kinds:
		# Unit.restore() 按模板上限裁剪；治疗又读 catalog.hp，三处必须一致。
		sim.definitions[kind].max_hp=HUGE_HP
		sim.catalog[kind].hp=HUGE_HP
	var half: int = int(config.count)/2
	var rows := mini(20,half)
	var spacing := 2.0 if config.army=="immortal" else 1.1
	var center := Vector2(float(sim.rules.world_width)*0.5,float(sim.rules.world_height)*0.5)
	var front_x: float = float(sim.rules.layout.spawn_x) if config.far else center.x-2.4
	for team in range(2):
		for i in range(half):
			var kind: String = config.support if i%5==0 and not str(config.support).is_empty() else config.army
			var local_point := Vector2(front_x-float(i/rows)*spacing,center.y+(float(i%rows)-float(rows-1)*0.5)*spacing)
			var point: Vector2 = sim.mirror_point(team,local_point)
			# 拒绝越界阵列，避免单位被夹到地图边缘后形成异常压力。
			if not point.is_equal_approx(sim.clamp_to_field(point)):
				printerr("SPATIAL PERF FAIL: spawn outside field: ",point)
				return null
			var unit: Dictionary = sim.spawn_unit(team,kind,point)
			unit.hp=HUGE_HP*(0.6 if config.support=="medic" else 1.0)
			if config.support=="sentry":unit.shield=float(unit.shield)*0.2
	return sim

func run_case(name: String, config: Dictionary) -> bool:
	var sim = create_sim(config)
	if sim==null:return false
	for i in range(warmup_ticks):sim.step()
	var samples: Array[float] = []
	var phase_usec: Array[int] = []
	var phase_count: Array[int] = []
	phase_usec.resize(10)
	phase_count.resize(10)
	phase_usec.fill(0)
	phase_count.fill(0)
	var total_usec := 0
	var attacks := 0
	var moving := 0
	var healing := 0
	var restoring := 0
	for i in range(sample_ticks):
		var begin := Time.get_ticks_usec()
		var events: Array = sim.step()
		var spent := Time.get_ticks_usec()-begin
		total_usec+=spent
		samples.append(float(spent)/1000.0)
		phase_usec[sim.tick%10]+=spent
		phase_count[sim.tick%10]+=1
		# 覆盖统计全部在计时区间外；确认压力期确实行军、开火或治疗。
		for event in events:
			if event.type=="attack":attacks+=1
		for unit in sim.units:
			if unit.pos.distance_squared_to(unit.prev)>0.000001:moving+=1
		for beam in sim.active_beams:
			if bool(beam.get("healing",false)):healing+=1
			if bool(beam.get("shield_restore",false)):restoring+=1
	if sim.finished or sim.wave!=0 or sim.units.size()!=int(config.count) or sim.tick!=warmup_ticks+sample_ticks:
		printerr("SPATIAL PERF FAIL: scenario changed requested unit count/ticks/no-wave state: ",name)
		return false
	samples.sort()
	print("SPATIAL PERF %s units=%d avg/p95/max=%.3f/%.3f/%.3f ms/tick; per tick attacks=%.2f moving=%.2f heal_beams=%.2f shield_beams=%.2f" % [
		name,sim.units.size(),float(total_usec)/1000.0/sample_ticks,samples[ceili(sample_ticks*0.95)-1],samples[-1],
		float(attacks)/sample_ticks,float(moving)/sample_ticks,float(healing)/sample_ticks,float(restoring)/sample_ticks])
	var phases: Array[String] = []
	for i in range(10):
		phases.append("%d:%.3f" % [i,float(phase_usec[i])/1000.0/phase_count[i]] if phase_count[i]>0 else "%d:n/a" % i)
	print("  tick_mod10_avg_ms ",", ".join(phases),"; sha256=",state_hash(sim))
	return true

func state_hash(sim) -> String:
	var state := {"tick":sim.tick,"units":sim.units,"events":sim.events,"bases":sim.bases,
		"attack_waves":sim.attack_waves,"attack_sequences":sim.attack_sequences,"projectiles":sim.projectiles,
		"active_beams":sim.active_beams,"skill_areas":sim.skill_areas,"ground_detours":sim.ground_detours,
		"kills":sim.kills,"damage_done":sim.damage_done,"minerals":sim.minerals,"economy":sim.economy.ledger()}
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(canonical(state)))
	return digest.finish().hex_encode()

# 字典插入顺序不是战斗语义；统一排序后仍保留浮点与 Vector2 的精确二进制值。
func canonical(value: Variant) -> Variant:
	if value is Dictionary:
		var entries: Array = []
		var keys: Array = value.keys()
		keys.sort_custom(func(a,b):return str(typeof(a))+":"+var_to_str(a)<str(typeof(b))+":"+var_to_str(b))
		for key in keys:entries.append([canonical(key),canonical(value[key])])
		return ["Dictionary",entries]
	if value is Array:
		var values: Array = []
		for item in value:values.append(canonical(item))
		return ["Array",values]
	return value
