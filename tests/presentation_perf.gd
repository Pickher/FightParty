# 中文导读：纯 CPU 性能基准，仅测模拟与 rifle 快照/空间索引/动画事件成本。
# 不包含共享 3D 层的快照、事件、同步和绘制，也不包含其他界面/通用特效；不是画面 FPS。
# godot --headless --path . --script res://tests/presentation_perf.gd -- --kind=rifle --count=600
# 默认测 rifle 100/300/600；--kind=marauder 为对照。预热 60 tick、采样 120 tick。
# 不实例化主场景，不写存档；同一脚本兼容有/无 prepare_events 的版本以便前后对比。
extends SceneTree

const Sim = preload("res://scripts/battle_sim.gd")
const RifleVisual = preload("res://scripts/rifle_visual.gd")
const HUGE_HP := 1000000.0

var warmup_ticks := 60
var sample_ticks := 120
var sim
var rifle_visual

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var selected_kind := ""
	var selected_count := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--kind="):selected_kind=arg.trim_prefix("--kind=")
		elif arg.begins_with("--count="):selected_count=int(arg.trim_prefix("--count="))
		elif arg.begins_with("--warmup="):warmup_ticks=int(arg.trim_prefix("--warmup="))
		elif arg.begins_with("--samples="):sample_ticks=int(arg.trim_prefix("--samples="))
	var cases: Array = [
		{"kind":"rifle","count":100},
		{"kind":"rifle","count":300},
		{"kind":"rifle","count":600}
	]
	if selected_count>0:
		cases=[{"kind":selected_kind if not selected_kind.is_empty() else "rifle","count":selected_count}]
	elif not selected_kind.is_empty():
		for item in cases:item.kind=selected_kind
	print("PRESENTATION PERF CPU ONLY; simulation + rifle bookkeeping; excludes shared 3D/events/drawing and generic effects; engine=",Engine.get_version_info().string,
		"; warmup=",warmup_ticks,"; samples=",sample_ticks)
	for item in cases:
		if not run_case(str(item.kind),int(item.count)):
			quit(1)
			return
	quit()

func run_case(kind: String, count: int) -> bool:
	if count<2 or count%2!=0 or sample_ticks<=0 or warmup_ticks<0:
		push_error("Need even count >= 2, samples > 0, warmup >= 0")
		return false
	sim=Sim.new(42,{"structures":false,"start_minerals":0,"first_wave_seconds":1000000.0})
	if not sim.definitions.has(kind):
		push_error("Unknown unit kind: "+kind)
		return false
	# Raising state.hp alone is insufficient: Unit.restore() clamps to definition.max_hp.
	# Both are in-memory copies belonging to this fresh simulation.
	sim.definitions[kind].max_hp=HUGE_HP
	sim.catalog[kind].hp=HUGE_HP
	sim.formations=[[],[]]
	sim.next_wave_tick=1000000000
	rifle_visual=RifleVisual.new()
	var half := count/2
	var rows := mini(half,50)
	var center := Vector2(float(sim.rules.world_width)*0.5,float(sim.rules.world_height)*0.5)
	for team in range(2):
		for i in range(half):
			var column := i/rows
			var row := i%rows
			var x: float = center.x+(2.2+float(column)*1.6)*(-1.0 if team==0 else 1.0)
			var y: float = center.y+(float(row)-float(rows-1)*0.5)*1.8
			var unit: Dictionary = sim.spawn_unit(team,kind,Vector2(x,y))
			unit.hp=HUGE_HP
	for _i in range(warmup_ticks):
		advance_tick()
	var samples: Dictionary = {}
	for key in ["sim_ms","snapshot_ms","observe_ms","prepare_ms","event_ms","maintenance_ms","visual_ms","combined_ms","attack_events","all_events"]:
		samples[key]=[]
	for _i in range(sample_ticks):
		var result: Dictionary = advance_tick()
		for key in samples:samples[key].append(float(result[key]))
	if sim.finished or sim.units.size()!=count or sim.wave!=0:
		push_error("Scenario did not retain its requested unit count/no-wave state: kind=%s count=%d alive=%d wave=%d finished=%s" % [kind,count,sim.units.size(),sim.wave,str(sim.finished)])
		return false
	var report: Dictionary = {}
	for key in samples:report[key]=summary(samples[key])
	print("PRESENTATION PERF %s %d units; avg/p95/max ms: sim %s, rifle bookkeeping %s, combined %s; attacks/tick %.2f" % [kind,count,timing(report.sim_ms),timing(report.visual_ms),timing(report.combined_ms),report.attack_events.avg])
	print("  rifle bookkeeping avg ms: snapshots %.3f, observe %.3f, prepare %.3f, events %.3f, maintenance %.3f" % [report.snapshot_ms.avg,report.observe_ms.avg,report.prepare_ms.avg,report.event_ms.avg,report.maintenance_ms.avg])
	return true

