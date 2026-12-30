extends SceneTree
## 单独传入死亡记录、拾取落点与时钟，只检查回收和转化，不推进对战。
const Sim = preload("res://scripts/battle_sim.gd")
const MOTHER := "assimilator_mother"
const CORONER := "assimilator_coroner"
const RIFLE := "expedition_assault"
const MEDIC := "expedition_medic"
const FLAK := "expedition_flak"
const GUNNER := "expedition_demolisher"
const CENTER := Vector2(74,36)
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Assimilation: ", label)

func _initialize() -> void:
	_eligible()
	_fire_deaths()
	_convert(0, RIFLE, "assimilator_assault", 5)
	_convert(1, MEDIC, "assimilator_assault", 5)
	_convert(0, FLAK, "assimilator_assault", 5)
	_convert(1, GUNNER, "assimilator_demolisher", 7)
	_redirect_and_drop()
	_capacity()
	if failures == 0:print("PASS corpse recovery and assimilation factory")
	quit(int(failures != 0))

func _remove(sim, unit: Dictionary) -> void:
	unit.hp = 0
	sim.units.erase(unit)
	sim.skill_system.prune(sim,sim.units)
	sim._prune_unit_instances()

func _death(sim, team: int, kind: String, at: Vector2, style := "") -> int:
	var dead: Dictionary = sim.spawn_unit(team,kind,at)
	var event := {"type":"death","id":dead.id,"team":team,"pos":at}
	sim.sludge.record_death(sim,dead,event)
	if not style.is_empty():event.death_style = style
	sim.events.append(event)
	_remove(sim,dead)
	return dead.id

func _settle(sim) -> void:
	sim.assimilation.settle(sim)
	sim.skill_system.end_frame(sim.units)
	sim.events.clear()

func _eligible() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var first: Dictionary = sim.spawn_unit(0,CORONER,CENTER)
	var stats: Dictionary = sim.catalog[CORONER]
	check(stats.cost == 180 and first.hp == 75 and stats.layer == "air" and stats.armor == 1, "Carrier stats")
	check(stats.target_layers.is_empty() and sim.combat_units(0) == 0, "Unarmed")
	var idle := {"sim":sim,"unit":first,"dt":1.0/sim.rules.tick_rate,"moves":{}}
	sim.skill_system.before_target(idle)
	check(idle.moves[first.id] == first.pos, "No mother or ground allies, hold position")
	sim.place_sludge(0,CENTER)
	_death(sim,1,RIFLE,CENTER)
	_settle(sim)
	var mother: Dictionary = sim.spawn_unit(0,MOTHER,CENTER + Vector2.RIGHT*2)
	var escort: Dictionary = sim.units.back()
	check(escort.kind == CORONER and escort.id != mother.id, "Independent escort")
	check(escort.pos.distance_to(first.pos) >= sim.body_radius(escort) + sim.body_radius(first), "Air separation")
	var dry := CENTER - Vector2(5,0)
	_death(sim,1,RIFLE,dry)
	sim.place_sludge(0,dry)
	_death(sim,0,RIFLE,CENTER)
	_death(sim,1,"expedition_breaker",CENTER)
	_death(sim,1,"assimilator_assault",CENTER)
	var id := _death(sim,1,RIFLE,CENTER)
	sim.melt_sludge(CENTER,3)
	_settle(sim)
	check(sim.assimilation.corpses.keys() == [id], "Only original enemies on mud at death qualify")
	check(first.corpse_id == id and escort.corpse_id == 0, "Nearest carrier alone claims corpse")
	sim.tick = int(30 * sim.rules.tick_rate)
	_settle(sim)
	check(sim.assimilation.corpses.is_empty() and first.corpse_id == 0, "Uncollected reservations decay")
	sim.place_sludge(0,CENTER)
	_death(sim,1,GUNNER,CENTER)
	_remove(sim,mother)
	_settle(sim)
	check(sim.assimilation.corpses.is_empty(), "No corpses if last mother dies in same batch")

