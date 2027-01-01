extends SceneTree
## 只驱动技能接口与逐帧牵引，不推进战斗。
const Sim = preload("res://scripts/battle_sim.gd")
const Tongue = preload("res://scripts/skills/capture_tongue.gd")
const Pull = preload("res://scripts/skills/services/zerg_support_effects.gd")
const CENTER := Vector2(74,36)
const CORONER := "assimilator_coroner"
const BEAST := "assimilator_mudbeast"
const SPRAYER := "assimilator_sprayer"
const GUNNER := "expedition_demolisher"
const MEDIC := "expedition_medic"
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Capture tongue: ",label)

func _initialize() -> void:
	_pull_and_immunity()
	_front_and_priority()
	_exclusions()
	_interruption()
	_corpses()
	_fog()
	_sprayer()
	if failures == 0:print("PASS capture tongue range, safety, priority, pull, stun, shared immunity, corpse, fog and sprayer coordination")
	quit(int(failures != 0))

func _cast(sim, caster: Dictionary) -> bool:
	sim._build_buckets()
	sim.skill_system.before_target({"sim":sim,"unit":caster,"dt":1.0/sim.rules.tick_rate,"moves":{}})
	return caster.tongue_busy

func _pull_and_immunity() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var caster: Dictionary = sim.spawn_unit(0,CORONER,CENTER)
	var other: Dictionary = sim.spawn_unit(0,CORONER,CENTER+Vector2.RIGHT)
	var front: Dictionary = sim.spawn_unit(0,BEAST,CENTER+Vector2(2,0))
	var target: Dictionary = sim.spawn_unit(1,GUNNER,CENTER+Vector2(9,0))
	check(_cast(sim,caster) and caster.energy == 75 and caster.tongue_phase == "cast","Heavy armor at exact range")
	if not caster.tongue_busy:return
	check(caster.tongue_hit_tick == 8 and caster.tongue_ready_tick == 160,"Flight and cooldown")
	check(not _cast(sim,other) and other.energy == 150,"Exclusive reservation during flight")
	var point: Vector2 = caster.tongue_land
	check(point.x > front.pos.x and front.pos.distance_to(point) <= sim.attack_reach(front,target,sim._weapon_stats(front)),
		"Landing in front of beast within its reach")
	target.locked_target_id = front.id
	target.attack_target_id = front.id
	sim.tick = caster.tongue_hit_tick - 1
	Tongue.advance(sim)
	check(not sim.is_stunned(target) and target.locked_target_id == front.id,"No stun before hit")
	sim.tick += 1
	Tongue.advance(sim)
	check(sim.is_stunned(target) and target.locked_target_id == 0 and target.attack_target_id == 0,"Hit interrupts attack")
	check(target.stun_until_tick == 48 and target.tongue_immune_until_tick == 208 and caster.tongue_phase == "pull",
		"Two seconds stun and ten seconds protection counted from hit")
	for i in 12:
		var moves := {}
		Pull.resolve_pulls(sim,moves)
		target.pos = moves.get(target.id,target.pos)
		sim.tick += 1
		Tongue.advance(sim)
	check(target.pos.is_equal_approx(point) and sim.support_fields.is_empty() and not caster.tongue_busy,"Completed pull")
	sim.tick = 47
	check(sim.is_interfered(target),"Stunned after landing")
	sim.tick += 1
	check(not sim.is_interfered(target),"Pull included in stun time")
	target.pos = CENTER+Vector2(9,0)
	sim.tick = 207
	check(not _cast(sim,other),"Protection against all coroners")
	sim.tick += 1
	check(_cast(sim,other),"Protection expires on boundary")

func _front_and_priority() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var caster: Dictionary = sim.spawn_unit(1,CORONER,CENTER)
	sim.spawn_unit(1,BEAST,CENTER-Vector2(2,0))
	var ambush: Dictionary = sim.spawn_unit(1,"assimilator_mudtongue",CENTER-Vector2(3,0))
	sim.place_sludge(1,ambush.pos)
	sim.spawn_unit(0,GUNNER,CENTER-Vector2(6,0))
	var medic: Dictionary = sim.spawn_unit(0,MEDIC,CENTER-Vector2(8,0))
	check(_cast(sim,caster) and caster.tongue_target_id == medic.id and caster.tongue_land == ambush.pos,
		"Prefer healer and hidden frontline ambush, mirrored side")
	sim = Sim.new(42, {"frontier":true,"structures":false})
	caster = sim.spawn_unit(0,CORONER,CENTER)
	sim.spawn_unit(1,GUNNER,CENTER+Vector2(8,0))
	check(not _cast(sim,caster),"No landing without cover")
	sim.spawn_unit(0,BEAST,CENTER+Vector2(2,0))
	sim.spawn_unit(0,"assimilator_mother",CENTER-Vector2(1,0))
	check(not _cast(sim,caster),"Do not expose mother to target fire")