# Preserve the historical full-map benchmark. Use low_tier_live.gd for camera culling.
# Shared 3D processing, other visual layers, generic effects, AI and journal I/O are excluded.
func advance_tick() -> Dictionary:
	var started := Time.get_ticks_usec()
	var phase_started := started
	var rifle_before: Dictionary = {}
	for unit in sim.units:
		if unit.kind == "rifle":
			rifle_before[unit.id] = unit.duplicate()
			rifle_before[unit.id]["body_radius"] = sim.body_radius(unit)
	var snapshot_us := Time.get_ticks_usec()-phase_started
	phase_started=Time.get_ticks_usec()
	rifle_visual.observe(sim.units)
	var observe_us := Time.get_ticks_usec()-phase_started
	phase_started=Time.get_ticks_usec()
	var tick_events: Array = sim.step()
	var sim_us := Time.get_ticks_usec()-phase_started
	phase_started=Time.get_ticks_usec()
	rifle_visual.observe(sim.units, false)
	observe_us+=Time.get_ticks_usec()-phase_started
	phase_started=Time.get_ticks_usec()
	for unit in sim.units:
		if unit.kind == "rifle" and not rifle_before.has(unit.id):
			rifle_before[unit.id] = unit.duplicate()
			rifle_before[unit.id]["body_radius"] = sim.body_radius(unit)
	snapshot_us+=Time.get_ticks_usec()-phase_started
	phase_started=Time.get_ticks_usec()
	if rifle_visual.has_method("prepare_events"):rifle_visual.prepare_events(rifle_before,sim.units)
	var prepare_us := Time.get_ticks_usec()-phase_started
	phase_started=Time.get_ticks_usec()
	var attack_events := 0
	for event in tick_events:
		rifle_visual.event(event, rifle_before, sim.units, sim.revealed)
		if event.type == "attack":attack_events+=1
	var event_us := Time.get_ticks_usec()-phase_started
	phase_started=Time.get_ticks_usec()
	rifle_visual.observe(sim.units)
	observe_us+=Time.get_ticks_usec()-phase_started
	# Rifle animation housekeeping from main._process, run at 20 Hz so its clock advances.
	# Actual presentation frames may invoke this more often; it is reported separately.
	phase_started=Time.get_ticks_usec()
	var dt: float = 1.0/float(sim.rules.tick_rate)
	rifle_visual.update(dt)
	var maintenance_us := Time.get_ticks_usec()-phase_started
	var total_us := Time.get_ticks_usec()-started
	return {"sim_ms":float(sim_us)/1000.0,"snapshot_ms":float(snapshot_us)/1000.0,
		"observe_ms":float(observe_us)/1000.0,"prepare_ms":float(prepare_us)/1000.0,"event_ms":float(event_us)/1000.0,
		"maintenance_ms":float(maintenance_us)/1000.0,
		"visual_ms":float(snapshot_us+observe_us+prepare_us+event_us+maintenance_us)/1000.0,
		"combined_ms":float(total_us)/1000.0,"attack_events":attack_events,"all_events":tick_events.size()}

func summary(values: Array) -> Dictionary:
	var ordered: Array = values.duplicate()
	ordered.sort()
	var total := 0.0
	for value in values:total+=float(value)
	return {"avg":total/float(values.size()),"p95":ordered[maxi(0,ceili(float(values.size())*0.95)-1)],
		"max":ordered[-1],"total":total}

func timing(values: Dictionary) -> String:
	return "%.3f/%.3f/%.3f" % [values.avg,values.p95,values.max]
