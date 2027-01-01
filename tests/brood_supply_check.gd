extends SceneTree
## 弹仓、装填决策、出手序列、阵亡爆炸与转化兵技能。
const Sim = preload("res://scripts/battle_sim.gd")
const MOTHER := "assimilator_mother"
const RAT := "assimilator_bomb_rat"
const HEAVY := "expedition_demolisher"
const LIGHT := "expedition_assault"
const CENTER := Vector2(74,36)
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Brood: ",label)

func _initialize() -> void:
	_hatching()
	_release(0, 0, CENTER)
	_release(1, 3, CENTER)
	_release(0, 8, Vector2.ZERO)
	_loading()
	_alert()
	_fuse()
	_death_blast()
	_chain(false)
	_chain(true)
	_converted()
	if not failures:print("PASS brood, loading, guard, self-destruct, death blasts and converted units")
	quit(int(failures != 0))

func _ctx(sim,unit: Dictionary) -> Dictionary:
	return {"sim":sim,"unit":unit,"dt":1.0/sim.rules.tick_rate,"moves":{},"combat_detour_goals":{},
		"target":{},"weapon":sim._weapon_stats(unit),"hits":{},"base_hits":[0.0,0.0],"pending_slows":{},
		"motion_margin":0.0,"armed":true,"can_act":true,"handled":false,"self_costs":{}}

func _hatching() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var mother: Dictionary = sim.spawn_unit(0,MOTHER,CENTER)
	sim._build_buckets()
	var bay = sim.brood_carriers[mother.id]
	var ctx := _ctx(sim,mother)
	var period := int(10 * sim.rules.tick_rate)
	check(mother.brood_ammo == 4 and mother.hp == 560 and sim._march_speed(mother) == 1.5,"Initial stock")
	check(sim.units.size() == 2 and sim.units[1].kind == "assimilator_coroner","Free escort")
	for i in period - 1:bay.on_frame(ctx)
	check(bay.state.brood_ammo == 4,"No early hatch")
	bay.on_frame(ctx)
	check(bay.state.brood_ammo == 5,"One per ten seconds")
	for i in period * 4:bay.on_frame(ctx)
	check(bay.state.brood_ammo == 8 and bay.state.brood_progress_ticks == 0,"No stored time at capacity")
	check(bay.consume(sim) and mother.brood_ammo == 7,"Shot opens a slot")
	for i in period:bay.on_frame(ctx)
	bay.publish()
	check(mother.brood_ammo == 8,"Production resumes")
	var trail = sim.skill_system.get_component(mother,"sludge_trail")
	for x in range(-3,4):
		for y in range(-3,4):sim.place_sludge(0,CENTER+Vector2(x,y))
	trail.on_frame(ctx)
	check(is_equal_approx(sim._march_speed(mother),1.65),"No double sludge bonus")
	sim.sludge.clear()
	sim.skill_system.death({"sim":sim,"dead":mother})
	check(sim.skill_areas.is_empty(),"The stockpile does not explode")
	var edge := CENTER + Vector2(3.1,0.)
	check(sim.sludge.contains(0,edge) and not sim.sludge.contains(0,CENTER+Vector2(3.6,0.)),"Mother death pool")
	check(not sim.sludge.contains(1,edge),"Only the mother’s team owns the sludge")
	var end_tick: int = sim.tick+30*sim.rules.tick_rate
	for tick in range(sim.tick+1,end_tick):sim.sludge.expire(tick)
	check(sim.sludge.contains(0,edge),"Death pool persists beyond normal trail")
	sim.sludge.expire(end_tick)
	check(sim.sludge.pixels.is_empty(),"Death pool expires after 30 seconds")

