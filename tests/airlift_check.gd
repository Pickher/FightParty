extends SceneTree
## 只装配部队和推进运输调度器。全程不进入战斗循环，不让普通武器影响载员断言。
const Sim = preload("res://scripts/battle_sim.gd")
const Planner = preload("res://scripts/skills/services/airlift_planner.gd")
const SHIP := "expedition_transport"
const ASSAULT := "expedition_assault"
const HEAVY := "expedition_demolisher"
const BREAKER := "expedition_breaker"
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("Airlift: ", message)

func _initialize() -> void:
	_check_roster()
	_check_evasive_fire()
	_check_planner()
	_check_slung_vehicle()
	_check_flak_preload()
	_check_flight()
	_check_pickup_and_evacuation()
	_check_crash()
	_check_clear()
	if failures == 0: print("PASS expedition airlift")
	quit(int(failures != 0))

func _check_roster() -> void:
	var sim = Sim.new(42, {"frontier":true})
	var stats: Dictionary = sim.catalog[SHIP]
	check(stats.status == "force" and sim.kind_error(0, SHIP) != "", "Force transport stays out of the shop")
	check(stats.cost == 500 and stats.spawn_count == 1, "One transport per 500 minerals")
	check(stats.layer == "air" and stats.hp == 300 and stats.armor_type == "heavy" and stats.armor == 4, "Transport protection")
	check(stats.speed == 2.5 and stats.energy == 0 and stats.initial_energy == 0, "Flight speed and energy")
	check(stats.damage == 10 and stats.target_layers == ["ground"] and stats.range == 5, "Ground-only machine gun")
	check(stats.attack_duration == 0 and stats.interval == 0.5, "Two shots per second")
	sim._spawn_wave()
	for team in 2:
		var force: Array = sim.units.filter(func(u):return u.team == team and u.has("force_id"))
		check(force.size() == 7 and force.filter(func(u):return u.kind == ASSAULT).size() == 3
				and force.filter(func(u):return u.kind == HEAVY).size() == 4, "Fixed wave unchanged for team %d" % team)

# 只检查技能上下文，不运行主战斗循环。
func _check_evasive_fire() -> void:
	for team in 2:
		var sim = Sim.new(42, {"frontier":true})
		var front := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var plane: Dictionary = sim.spawn_unit(team,SHIP,Vector2(74,36))
		var nearby: Dictionary = sim.spawn_unit(1-team,HEAVY,plane.pos - front)
		var attacker: Dictionary = sim.spawn_unit(1-team,ASSAULT,plane.pos + front * 4)
		var air: Dictionary = sim.spawn_unit(1-team,SHIP,plane.pos + Vector2.UP * 2)
		sim._build_buckets()
		var skill = sim.airlift.carriers[plane.id]
		var dt := 1.0 / float(sim.rules.tick_rate)
		var ctx := {"sim":sim,"unit":plane,"dt":dt,"moves":{},"handled":false,"weapon_engaged":true}
		plane.locked_target_id = nearby.id
		skill.state.goal = attacker.pos
		# 后方目标不会改变航向。受到新目标攻击后改为背离攻击者，同时保留开火权限。
		sim.skill_system.before_action(ctx)
		check((ctx.moves[plane.id]-plane.pos).dot(front) > 0 and not ctx.handled, "Move with the gun facing aft")
		plane.last_hit_tick = sim.tick
		plane.direct_hit_tick = sim.tick
		plane.direct_hit_sources[attacker.id] = true
		sim.skill_system.survived(ctx)
		sim.skill_system.publish(plane)
		sim.tick += 1
		sim.skill_system.before_target(ctx)
		check(sim._target(plane).id == attacker.id, "Return fire takes priority over a closer non-attacker")
		plane.attack_blocked_this_frame = true
		sim.skill_system.before_action(ctx)
		check(not ctx.handled and plane.airlift_heading.dot(front) < 0, "Retreat while firing")
		check(is_equal_approx(plane.pos.distance_to(ctx.moves[plane.id]), 2.5 * dt), "No attack stop or speed bonus")
		check(not sim._can_hit_unit(plane,air,sim._weapon_stats(plane)), "Gun cannot retaliate against aircraft")
		attacker.pos = plane.pos + front * 6
		sim._build_buckets()
		check(sim._target(plane).id == nearby.id, "Do not chase an attacker beyond gun range")
		plane.airlift_phase = "dropping"
		skill.state.initial_count = 1
		skill.state.sweep = Vector2.UP
		sim.skill_system.before_action(ctx)
		check(not ctx.handled and ctx.moves[plane.id] != plane.pos, "Keep firing while dropping cargo")
		plane.airlift_phase = "takeoff"
		sim.skill_system.before_action(ctx)
		check(ctx.handled and sim._target(plane).is_empty(), "No shots from off-screen flight")
		plane.airlift_phase = "escort"
		sim.tick = plane.evade_until_tick + 1
		ctx.erase("evade_direction")
		sim.skill_system.before_target(ctx)
		check(not ctx.has("evade_direction") and not skill.evading(sim), "Return to patrol after evasion")

