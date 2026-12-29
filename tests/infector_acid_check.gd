extends SceneTree
## 仅驱动状态时钟和命中回调，检查叠层、余伤和消退。不调用战斗步。
const Sim = preload("res://scripts/battle_sim.gd")
const Status = preload("res://scripts/skills/services/status_service.gd")
const Shield = preload("res://scripts/skills/services/shield_service.gd")
const KIND := "assimilator_infector"
const CENTER := Vector2(74, 36)
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Infector acid: ", label)

func _initialize() -> void:
	_residual(0, false, 7, 84.0)
	_residual(1, true, 11, 116.0)
	_refresh()
	_independence()
	_protection()
	_transport()
	if not failures:
		print("PASS infector acid")
	quit(int(failures != 0))

func _hit(sim, victim: Dictionary, team: int, count: int) -> void:
	var source := {"kind":KIND, "team":team, "cloaked":false}
	Status.on_damage(sim, victim, {"source":source, "on_damage":{"corrosive_acid":count}})

func _residual(team: int, sludge: bool, seconds: int, total: float) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var victim: Dictionary = sim.spawn_unit(1 - team, "expedition_breaker", CENTER)
	var hz := int(sim.rules.tick_rate)
	if sludge:
		sim.place_sludge(team, CENTER)
	_hit(sim, victim, team, 16)
	check(sim.combat_units(team) == 1, "Residual acid survives the last attacker")
	for t in range(1, seconds * hz + 1):
		sim.tick = t
		var hits := {}
		Status.tick(sim, 1.0 / hz, hits)
		check(hits.get(victim.id, []).size() == 1, "One shared damage tick")
		if hits.has(victim.id):
			var hit: Dictionary = hits[victim.id][0]
			check(hit.ignore_armor and not hit.has("on_damage"), "Damage cannot stack itself")
			if t == 1:
				victim.shield = 0.5
				var lost := Shield.absorb(sim, victim, hit.raw, hit.ignore_armor)
				check(victim.shield == 0 and is_equal_approx(lost, 0.3), "Shield before health, no armor")
		Status.after_hits(sim, victim)
		if t == roundi(3.5 * hz) - 1:
			check(Status.acid_stacks(victim, team) == 16, "Full grace and first interval")
		if t == roundi(3.5 * hz):
			check(Status.acid_stacks(victim, team) == (15 if sludge else 14), "First decay")
	check(is_equal_approx(sim.damage_done[team], total), "Total residual damage")
	check(not Status.has_debuff(victim, sim.tick) and sim.combat_units(team) == 0, "Last stack removed")

func _refresh() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var victim: Dictionary = sim.spawn_unit(1, "expedition_assault", CENTER)
	var interval := roundi(0.5 * sim.rules.tick_rate)
	var first := roundi(3.5 * sim.rules.tick_rate)
	_hit(sim, victim, 0, 3)
	_hit(sim, victim, 0, 1)
	check(victim.dots.size() == 1 and Status.acid_stacks(victim, 0) == 4, "Burst and spray share stacks")
	sim.tick = first
	_hit(sim, victim, 0, 1)
	Status.after_hits(sim, victim)
	check(Status.acid_stacks(victim, 0) == 5, "Refresh on the decay step")
	_hit(sim, victim, 0, 14)
	sim.tick += interval
	_hit(sim, victim, 0, 1)
	sim.tick = 2 * first
	Status.after_hits(sim, victim)
	check(Status.acid_stacks(victim, 0) == 16, "Cap and refresh at cap")
	sim.place_sludge(1, CENTER)
	sim.tick += interval
	Status.after_hits(sim, victim)
	check(Status.acid_stacks(victim, 0) == 14, "Defender sludge ignored")
	sim.place_sludge(0, CENTER)
	sim.tick += interval
	Status.after_hits(sim, victim)
	check(Status.acid_stacks(victim, 0) == 13, "Entering sludge")
	victim.pos += Vector2.RIGHT * 2
	sim.tick += interval
	Status.after_hits(sim, victim)
	check(Status.acid_stacks(victim, 0) == 11, "Leaving sludge")
	_hit(sim, victim, 0, 1)
	check(Status.acid_stacks(victim, 0) == 12, "Preserve remaining stacks")

func _independence() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var victim: Dictionary = sim.spawn_unit(1, "expedition_assault", CENTER)
	sim._build_buckets()
	_hit(sim, victim, 0, 3)
	Status.queue_dot(sim, victim, {"per_second":2, "duration":1}, {"team":0, "kind":KIND})
	Status.apply(sim)
	# 控制权切换后，新敌军的酸不能继承旧敌军的层数。
	victim.team = 0
	_hit(sim, victim, 1, 1)
	check(Status.acid_stacks(victim, 0) == 3 and Status.acid_stacks(victim, 1) == 1, "Separate teams")
	check(victim.dots.size() == 3, "Ordinary poison stays independent")
	sim.tick = int(sim.rules.tick_rate) + 1
	Status.tick(sim, 1.0 / sim.rules.tick_rate, {})
	check(victim.dots.size() == 2, "Ordinary poison expires on schedule")

func _protection() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var victim: Dictionary = sim.spawn_unit(1, "expedition_assault", CENTER)
	_hit(sim, victim, 0, 4)
	check(Status.has_debuff(victim, sim.tick), "Acid alone qualifies for painkiller")
	Status.cleanse(sim, victim)
	victim.painkiller_until_tick = 20
	_hit(sim, victim, 0, 3)
	check(not Status.has_debuff(victim, sim.tick), "Cleanse and immunity")
	sim.tick = 20
	victim.invulnerable_until_tick = 21
	_hit(sim, victim, 0, 1)
	check(not Status.has_debuff(victim, sim.tick), "Invulnerable")
	sim.tick = 21
	_hit(sim, victim, 1, 3)
	check(not Status.has_debuff(victim, sim.tick), "No friendly acid")
	_hit(sim, victim, 0, 1)
	check(Status.acid_stacks(victim, 0) == 1, "New stacks after protection")

func _transport() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var victim: Dictionary = sim.spawn_unit(1, "expedition_assault", CENTER)
	_hit(sim, victim, 0, 5)
	sim.tick = roundi(4.25 * sim.rules.tick_rate)
	sim.place_sludge(0, CENTER)
	Status.tick(sim, 1.0 / sim.rules.tick_rate, {})
	check(Status.acid_stacks(victim, 0) == 1, "Missed decays in transit")
	check(is_equal_approx(sim.damage_done[0], 1.0 / sim.rules.tick_rate), "No retroactive damage")