func _release(team: int, stock: int, point: Vector2) -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	sim.tick = 17
	var mother: Dictionary = sim.spawn_unit(team,MOTHER,sim.clamp_to_field(point))
	var bay = sim.brood_carriers[mother.id]
	var factory = sim.assimilation.factories[mother.id]
	factory.accept(sim,{"id":100,"kind":LIGHT})
	factory.accept(sim,{"id":101,"kind":HEAVY})
	bay.state.brood_ammo = stock
	bay.state.brood_progress_ticks = int(10 * sim.rules.tick_rate) - 1
	# 同一步抵达的外部爆鼠还未入仓。母体阵亡后它仍在地面，不能多掉一只。
	var outside: Dictionary = sim.spawn_unit(team,RAT,mother.pos + Vector2.RIGHT*1.91)
	sim._build_buckets()
	if stock < 8:
		for i in ceili(0.3 * sim.rules.tick_rate):
			sim.skill_system.before_target(_ctx(sim,outside))
		check(bay.pending.has(outside.id),"Loading pending before death")
	sim.events.clear()
	mother.hp = 0
	sim.skill_system.death({"sim":sim,"dead":mother})
	sim.units.erase(mother)
	bay.settle_loads(sim)
	sim.skill_system.prune(sim,sim.units)
	sim._prune_unit_instances()
	sim.assimilation.settle(sim)
	sim.skill_system.end_frame(sim.units)
	var rats: Array = sim.units.filter(func(u):return u.kind == RAT and u.id != outside.id)
	check(rats.size() == stock and sim.units.has(outside) and mother.brood_ammo == 0,"Only stocked rats leave the mother")
	check(sim.assimilation.factories.is_empty() and sim.assimilation.corpses.is_empty() and
		mother.conversion_queue.is_empty(),"No unfinished or waiting corpses survive")
	check(sim.events.size() == stock and sim.events.all(func(e):return e.type == "brood_released" and e.id == mother.id),
		"One release event per rat and no corpse effects")
	check(sim.skill_areas.is_empty() and sim.self_destruct.is_empty(),"No immediate detonation")
	for rat in rats:
		check(rat.team == team and rat.force_id == "assimilator" and rat.hp == sim.catalog[RAT].hp and
			not rat.has("expires_tick") and not rat.get("summoned",false),"Independent ground rat")
		check(sim.clamp_to_field(rat.pos) == rat.pos and rat.pos.distance_to(mother.pos) <= 2.1,"Local drop inside field")
		for other in rats + [outside]:
			if rat.id == other.id:continue
			check(rat.pos.distance_to(other.pos) >= sim.body_radius(rat)+sim.body_radius(other),"Separate drop points")
		check(not sim.skill_system.before_target(_ctx(sim,rat)) and rat.rat_phase == "roll","No mother, roll independently")
	if stock == 3 and not rats.is_empty():
		var backup: Dictionary = sim.spawn_unit(team,MOTHER,CENTER+Vector2(6,0))
		check(sim.skill_system.before_target(_ctx(sim,rats[0])) and rats[0].brood_id == backup.id and
			rats[0].rat_phase == "approach","Released rat can supply another mother")

func _loading() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var mother: Dictionary = sim.spawn_unit(1,MOTHER,CENTER)
	var first: Dictionary = sim.spawn_unit(1,RAT,CENTER+Vector2(1.91,0))
	var second: Dictionary = sim.spawn_unit(1,RAT,CENTER-Vector2(1.91,0))
	var other: Dictionary = sim.spawn_unit(0,RAT,CENTER+Vector2(5,0))
	var bay = sim.brood_carriers[mother.id]
	bay.state.brood_ammo = 7
	sim._build_buckets()
	var load := _ctx(sim,first)
	var wait := _ctx(sim,second)
	check(not sim.skill_system.before_target(_ctx(sim,other)),"Enemy mother cannot recruit rat")
	for i in ceili(0.3 * sim.rules.tick_rate):
		sim.skill_system.before_target(load)
		sim.skill_system.before_target(wait)
		check(second.rat_phase == "standby" and bay.reservations.size() == 1,"Single reservation")
		check(sim.units.has(first),"No early removal")
		bay.settle_loads(sim)
	check(not sim.units.has(first) and sim.units.has(second) and bay.state.brood_ammo == 8,"Load exactly one after 0.3 seconds")
	check(sim.kills == [0,0] and sim.losses == [0,0] and not sim.by_id.has(first.id),"Loading gives no kills")
	check(sim.skill_areas.is_empty(),"Loading does not detonate a rat")
	check(bay.consume(sim),"Can spend loaded ammo")
	for i in ceili(0.3 * sim.rules.tick_rate):sim.skill_system.before_target(wait)
	second.hp = 0
	bay.settle_loads(sim)
	check(bay.state.brood_ammo == 7,"Death during transfer prevents loading")
	sim.units.erase(second)
	sim.skill_system.prune(sim,sim.units)
	check(bay.reservations.is_empty(),"Death releases the slot")
	sim.debug_clear_units()
	check(sim.brood_carriers.is_empty() and sim.units.is_empty(),"Debug clear skips stock release")