func _exclusions() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var caster: Dictionary = sim.spawn_unit(0,CORONER,CENTER)
	sim.spawn_unit(0,"assimilator_assault",CENTER+Vector2(2,0))
	sim.catalog.structure_probe = {"unit_type":"structure","hp":200,"cost":999}
	for kind in ["expedition_assault","assimilator_bomb_rat","expedition_star","structure_probe"]:
		sim.spawn_unit(1,kind,CENTER+Vector2(7,0))
	var medic: Dictionary = sim.spawn_unit(1,MEDIC,CENTER+Vector2(9.01,0))
	check(not _cast(sim,caster),"Skip cheap, suicidal, massive, structures and out of range")
	medic.pos = CENTER+Vector2(8,0)
	medic.cloaked = true
	check(not _cast(sim,caster) and caster.energy == 150,"Skip concealed targets")
	medic.cloaked = false
	caster.energy = 74
	check(not _cast(sim,caster),"Must pay full cost")

func _interruption() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var caster: Dictionary = sim.spawn_unit(0,CORONER,CENTER)
	var other: Dictionary = sim.spawn_unit(0,CORONER,CENTER+Vector2.RIGHT)
	sim.spawn_unit(0,BEAST,CENTER+Vector2(2,0))
	var target: Dictionary = sim.spawn_unit(1,GUNNER,CENTER+Vector2(8,0))
	check(_cast(sim,caster),"Begin cast")
	sim.skill_system.interrupt(sim,caster)
	check(not caster.tongue_busy and not target.has("tongue_reserved_by") and not _cast(sim,caster),"Release on interruption, keep cooldown")
	check(_cast(sim,other),"Retargetable until first hit")
	target.hp = 0
	sim.tick = other.tongue_hit_tick
	Tongue.advance(sim)
	check(not other.tongue_busy and not target.has("tongue_immune_until_tick") and sim.support_fields.is_empty(),"No pull on dead target")

func _corpses() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var caster: Dictionary = sim.spawn_unit(0,CORONER,CENTER)
	sim.spawn_unit(0,BEAST,CENTER+Vector2(2,0))
	sim.spawn_unit(1,GUNNER,CENTER+Vector2(8,0))
	var carrier = sim.assimilation.carriers[caster.id]
	var body := {"id":100,"kind":GUNNER,"pos":CENTER+Vector2(10,0),"on_sludge":false}
	sim.assimilation.corpses[body.id] = body
	carrier.reserve(body,0)
	check(not _cast(sim,caster) and body.carrier_id == caster.id,"Urgent dry body keeps reservation")
	body.on_sludge = true
	carrier.state.carry_phase = "hook"
	check(not _cast(sim,caster),"Corpse in flight blocks second tongue")
	carrier.state.carry_phase = "return"
	carrier.state.carrying_corpse = true
	check(not _cast(sim,caster),"Loaded carrier never abandons body")
	carrier.state.carry_phase = "retrieve"
	carrier.state.carrying_corpse = false
	check(_cast(sim,caster) and body.carrier_id == 0 and caster.corpse_id == 0,"Live capture releases nonurgent mud reservation")

