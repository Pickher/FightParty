## 范围技能候选索引与优化前全扫描的逐字段对照；不实例化画面、不写存档。
## godot --headless --path . --script res://tests/test_area_queries.gd
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
const Area = preload("res://scripts/skills/services/area_service.gd")
var checks := 0
var failures := 0

# 独立保留旧遍历顺序与结算逻辑，避免对照也走新候选查询。
class FullScanArea:
	extends RefCounted
	const Slow = preload("res://scripts/skills/services/slow_service.gd")
	const Status = preload("res://scripts/skills/services/status_service.gd")
	static func eligible(sim, stats: Dictionary, config: Dictionary, victim: Dictionary) -> bool:
		return config.get("target_layers",stats.get("target_layers",["ground"])).has(sim.catalog[victim.kind].get("layer","ground")) and (bool(config.get("attacks_structures",false)) or not sim.is_structure(victim))
	static func launch(sim, source: Dictionary, location: Vector2, config: Dictionary) -> void:
		var delay_ticks := maxi(1,ceili(float(config.get("delay",0))*float(sim.rules.tick_rate)))
		var area := {"source_id":source.id,"team":source.team,"kind":source.kind,"origin":source.pos,"pos":location,"born":sim.tick,"ready_tick":sim.tick+delay_ticks,"config":config.duplicate(true),"rooted":{},"pulse":0}
		sim.skill_areas.append(area)
		sim.events.append({"type":"area_cast","from":source.pos,"to":location,"team":source.team,"kind":source.kind,"radius":config.radius})
	static func advance(sim, dt: float, moves: Dictionary, hits: Dictionary, base_hits: Array) -> void:
		var active: Array = []
		var periodic: Dictionary = {}
		for area in sim.skill_areas:
			if sim.tick<int(area.ready_tick):
				active.append(area)
				continue
			var config: Dictionary = area.config
			var duration: float = float(config.get("duration",0))
			var ticks_total := 1 if bool(config.get("dot_on_impact",false)) else maxi(1,ceili(duration*float(sim.rules.tick_rate)))
			var amount: float = float(config.get("damage",0))/ticks_total
			var stats: Dictionary = sim.catalog[area.kind]
			var radius := float(config.radius)
			var intersect_body := bool(config.get("intersect_body",false))
			# 先决定全部单位位置，再在本步末尾按实际位置判定法术范围。
			for victim in sim.units:
				if victim.hp<=0 or not eligible(sim,stats,config,victim):continue
				if victim.team==area.team and not bool(config.get("friendly_fire",false)):continue
				if bool(config.get("immune_same_kind",false)) and victim.kind==area.kind:continue
				var position: Vector2 = moves.get(victim.id,victim.pos)
				var reach: float = radius + (float(sim.body_radius(victim)) if intersect_body else 0.0)
				if position.distance_squared_to(area.pos)>reach*reach:continue
				if config.get("effect", "") == "emp":
					if sim.tick < int(victim.get("invulnerable_until_tick", 0)):
						continue
					sim.queue_shield_damage(hits, victim, float(config.shield_damage), int(area.team))
					sim.unit_model(victim).energy -= float(config.energy_drain)
					sim.reveal_unit(victim, float(config.reveal_seconds))
					continue
				if not area.rooted.has(victim.id):
					Status.queue_root(sim,victim,float(config.get("root_seconds",0)))
					area.rooted[victim.id]=true
				if bool(config.get("dot_on_impact",false)):
					Status.queue_dot(sim,victim,{"per_second":sim.raw_damage(config,victim.kind)/maxf(duration,dt),"duration":duration,"max_stacks":1},{"team":area.team,"kind":area.kind})
					if not sim.is_structure(victim):
						Slow.queue_hit(sim,victim,{"speed_multiplier":float(config.get("slow_multiplier",1)),"duration":duration},sim.skill_system.incoming_slows)
				elif duration>0:
					# 同类持续区域不叠加，避免多个风暴在同一步重复扣血。
					var key := "%s:%d:%d" % [str(config.get("effect",area.kind)),int(area.team),int(victim.id)]
					var raw: float = sim.raw_damage(config,victim.kind) / ticks_total
					if not periodic.has(key) or raw > float(periodic[key].amount):
						periodic[key]={"amount":raw,"victim":victim,"team":area.team,"config":config}
				else:
					var raw: float = float(config.structure_damage) if sim.is_structure(victim) and config.has("structure_damage") else sim.raw_damage(config,victim.kind)
					if sim.is_structure(victim) and bool(config.get("structure_ignore_armor",false)):
						sim.queue_hit(hits,victim,raw,false,true)
					elif config.has("damage_type"):
						sim.queue_weapon_hit(hits,victim,config,raw)
					else:
						sim.queue_hit(hits,victim,raw,false,bool(config.get("ignore_armor",true)),float(config.get("shield_bonus",0)))
					sim.damage_done[int(area.team)]+=raw
			if bool(config.get("attacks_base",false)):
				for team in range(2):
					if team==int(area.team) and not bool(config.get("friendly_fire",false)):continue
					if sim.base_pos(team).distance_to(area.pos)<=float(config.radius)+float(sim.rules.layout.base_radius):base_hits[team]+=float(config.get("structure_damage",amount))
			area.pulse=int(area.pulse)+1
			if int(area.pulse)<ticks_total:active.append(area)
			else:sim.events.append({"type":"area_impact","from":area.pos,"to":area.pos,"team":area.team,"kind":area.kind,"radius":config.radius})
		for value in periodic.values():
			if value.config.has("damage_type"):
				sim.queue_weapon_hit(hits,value.victim,value.config,float(value.amount))
			else:
				sim.queue_hit(hits,value.victim,float(value.amount),false,bool(value.config.get("ignore_armor",true)))
			sim.damage_done[int(value.team)]+=float(value.amount)
		sim.skill_areas=active