func _check_planner() -> void:
	var sim = Sim.new(42, {"frontier":true})
	var cfg: Dictionary = sim.catalog[SHIP].skills.airlift
	check(cfg.capacity == 8 and cfg.cargo_sizes[ASSAULT] == 1 and cfg.cargo_sizes[HEAVY] == 3, "Seat costs")
	var medic := {"kind":"expedition_medic"}
	var flak := {"kind":"expedition_flak"}
	var tank := {"kind":BREAKER}
	check(cfg.cargo_sizes[medic.kind] == 1 and cfg.medic_kinds.has(medic.kind) and cfg.cargo_sizes[flak.kind] == 3
			and cfg.cargo_sizes[tank.kind] == 8, "Medic, flak and vehicle sizes")
	check(Planner.pack([flak,medic,tank], 8, cfg) == [tank], "Slung vehicle occupies all eight seats")
	check(Planner.pack([tank,medic,flak], 4, cfg) == [medic,flak], "Respect remaining capacity")
	check(Planner.pack([{"kind":"expedition_firebike"}], 8, cfg).is_empty(), "No unsupported passenger")
	for team in 2:
		check(Planner.advanced(sim, team, sim.mirror_point(team, Vector2(111,36)), cfg), "Three-quarter front is inclusive")
		check(not Planner.advanced(sim, team, sim.mirror_point(team, Vector2(110,36)), cfg), "No premature airlift")
	var ally: Dictionary = sim.spawn_unit(0, ASSAULT, Vector2(36,36))
	var enemy: Dictionary = sim.spawn_unit(1, HEAVY, Vector2(73,36))
	var intel := Planner.scan(sim, 0, cfg)
	check(not Planner.far_from_enemy(sim, ally, intel, cfg), "Exactly a quarter field is too close")
	enemy.pos += Vector2.RIGHT
	check(Planner.far_from_enemy(sim, ally, intel, cfg), "Beyond one quarter permits pickup")
	ally.last_hit_tick = sim.tick
	check(not Planner.far_from_enemy(sim, ally, intel, cfg), "No boarding under fire")

func _check_slung_vehicle() -> void:
	for plane_first in [true,false]:
		var sim = Sim.new(42, {"frontier":true})
		var front: Dictionary = sim.spawn_unit(0,ASSAULT,Vector2(112,36))
		front.last_engaged_tick = sim.tick
		var actions := ["debug_transport","debug_breaker"] if plane_first else ["debug_breaker","debug_transport"]
		for action in actions:
			check(sim.apply_action({"type":action}).is_empty(), "Dispatch " + action)
		var aircraft = sim.airlift.carriers.values().front()
		check(aircraft.owner.cargo_used == 8 and aircraft.owner.cargo_kinds == [BREAKER], "Only one vehicle under the hull")
		check(aircraft.owner.airlift_phase == "takeoff" and sim.airlift.off_map.size() == 1, "Both dispatch orders preload the vehicle")
		check(sim.units.all(func(u):return u.kind != BREAKER), "No duplicate vehicle on the ground")

func _check_flak_preload() -> void:
	for plane_first in [true, false]:
		var sim = Sim.new(42, {"frontier":true})
		var front: Dictionary = sim.spawn_unit(0,ASSAULT,Vector2(112,36))
		front.last_engaged_tick = sim.tick
		var actions := ["debug_transport","debug_flak"] if plane_first else ["debug_flak","debug_transport"]
		for action in actions:
			check(sim.apply_action({"type":action}).is_empty(), "Dispatch " + action)
		var ship: Dictionary = sim.airlift.carriers.values().front().owner
		check(ship.cargo_used == 3 and ship.cargo_kinds == ["expedition_flak"], "Preload one whole crew in three seats")
		check(sim.airlift.off_map.size() == 1 and sim.airlift.off_map.values().front().siege_state == "mobile", "Embark packed")

func _stage(sim) -> Dictionary:
	var contact: Dictionary = sim.spawn_unit(0, ASSAULT, Vector2(112,36))
	contact.last_engaged_tick = sim.tick
	check(sim.debug_transport() == "", "Dispatch one transport")
	var ship: Dictionary = sim.units.back()
	check(ship.kind == SHIP and ship.force_id == "expedition", "Transport belongs to expedition")
	sim.debug_spawn(0)
	check(ship.airlift_phase == "takeoff" and ship.cargo_used == 8, "Preload before departure")
	check(ship.cargo_kinds.count(ASSAULT) == 2 and ship.cargo_kinds.count(HEAVY) == 2, "Fill 8 seats with 2+2")
	return ship

func _advance(sim) -> void:
	sim.tick += 1
	sim.skill_system.prune(sim, sim.units)
	sim._prune_unit_instances()
	sim.airlift.advance(sim)
	sim._build_buckets()