func _fire_deaths() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	sim.spawn_unit(0,MOTHER,CENTER + Vector2.RIGHT*2)
	var flyer: Dictionary = sim.units.back()
	sim.place_sludge(0,CENTER)
	# 同一火区的命中彼此独立。感染者保留专用动画，爆破手照常受伤但没有燃烧死法。
	var bike: Dictionary = sim.spawn_unit(0,"expedition_firebike",CENTER - Vector2.RIGHT*3)
	var weapon: Dictionary = sim._weapon_stats(bike)
	var victims := []
	for kind in [RIFLE, GUNNER, MEDIC, FLAK, "assimilator_infector"]:
		victims.append(sim.spawn_unit(1,kind,CENTER))
	sim._build_buckets()
	var fire = Sim.AttackTypes.for_weapon(weapon)
	var frame := {"sim":sim,"unit":bike,"weapon":weapon,"goal":CENTER,"source_position":bike.pos,
		"fire_offset":0.0,"dt":weapon.delivery.seconds + weapon.delivery.tick_interval,
		"moves":{},"motion_margin":0.0,"hits":{},"base_hits":[0.0,0.0]}
	fire.emit(frame, {"source_id":bike.id,"kind":bike.kind,"team":0,"weapon":weapon,"damage_multiplier":1.0})
	fire.advance(sim,frame)
	for victim in victims:
		var kind: String = victim.kind
		var hit: Dictionary = frame.hits[victim.id].front()
		check(hit.raw == (2.5 if kind == GUNNER else 7.5) and hit.ignore_armor, "Fire damage unchanged: " + kind)
		check((hit.get("death_style") == "burn") == (kind != GUNNER), "Burn presentation: " + kind)
		check(sim.definitions[kind].burn_destroys_corpse == (kind in [RIFLE, MEDIC, FLAK]), "Corpse rule: " + kind)
	# 即使外部传入带旧通用 burn 标记的死亡事件，也要保留爆破手。
	for kind in [RIFLE, MEDIC, FLAK]:_death(sim,1,kind,CENTER,"burn")
	var id := _death(sim,1,GUNNER,CENTER,"burn")
	_settle(sim)
	check(sim.assimilation.corpses.keys() == [id] and flyer.corpse_id == id, "Only the demolisher remains for pickup")

func _convert(team: int, original: String, converted: String, seconds: int) -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var mother: Dictionary = sim.spawn_unit(team,MOTHER,CENTER)
	var flyer: Dictionary = sim.units.back()
	var rate := int(sim.rules.tick_rate)
	var half := roundi(0.5 * rate)
	sim.place_sludge(team,flyer.pos)
	var id := _death(sim,1-team,original,flyer.pos)
	_settle(sim)
	check(flyer.carry_phase == "pickup" and sim._march_speed(flyer) == 5, "Pickup and normal speed")
	sim.tick = half-1
	_settle(sim)
	check(not flyer.carrying_corpse, "Cannot collect early")
	sim.tick += 1
	_settle(sim)
	check(flyer.carrying_corpse and sim._march_speed(flyer) == 4, "Loaded flight")
	var ctx := {"sim":sim,"unit":flyer,"dt":1.0/rate,"moves":{}}
	check(sim.skill_system.before_target(ctx), "Transport owns movement")
	check(is_equal_approx(flyer.pos.distance_to(ctx.moves[flyer.id]),4.0/rate), "Return at 4 tiles/s")
	sim.tick += 31*rate
	var rear := Vector2.LEFT if team == 0 else Vector2.RIGHT
	var intake: Vector2 = mother.pos + rear * sim.body_radius(mother)
	flyer.pos = mother.pos + Vector2.UP * sim.body_radius(mother)
	_settle(sim)
	check(flyer.carry_phase == "return" and flyer.transfer_until_tick == 0, "Cannot unload at the flank")
	sim.skill_system.before_target(ctx)
	check(ctx.moves[flyer.id].is_equal_approx(flyer.pos.move_toward(intake,4.0/rate)), "Fly to rear intake")
	flyer.pos = intake
	_settle(sim)
	check(flyer.carry_phase == "deliver" and flyer.corpse_id == id, "No decay in flight")
	# Break contact during a retreat. Return to the moving intake and
	# require a full uninterrupted delivery interval at the new location.
	sim.tick += half-1
	mother.pos += rear*.9
	_settle(sim)
	check(flyer.carry_phase == "return" and flyer.transfer_until_tick == 0, "Lost contact resets delivery")
	for step in rate:
		sim.tick += 1
		sim.skill_system.before_target(ctx)
		flyer.pos = ctx.moves[flyer.id]
		_settle(sim)
		if flyer.carry_phase == "deliver":break
	check(flyer.transfer_until_tick == sim.tick+half and flyer.pos.distance_to(intake+rear*.9)<=.6, "Resume at new rear intake")
	sim.tick += half-1
	_settle(sim)
	check(mother.conversion_queue.is_empty(), "Cannot deliver early")
	sim.tick += 1
	_settle(sim)
	check(sim.assimilation.corpses.is_empty() and flyer.carry_phase == "idle", "Delivery consumes corpse")
	check(mother.conversion_ready_tick == sim.tick + seconds*rate, "Independent production timer")
	sim.tick = mother.conversion_ready_tick-1
	_settle(sim)
	check(sim.units.size() == 2, "No premature spawn")
	sim.tick += 1
	_settle(sim)
	var child: Dictionary = sim.units.back()
	check(child.kind == converted and child.id != id and child.team == team, "Correct independent product")
	check(child.force_id == "assimilator" and child.expires_tick == sim.tick + 30 * rate, "Lifetime starts at release")
	check(child.pos.distance_to(mother.pos) >= sim.body_radius(mother)+sim.body_radius(child), "Safe exit")
	_remove(sim,mother)
	_settle(sim)
	check(sim.units.has(child) and sim.assimilation.factories.is_empty(), "Products outlive factory")