func _fog() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var caster: Dictionary = sim.spawn_unit(0,CORONER,CENTER)
	var fog = sim.skill_system.get_component(caster,"defensive_fog")
	check(fog.try_cast(sim),"Fog ready")
	sim.spawn_unit(1,CORONER,CENTER+Vector2(7,0))
	sim.spawn_unit(1,"expedition_transport",CENTER+Vector2(8,0))
	sim.catalog.scout_air = {"layer":"air","tags":["biological"],"cost":50,"hp":20}
	sim.spawn_unit(1,"scout_air",CENTER+Vector2(6,0))
	check(not _cast(sim,caster),"Fog alone does not lure immune, mechanical or expendable flyers")
	sim.catalog.bio_air = {"layer":"air","tags":["biological"],"cost":300,"hp":120}
	var flyer: Dictionary = sim.spawn_unit(1,"bio_air",CENTER+Vector2(8,0))
	sim.tick = 95
	check(not _cast(sim,caster),"Ignore fog expiring before arrival")
	sim.tick = 0
	sim.spawn_unit(0,BEAST,CENTER+Vector2(2,0))
	sim.spawn_unit(1,MEDIC,CENTER+Vector2(7,0))
	check(_cast(sim,caster) and caster.tongue_target_id == flyer.id and caster.tongue_land == CENTER and caster.energy == 65,
		"Prefer biological aircraft into persistent allied fog")
	var other: Dictionary = sim.spawn_unit(0,CORONER,CENTER+Vector2(2,1))
	var second: Dictionary = sim.spawn_unit(1,"bio_air",CENTER+Vector2(9,1))
	check(_cast(sim,other) and other.tongue_target_id == second.id and other.tongue_land == CENTER,
		"Another coroner can make use of the same friendly cloud")
	sim = Sim.new(42, {"frontier":true,"structures":false})
	caster = sim.spawn_unit(0,CORONER,CENTER)
	sim.spawn_unit(0,"assimilator_assault",CENTER+Vector2(2,0))
	var transport: Dictionary = sim.spawn_unit(1,"expedition_transport",CENTER+Vector2(8,0))
	check(_cast(sim,caster) and caster.tongue_target_id == transport.id,"Anti-air can cover mechanical target without fog")
	sim = Sim.new(42, {"frontier":true,"structures":false})
	caster = sim.spawn_unit(0,CORONER,CENTER)
	transport = sim.spawn_unit(1,"expedition_transport",CENTER+Vector2(8,0))
	transport.hp = 5
	sim.skill_system.get_component(caster,"defensive_fog").try_cast(sim)
	check(_cast(sim,caster) and caster.tongue_land == CENTER,"Fog can finish a damaged high-value mechanical aircraft")

func _sprayer() -> void:
	var sim = Sim.new(42, {"frontier":true,"structures":false})
	var caster: Dictionary = sim.spawn_unit(0,CORONER,CENTER)
	var jet: Dictionary = sim.spawn_unit(0,SPRAYER,CENTER+Vector2(2,3))
	var heavy: Dictionary = sim.spawn_unit(1,"gale_elite",CENTER+Vector2(8,0))
	check(not _cast(sim,caster),"Dry sprayer cannot provide air cover")
	sim.place_sludge(1,jet.pos)
	check(not _cast(sim,caster),"Enemy sludge cannot enable air cover")
	sim.place_sludge(0,jet.pos)
	jet.stun_until_tick = 1
	check(not _cast(sim,caster) and caster.energy == 150,"No pull toward a stunned sprayer")
	sim.tick = 1
	var threat: Dictionary = sim.spawn_unit(1,BEAST,jet.pos+Vector2.DOWN*1.75)
	check(not _cast(sim,caster),"Do not depend on a sprayer forced to retreat")
	threat.pos += Vector2.DOWN*10
	jet.cloud_until = 2
	jet.cloud_range_loss = 8
	check(not _cast(sim,caster),"Reduced weapon range cannot cover the landing")
	sim.tick = 2
	sim.spawn_unit(0,"assimilator_assault",CENTER+Vector2(1,0))
	check(_cast(sim,caster) and caster.tongue_target_id == heavy.id and caster.tongue_land.distance_to(jet.pos) <= 3.,
		"Heavy aircraft prefers the close jet band over a nearer rifle")

	sim = Sim.new(42, {"frontier":true,"structures":false})
	caster = sim.spawn_unit(1,CORONER,CENTER)
	jet = sim.spawn_unit(1,SPRAYER,CENTER)
	sim.place_sludge(1,jet.pos)
	var front: Dictionary = sim.spawn_unit(1,BEAST,CENTER-Vector2(2.5,0))
	sim.spawn_unit(0,"expedition_star",CENTER-Vector2(8,0))
	check(not _cast(sim,caster),"Jet cover does not make massive targets eligible")
	heavy = sim.spawn_unit(0,"expedition_transport",CENTER-Vector2(8,0))
	check(_cast(sim,caster) and caster.tongue_target_id == heavy.id and caster.tongue_land.x <= front.pos.x
		and caster.tongue_land.distance_to(jet.pos) <= 3.,"Pull to the front of a mirrored formation")

	sim = Sim.new(42, {"frontier":true,"structures":false})
	caster = sim.spawn_unit(0,CORONER,CENTER)
	jet = sim.spawn_unit(0,SPRAYER,CENTER+Vector2(1,0))
	sim.place_sludge(0,jet.pos)
	sim.spawn_unit(0,"assimilator_mother",CENTER-Vector2(1,0))
	sim.spawn_unit(1,"gale_elite",CENTER+Vector2(8,0))
	check(not _cast(sim,caster),"Close jet cover cannot expose the mother to a cruiser")
