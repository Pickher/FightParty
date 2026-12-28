extends SceneTree
## 单独检查治疗分配、药效和技能时钟，不执行战斗步骤。
const Sim = preload("res://scripts/battle_sim.gd")
const Status = preload("res://scripts/skills/services/status_service.gd")
const Slow = preload("res://scripts/skills/services/slow_service.gd")
const MEDIC := "expedition_medic"
const SOLDIER := "expedition_assault"
const CENTER := Vector2(74,36)
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Medic: ", label)

func _initialize() -> void:
	_check_beams()
	_check_painkiller()
	if not failures:
		print("PASS field medic")
	quit(int(failures != 0))

func _treat(sim, medics: Array) -> Dictionary:
	sim._build_buckets()
	sim.active_beams.clear()
	var frame := {"sim":sim, "dt":0.5, "moves":{}, "heals":{}}
	sim.skill_system.frame(frame)
	for medic in medics:
		var ctx := frame.duplicate()
		ctx.unit = medic
		sim.skill_system.before_target(ctx)
	return frame.heals

func _check_beams() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var a: Dictionary = sim.spawn_unit(0, MEDIC, CENTER)
	var b: Dictionary = sim.spawn_unit(0, MEDIC, CENTER + Vector2.UP)
	var patient: Dictionary = sim.spawn_unit(0, SOLDIER, CENTER + 2 * Vector2.RIGHT)
	var machine: Dictionary = sim.spawn_unit(0, "expedition_breaker", CENTER + Vector2.DOWN)
	var stats: Dictionary = sim.catalog[MEDIC]
	check(a.hp == 60 and stats.armor_type == "light" and stats.armor == 4 and stats.damage == 0, "Defenses and no attack")
	check(stats["size"] == sim.catalog[SOLDIER]["size"] and sim.body_radius(a) == sim.body_radius(patient), "Infantry footprint")
	check(stats.energy_regen == 1 and a.energy == 150 and stats.range == 3, "Energy and reach")
	patient.hp = 20
	machine.hp = 1
	machine.slow_until_tick = 50
	sim.tick = 1
	var heals := _treat(sim, [a,b])
	check(heals == {patient.id:6.0} and sim.active_beams.size() == 1, "One beam, no self or mechanical care")
	check(a.energy == 148.5 and b.energy == 150, "Pay only once per pulse, no drug for low HP alone")
	sim.tick += int(sim.rules.tick_rate / 2)
	heals = _treat(sim, [b,a])
	check(a.energy == 147 and b.energy == 150 and heals.size() == 1, "Active beam retains its patient")
	a.energy = 1
	sim.tick += int(sim.rules.tick_rate / 2)
	heals = _treat(sim, [a,b])
	check(b.energy == 148.5 and heals.get(patient.id) == 6, "Low energy releases the patient")
	var second: Dictionary = sim.spawn_unit(0, SOLDIER, CENTER + Vector2.DOWN)
	second.hp = 32
	a.energy = 150
	sim.tick += int(sim.rules.tick_rate / 2)
	_treat(sim, [a,b])
	check(a.beam_state.target_id == second.id and b.beam_state.target_id == patient.id, "Split patients")

func _check_painkiller() -> void:
	var sim = Sim.new(7, {"frontier":true, "structures":false})
	var medic: Dictionary = sim.spawn_unit(0, MEDIC, CENTER)
	var first: Dictionary = sim.spawn_unit(0, SOLDIER, CENTER + 3.1 * Vector2.RIGHT)
	var second: Dictionary = sim.spawn_unit(0, SOLDIER, CENTER + Vector2.DOWN)
	var drug = sim.skill_system.get_component(medic, "painkiller")
	var injury = sim.skill_system.get_component(first, "injury")
	var ctx := {"sim":sim}
	var rate := int(sim.rules.tick_rate)
	first.hp = 20
	injury.on_survived(ctx)
	sim.tick = 5 * rate
	injury.on_survived(ctx)
	injury.publish()
	second.hp = 25
	second.slow_until_tick = 20 * rate
	second.slow_multiplier = 0.5
	sim._build_buckets()
	drug.on_frame(ctx)
	check(medic.energy == 150 and drug.state.charges == 2, "No drug out of range or at exactly half health")
	first.pos = CENTER + 3 * Vector2.RIGHT
	sim._build_buckets()
	medic.energy = 24
	drug.on_frame(ctx)
	check(drug.state.charges == 2 and first.get("injured", false), "Insufficient energy keeps both charges")
	medic.energy = 150
	drug.on_frame(ctx)
	check(medic.energy == 125 and drug.state.charges == 1 and first.get("painkiller_until_tick") == 15 * rate, "Injury alone qualifies at range 3")
	check(not first.get("injured", false) and sim._movement_speed(first) == 2.25 and injury.attack_rate(sim) == 1, "Lift injury immediately")
	var totals := {}
	Status.queue_dot(sim, first, {"per_second":4,"duration":3.5}, second)
	Status.queue_root(sim, first, 2)
	Status.apply(sim)
	Slow.apply(first, {"until_tick":25*rate, "multiplier":0.5}, sim.tick)
	check(not Status.has_debuff(first, sim.tick), "Reject new poison, root and slow")
	for t in range(5 * rate, 6 * rate):
		sim.tick = t
		Status.tick(sim, 1.0 / rate, {}, totals)
	second.hp = 24
	second.dots = [{"until_tick":20 * rate}]
	drug.on_frame(ctx)
	check(drug.state.charges == 1, "One second between casts")
	sim.tick += 1
	drug.on_frame(ctx)
	check(medic.energy == 100 and drug.state.charges == 0 and not Status.has_debuff(second, sim.tick), "Cleanse poison and slow with last charge")
	# 只累加治疗请求，模拟持续受伤仍低于半血的伤员。施药者已撤离。
	sim.units.erase(medic)
	sim._build_buckets()
	for t in range(6 * rate, 15 * rate):
		sim.tick = t
		Status.tick(sim, 1.0 / rate, {}, totals)
		injury.on_survived(ctx)
	check(is_equal_approx(totals[first.id], 100.0) and injury.attack_rate(sim) == 1, "Full protection and healing after caster leaves")
	sim.tick = 15 * rate
	Status.tick(sim, 1.0 / rate, {}, totals)
	check(injury.attack_rate(sim) == 0.5 and totals[first.id] == 100.0, "No second injury delay or extra healing tick")
	first.hp = 25
	injury.on_survived(ctx)
	injury.publish()
	check(injury.attack_rate(sim) == 1, "Reaching half clears the injury")
	sim.units.append(medic)
	sim._build_buckets()
	sim.tick = 20 * rate - 1
	drug.on_frame(ctx)
	check(drug.state.charges == 0, "No early refill")
	sim.tick += 1
	drug.on_frame(ctx)
	check(drug.state.charges == 1, "First charge refills after 15 seconds")
	sim.tick += 15 * rate
	drug.on_frame(ctx)
	check(drug.state.charges == 2 and drug.state.recharge_tick == 0, "Refill stops at two")