func _check_flight() -> void:
	var sim = Sim.new(42, {"frontier":true})
	var ship := _stage(sim)
	var passengers: Dictionary = sim.airlift.off_map.duplicate()
	check(passengers.size() == 4, "Only passengers are off map during takeoff")
	for id in passengers:
		check(not sim.by_id.has(id), "No targetable passengers")
		passengers[id].hp -= 1.0
	check(sim.airlift.snapshot(1).is_empty(), "Opposing snapshot hides passenger details")
	check(sim.airlift.snapshot(0).size() == 4, "Owner sees passenger records")
	var phases := {}
	var transit_ticks := 0
	var previous := passengers.size()
	for i in range(int(sim.rules.tick_rate) * 15):
		_advance(sim)
		phases[ship.airlift_phase] = true
		if ship.airlift_phase == "transit":
			transit_ticks += 1
		if ship.cargo_kinds.size() != previous:
			check(ship.cargo_kinds.size() == previous - 1, "One passenger per release")
			previous = ship.cargo_kinds.size()
		if ship.cargo_used == 0:break
	check(transit_ticks >= 2*sim.rules.tick_rate and transit_ticks <= 3*sim.rules.tick_rate, "Two to three seconds in transit")
	check(phases.has("transit") and phases.has("arrival") and phases.has("dropping"), "Off-map flight, approach and release")
	check(ship.cargo_used == 0 and sim.airlift.off_map.is_empty(), "All cargo returned")
	for id in passengers:
		var passenger: Dictionary = passengers[id]
		check(is_same(sim.by_id.get(id), passenger), "Original passenger and ID restored")
		check(passenger.hp == sim.catalog[passenger.kind].hp - 1.0 and passenger.force_id == "expedition", "No healing or reassignment")
		check(passenger.pos.x > 74 and passenger.pos.x < 112, "Drop behind frontline")
		if passenger.kind == ASSAULT:
			check(passenger.squad_ids.size() == 2 and passenger.squad_ids.all(func(member):return passengers.has(member)),
					"Disembarking squad stays separate from troops left at home")
		check(sim.unit_model(passenger) != null and not sim.skill_system.components(passenger).is_empty(), "Model and skills preserved")

func _check_pickup_and_evacuation() -> void:
	var sim = Sim.new(42, {"frontier":true})
	sim.debug_transport()
	var outbound: Dictionary = sim.units.back()
	sim.debug_transport()
	var inbound: Dictionary = sim.units.back()
	inbound.pos = Vector2(112,36)
	var soldier: Dictionary = sim.spawn_unit(0, ASSAULT, sim.airlift.carriers[outbound.id].ramp(sim))
	var medic: Dictionary = sim.spawn_unit(0, "expedition_medic", sim.airlift.carriers[inbound.id].ramp(sim))
	_advance(sim)
	check(outbound.airlift_phase == "landing" and inbound.airlift_phase == "landing", "Land for pickup and evacuation")
	check(sim.airlift.claims.get(soldier.id) == outbound.id and sim.airlift.claims.get(medic.id) == inbound.id,
			"Separate queues for relief and evacuation")
	var evacuated := false
	for i in range(int(sim.rules.tick_rate) * 12):
		_advance(sim)
		evacuated = evacuated or sim.airlift.off_map.has(medic.id)
		if evacuated and sim.by_id.has(medic.id):break
	check(evacuated and medic.pos.x < sim.base_pos(0).x, "Evacuate medics to rear of base")
	check(soldier.pos.x > 74 and sim.by_id.has(soldier.id), "Transport isolated fighter across the field")

func _check_crash() -> void:
	var sim = Sim.new(42, {"frontier":true})
	var ship := _stage(sim)
	var ids: Array = sim.airlift.off_map.keys()
	ship.hp = 0
	# 直接调用死亡钩子，只核对舱内人员的损失。飞机本身的损失由普通战斗流程统计。
	sim.skill_system.death({"sim":sim, "dead":ship})
	sim.units.erase(ship)
	_advance(sim)
	check(sim.losses[0] == ids.size() and sim.airlift.off_map.is_empty(), "Passenger losses on crash")
	for id in ids:
		check(not sim.unit_instances.has(id) and not sim.by_id.has(id), "Lost passengers cannot disembark")

func _check_clear() -> void:
	var sim = Sim.new(42, {"frontier":true})
	var ship := _stage(sim)
	for i in range(int(sim.rules.tick_rate) * 5):
		_advance(sim)
		if ship.airlift_phase == "transit":break
	check(ship.airlift_phase == "transit" and not sim.by_id.has(ship.id), "No targetable ship mid-flight")
	sim.debug_clear_units()
	check(sim.airlift.off_map.is_empty(), "Debug reset releases suspended units")
	for i in range(int(sim.rules.tick_rate) * 5):_advance(sim)
	check(sim.units.all(func(u):return sim.is_structure(u)), "No delayed cargo after debug reset")