func _alert() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var mother: Dictionary = sim.spawn_unit(0,MOTHER,CENTER)
	var rat: Dictionary = sim.spawn_unit(0,RAT,CENTER+Vector2(-3,0))
	var bay = sim.brood_carriers[mother.id]
	var load := _ctx(sim,rat)
	sim.spawn_unit(1,"expedition_transport",CENTER)
	var enemy: Dictionary = sim.spawn_unit(1,LIGHT,CENTER+Vector2(4.9,0))
	enemy.cloaked = true
	sim._build_buckets()
	var ctx := _ctx(sim,mother)
	bay.on_frame(ctx)
	check(sim.skill_system.before_target(load) and rat.rat_phase == "approach" and load.moves.has(rat.id),"Ignore cloaked or air enemies")
	enemy.cloaked = false
	bay.on_frame(ctx)
	check(not sim.skill_system.before_target(load) and rat.rat_phase == "guard" and bay.reservations.is_empty(),"Visible threat stops loading")
	check(sim.skill_system.select_target(sim,rat,{}).get("id") == enemy.id,"Defend nearest ground threat")
	enemy.pos = CENTER + Vector2(6.9,0)
	sim._build_buckets()
	bay.on_frame(ctx)
	check(bay.state.brood_alert,"Remain on alert until seven")
	enemy.pos = CENTER + Vector2(7.1,0)
	sim._build_buckets()
	bay.on_frame(ctx)
	sim.tick += int(sim.rules.tick_rate)-1
	bay.on_frame(ctx)
	check(bay.state.brood_alert,"Not safe yet")
	sim.tick += 1
	bay.on_frame(ctx)
	check(sim.skill_system.before_target(load) and rat.rat_phase == "approach","One second clear to return")

func _fuse() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var rat: Dictionary = sim.spawn_unit(0,RAT,CENTER)
	var first: Dictionary = sim.spawn_unit(1,LIGHT,CENTER+Vector2(0.7,0))
	var heavy: Dictionary = sim.spawn_unit(1,HEAVY,CENTER-Vector2(1.19,0))
	sim.spawn_unit(1,LIGHT,CENTER+Vector2(0,1.02))
	sim.spawn_unit(0,LIGHT,CENTER)
	sim.spawn_unit(1,"expedition_transport",CENTER)
	sim._build_buckets()
	check(sim.catalog[RAT].cost == 240 and sim.catalog[RAT].spawn_count == 3 and rat.hp == 28,"Rat pack")
	check(sim._march_speed(rat) == 4.5,"Roll on dry ground")
	sim.place_sludge(0,CENTER)
	check(is_equal_approx(sim._march_speed(rat),5.4),"Roll on mud")
	var ctx := _ctx(sim,rat)
	ctx.target = sim._target(rat)
	check(ctx.target.get("id") == first.id,"Touching target first")
	ctx.goal = first.pos
	sim.tick = 1
	sim._tick_attack_clock(rat,ctx.dt)
	check(sim.unit_model(rat).ready_to_fire(ctx.weapon,first.id,true),"Can start self-destruct")
	Sim.AttackSequences.launch(ctx,rat)
	sim.skill_system.after_action(ctx)
	Sim.AttackSequences.advance(sim,ctx)
	check(rat.rat_phase == "fuse" and ctx.hits.is_empty(),"Fuse starts on contact")
	sim.spawn_unit(0,MOTHER,CENTER+Vector2(10,0))
	check(not sim.skill_system.before_target(ctx),"New mother cannot cancel fuse")
	for t in range(2,ceili(0.15/ctx.dt)+1):
		sim.tick = t
		Sim.AttackSequences.advance(sim,ctx)
	check(sim.self_destruct.has(rat.id) and sim.attack_sequences.is_empty(),"Detonate once")
	check(ctx.hits.size() == 2 and ctx.hits.get(first.id) == [43.0] and ctx.hits.get(heavy.id) == [35.0],"0.6 radius and no heavy bonus")
	sim.skill_system.death({"sim":sim,"dead":rat})
	check(sim.skill_areas.is_empty() and sim.self_destruct.size() == 1,"Self-destruct must not hit twice")

func _death_blast() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var rat: Dictionary = sim.spawn_unit(1,RAT,CENTER)
	var light: Dictionary = sim.spawn_unit(0,LIGHT,CENTER+Vector2(0.99,0))
	var heavy: Dictionary = sim.spawn_unit(0,HEAVY,CENTER-Vector2(1.19,0))
	sim.spawn_unit(0,LIGHT,CENTER+Vector2(0,1.01))
	sim.spawn_unit(0,"expedition_transport",CENTER)
	sim.spawn_unit(1,LIGHT,CENTER)
	sim._build_buckets()
	rat.hp = 0
	sim.skill_system.death({"sim":sim,"dead":rat})
	check(sim.skill_areas.size() == 1 and sim.skill_areas[0].pos == CENTER,"One blast at the death position")
	var hits := {}
	sim.tick += 1
	Sim.AreaService.advance(sim,1./sim.rules.tick_rate,{},hits,[0.,0.])
	check(hits.size() == 2 and hits.get(light.id) == [43.] and hits.get(heavy.id) == [35.],
		"Enemy ground bodies touching the blast, light bonus only")
	check(sim.skill_areas.is_empty(),"No lingering blast")

