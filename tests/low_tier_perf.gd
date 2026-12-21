## 以正常兵营、生命值和建筑跑首波 300 对 300。只计时模拟，不计绘制和摘要计算。
## 对两个版本使用同一份脚本，比较摘要和第 521～600 步的耗时。
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
const OPTIONS := {"structures":true, "races":["terran","terran"],
		"first_wave_seconds":1.0, "wave_seconds":45.0, "start_minerals":22000}

static func buy_formation(sim) -> bool:
	for team in 2:
		for cell in 100:
			var error: String = sim.buy(team, "rifle", cell)
			if not error.is_empty():
				printerr(error)
				return false
	return true

func _initialize() -> void:
	var sim = Sim.new(42, OPTIONS.duplicate(true))
	if not buy_formation(sim):
		quit(1)
		return
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	var march: Array[float] = []
	var combat: Array[float] = []
	for i in 600:
		var start := Time.get_ticks_usec()
		var events: Array = sim.step()
		var ms := (Time.get_ticks_usec() - start) / 1000.0
		if sim.tick != i + 1:
			printerr("Battle ended before sampling completed")
			quit(1)
			return
		if sim.tick == 20:
			var counts := [0, 0]
			for unit in sim.units:
				if unit.kind == "rifle":
					counts[unit.team] += 1
			if counts != [300, 300]:
				printerr("Unexpected first wave: ", counts)
				quit(1)
				return
		if sim.tick > 220 and sim.tick <= 300:
			march.append(ms)
		if sim.tick > 520:
			combat.append(ms)
		digest.update(var_to_bytes([sim.units, events, sim.bases, sim.projectiles,
				sim.attack_sequences, sim.ground_detours, sim.kills, sim.damage_done]))
		if sim.tick % 100 == 0:
			print("tick=",sim.tick," units=",sim.units.size())
	_report("march", march)
	_report("combat", combat)
	print("revealed=",sim.revealed_tick," sha256=",digest.finish().hex_encode())
	quit()

func _report(label: String, times: Array[float]) -> void:
	times.sort()
	var sum := 0.0
	for ms in times:
		sum += ms
	var mid := times.size() / 2
	print("%s (ms/tick) n=%d avg=%.3f median=%.3f p95=%.3f max=%.3f" % [
			label, times.size(), sum/times.size(), (times[mid-1]+times[mid])/2.0,
			times[ceili(times.size()*0.95)-1], times.back()])