func _redirect_and_drop() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var first: Dictionary = sim.spawn_unit(0,MOTHER,CENTER)
	var carrier: Dictionary = sim.units.back()
	var second: Dictionary = sim.spawn_unit(0,MOTHER,CENTER + Vector2(12,0))
	var rate := int(sim.rules.tick_rate)
	sim.place_sludge(0,carrier.pos)
	var id := _death(sim,1,RIFLE,carrier.pos)
	_settle(sim)
	sim.tick = roundi(rate * 0.5)
	_settle(sim)
	var remaining: int = 30*rate - sim.tick
	var backup = sim.assimilation.factories[second.id]
	for i in 5:backup.accept(sim, {"id":100+i,"kind":RIFLE})
	carrier.pos = first.pos + Vector2.LEFT * sim.body_radius(first)
	sim.tick += 1
	_settle(sim)
	check(carrier.carry_phase == "deliver", "Delivery started")
	_remove(sim,first)
	sim.tick += 1
	_settle(sim)
	check(carrier.factory_id == 0 and carrier.carrying_corpse and carrier.transfer_until_tick == 0,
		"Hold cargo when destination dies and backup is full")
	sim.tick = backup.state.conversion_ready_tick
	_settle(sim)
	check(carrier.factory_id == second.id and carrier.carrying_corpse, "Redirect to surviving factory")
	sim.tick += 35*rate
	carrier.pos = CENTER + Vector2(6,0)
	_remove(sim,carrier)
	_settle(sim)
	var dropped: Dictionary = sim.assimilation.corpses[id]
	check(dropped.pos == carrier.pos and dropped.expires_tick == sim.tick + remaining, "Drop resumes decay")
	check(dropped.carrier_id != 0 and sim.assimilation.carriers.has(dropped.carrier_id), "Other flyer can recover the same body")
	sim.debug_clear_units()
	check(sim.assimilation.corpses.is_empty() and sim.assimilation.carriers.is_empty()
		and sim.assimilation.factories.is_empty(), "Debug clear discards all records")

func _capacity() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var mother: Dictionary = sim.spawn_unit(0,MOTHER,CENTER)
	var flyer: Dictionary = sim.units.back()
	var factory = sim.assimilation.factories[mother.id]
	var extra: Dictionary = sim.spawn_unit(0,CORONER,flyer.pos + Vector2(0,2))
	for i in 4:factory.accept(sim, {"id":100+i,"kind":GUNNER if i==0 else RIFLE})
	sim.place_sludge(0,flyer.pos)
	_death(sim,1,RIFLE,flyer.pos)
	_death(sim,1,RIFLE,flyer.pos)
	_settle(sim)
	check(flyer.corpse_id > 0 and extra.corpse_id == 0, "Last waiting slot reserved only once")
	var blockers := []
	for i in 12:
		blockers.append(sim.spawn_unit(1,GUNNER,CENTER + Vector2.RIGHT.rotated(TAU*i/12.0)*2.2))
	sim.tick = mother.conversion_ready_tick
	_settle(sim)
	check(mother.conversion_queue.size() == 4, "Blocked exit retains first product")
	for other in blockers:_remove(sim,other)
	sim.tick += 1
	_settle(sim)
	check(sim.units.back().kind == "assimilator_demolisher" and mother.conversion_queue.size() == 3, "Next product waits for first")
	check(mother.conversion_ready_tick == sim.tick + 5*sim.rules.tick_rate, "First-in, first-out conversion")
	check(extra.corpse_id != 0, "Newly freed reservation reopens")