func _chain(simultaneous: bool) -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var rat: Dictionary = sim.spawn_unit(0,RAT,CENTER)
	var enemy: Dictionary = sim.spawn_unit(1,RAT,CENTER+Vector2(.59,0))
	var ally: Dictionary = sim.spawn_unit(0,LIGHT,CENTER+Vector2(1.36,0))
	# 眩晕时由范围伤害触发连锁。否则这只爆鼠正好在受致命伤的同一步主动引爆。
	if not simultaneous:enemy.stun_until_tick = 10
	ally.stun_until_tick = 10
	sim.step()
	check(rat.rat_phase == "fuse","Contact before being killed")
	rat.hp = 0.
	sim.step()
	check(sim.skill_areas.size() == 1 and ally.hp == sim.catalog[LIGHT].hp,"Shot during fuse")
	sim.step()
	check(enemy.hp <= 0 and sim.self_destruct.has(enemy.id) == simultaneous,"Enemy rat detonated")
	check(sim.skill_areas.size() == (0 if simultaneous else 1),"Chain reaction only when not self-destructing")
	sim.step()
	check(ally.hp == sim.catalog[LIGHT].hp-43+sim.catalog[LIGHT].armor and sim.skill_areas.is_empty(),
		"Second explosion hits nearby enemy once after armor")

func _converted() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	sim.tick = 100
	var rifle: Dictionary = sim.spawn_unit(0,"assimilator_assault",CENTER)
	var gunner: Dictionary = sim.spawn_unit(0,"assimilator_demolisher",CENTER)
	var flyer: Dictionary = sim.spawn_unit(0,"assimilator_coroner",CENTER)
	var enemy: Dictionary = sim.spawn_unit(1,"expedition_transport",CENTER+Vector2(4,0))
	var heavy: Dictionary = sim.spawn_unit(1,HEAVY,CENTER+Vector2(-5.9,0))
	sim.spawn_unit(1,LIGHT,CENTER+Vector2.RIGHT)
	enemy.locked_target_id = flyer.id
	sim._build_buckets()
	check(rifle.hp == 35 and gunner.hp == 80,"Converted HP")
	for pair in [[rifle,LIGHT],[gunner,HEAVY]]:
		var soldier: Dictionary = pair[0]
		var stats: Dictionary = sim.catalog[soldier.kind]
		var original: Dictionary = sim.catalog[pair[1]]
		for key in ["damage","range","bonus","target_layers","interval","attack_duration"]:
			check(stats[key] == original[key],"Retained weapon " + key)
		check(soldier.expires_tick == 100 + 30 * sim.rules.tick_rate,"Lifetime starts at spawn")
		check(stats.armor == original.armor - 1,"Weaker armor")
		check(sim._march_speed(soldier) == 0.5,"Slow on dry ground")
	check(sim._target(rifle).id == enemy.id and sim._target(gunner).id == heavy.id,"Protect air and focus heavy")
	sim.place_sludge(1,CENTER)
	check(sim._march_speed(rifle) == 0.5 and sim._march_speed(gunner) == 0.5,"Enemy sludge grants no speed")
	sim.place_sludge(0,CENTER)
	for soldier in [rifle,gunner]:
		check(is_equal_approx(sim._march_speed(soldier),2.16),"Restore full speed on friendly sludge")
		soldier.pos = CENTER + Vector2.UP
		check(sim._march_speed(soldier) == 0.5,"Slow immediately after leaving sludge")
		soldier.pos = CENTER
	var ctx := _ctx(sim,gunner)
	ctx.weapon_engaged = true
	sim.skill_system.before_action(ctx)
	check(ctx.self_costs.get(gunner.id) == 20 and sim.skill_system.attack_rate(sim,gunner) == 1.5,"Overload preserved")
	check(is_equal_approx(sim._march_speed(gunner),3.24),"Overload on friendly sludge")
	sim.melt_sludge(CENTER,1)
	check(sim._march_speed(rifle) == 0.5 and sim._march_speed(gunner) == 0.75,"Melt preserves only overload")
	sim.skill_system.hit(sim,gunner,heavy,ctx.hits,ctx.pending_slows,ctx.weapon)
	check(ctx.pending_slows.has(heavy.id),"Concussive slow preserved")