func check(ok: bool, message: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL: "+message)

func _scene(count: int):
	var sim=Sim.new(42,{"structures":false,"first_wave_seconds":1000000.0})
	var kinds := ["rifle","marauder","ghost","immortal","viking","medic","high_templar","sentry"]
	for i in range(count):
		var kind: String = kinds[i%kinds.size()]
		var team := i%2
		var point := Vector2(86+((i*17)%23)*1.1,48+((i*11)%19)*1.3)
		match i:
			0:kind="high_templar";team=0;point=Vector2(100,60)
			1:kind="rifle";team=1;point=Vector2(104,60)
			2:kind="marauder";team=1;point=Vector2(104.5,60)
			3:kind="ghost";team=1;point=Vector2(100,60)
			4:kind="immortal";team=1;point=Vector2(180,100)
			5:kind="rifle";team=1;point=Vector2(100,60)
			6:kind="treasury";team=1;point=Vector2(101,60)
			7:kind="viking";team=1;point=Vector2(100,61)
		var unit: Dictionary=sim.spawn_unit(team,kind,point)
		if i==8:unit.hp=0.0
		if i==3:unit.invulnerable_until_tick=21
	# 身体边缘相交用一个明确的半径，结果不依赖后续平衡配置。
	sim.definitions.marauder.collision_radius=0.75
	return sim

func _config(overrides: Dictionary = {}) -> Dictionary:
	var config := {"radius":4.0,"damage":24.0,"target_layers":["ground"],"effect":"test_blast"}
	config.merge(overrides,true)
	return config

func _spec(config: Dictionary, point := Vector2(100,60), team := 0, kind := "high_templar") -> Dictionary:
	return {"config":config,"pos":point,"team":team,"kind":kind}

func _state(sim, hits: Dictionary, base_hits: Array) -> Dictionary:
	return {"units":sim.units,"hits":hits,"base_hits":base_hits,"areas":sim.skill_areas,
		"events":sim.events,"pending_effects":sim.pending_effects,
		"slows":sim.skill_system.incoming_slows,"damage":sim.damage_done}

func run_case(name: String, specs: Array, count := 72, reverse_units := false) -> Dictionary:
	var current=_scene(count)
	var reference=_scene(count)
	if reverse_units:
		current.units.reverse()
		reference.units.reverse()
	for spec in specs:
		var source := {"id":1,"team":spec.team,"kind":spec.kind,"pos":Vector2(90,59)}
		Area.launch(current,source,spec.pos,spec.config)
		FullScanArea.launch(reference,source,spec.pos,spec.config)
	current.tick=20
	reference.tick=20
	# 跨桶移动和远距离闪现都必须使用 moves，不能只扩展原来的桶。
	var moves := {5:Vector2(99,60),6:Vector2(185,105),11:Vector2(-0.5,-4),12:Vector2(0,0)}
	var hits: Dictionary = {}
	var expected_hits: Dictionary = {}
	var base_hits: Array = [0.0,0.0]
	var expected_base_hits: Array = [0.0,0.0]
	Area.advance(current,0.05,moves,hits,base_hits)
	FullScanArea.advance(reference,0.05,moves,expected_hits,expected_base_hits)
	# bytes 比较也保留 Dictionary 插入顺序，能检测候选遍历顺序漂移。
	check(var_to_bytes(_state(current,hits,base_hits))==var_to_bytes(_state(reference,expected_hits,expected_base_hits)),name+": complete state/event/hit order equals full scan")
	return {"sim":current,"hits":hits,"bases":base_hits}

func _initialize() -> void:
	var direct: Dictionary=run_case("moved positions and exact radius",[_spec(_config()),_spec(_config({"radius":1.0}),Vector2(-0.5,-4))])
	check(direct.hits.has(2),"center-distance boundary is included")
	check(not direct.hits.has(3),"body outside center-only radius is excluded")
	check(direct.hits.has(5) and not direct.hits.has(6),"teleport into/out of area uses step-end moves")
	check(not direct.hits.has(7) and not direct.hits.has(8),"default target filters exclude buildings and air")
	var body: Dictionary=run_case("body intersection",[_spec(_config({"intersect_body":true})),_spec(_config(),Vector2(60,60))])
	check(body.hits.has(3),"large body intersecting edge is included by broad and exact phases")
	run_case("friendly fire, immunity and all layers",[_spec(_config({"friendly_fire":true,"immune_same_kind":true,"attacks_structures":true,"target_layers":["ground","air"]})),_spec(_config({"friendly_fire":true}),Vector2(100,60),1)])
	run_case("dot and root queues",[_spec(_config({"dot_on_impact":true,"duration":2.0,"root_seconds":0.4,"slow_multiplier":0.5,"friendly_fire":true})),_spec(_config({"root_seconds":0.3}),Vector2(101,60))])
	var pulses: Dictionary=run_case("overlapping periodic damage",[_spec(_config({"duration":1.0,"damage":20.0,"effect":"storm"})),_spec(_config({"duration":1.0,"damage":40.0,"effect":"storm"})),_spec(_config({"duration":1.0,"damage":30.0,"effect":"other"}))])
	check(pulses.hits[2].size()==2,"same-effect areas coalesce, different effects remain separate")
	var emp := _config({"effect":"emp","shield_damage":100.0,"energy_drain":25.0,"reveal_seconds":2.0,"intersect_body":true,"target_layers":["ground","air"],"attacks_structures":true})
	var emp_result: Dictionary=run_case("EMP and invulnerability",[_spec(emp),_spec(emp,Vector2(101,60))])
	check(not emp_result.hits.has(4),"invulnerable ghost is not affected by EMP")
	check(emp_result.sim.units[4].has("revealed_until_tick"),"EMP reveals a teleported shielded target")
	run_case("base damage and structure override",[_spec(_config({"attacks_base":true,"friendly_fire":true,"structure_damage":35.0,"attacks_structures":true,"structure_ignore_armor":true}),Vector2(26.5,59)),_spec(_config({"attacks_structures":true,"damage_type":"true"}))])
	run_case("negative cells and zero radius",[_spec(_config({"radius":0.0,"friendly_fire":true}),Vector2(0,0)),_spec(_config({"radius":0.5,"friendly_fire":true}),Vector2(-0.5,-4))])
	run_case("pending only",[_spec(_config({"delay":100.0})),_spec(_config({"delay":100.0}),Vector2(98,59))])
	run_case("one active area fallback",[_spec(_config()),_spec(_config({"delay":100.0}))])
	run_case("small population fallback",[_spec(_config()),_spec(_config({"friendly_fire":true}))],16)
	run_case("whole-map fallback",[_spec(_config({"radius":1000.0,"friendly_fire":true,"attacks_structures":true})),_spec(_config())])
	run_case("preserve non-ID unit order",[_spec(_config({"duration":1.0,"root_seconds":1.0})),_spec(emp)],72,true)
	var rng := RandomNumberGenerator.new()
	rng.seed=81357
	for i in range(12):
		var specs: Array = []
		for j in range(4):
			var config := _config({"radius":rng.randf_range(0.01,12.0),"intersect_body":j%2==0,"friendly_fire":j%3==0,"attacks_structures":j%2==1,"target_layers":["ground","air"],"root_seconds":0.2})
			specs.append(_spec(config,Vector2(rng.randf_range(85,112),rng.randf_range(48,72)),j%2))
		run_case("seeded mixed areas %d" % i,specs,72,i%2==0)
	print("Area query checks: ",checks,", failures: ",failures)
	quit(1 if failures>0 else 0)
