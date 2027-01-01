extends SceneTree
## 固定位置、手动指定铺泥位置和时刻，不调用 Sim.step 或自动交战。
const Sim = preload("res://scripts/battle_sim.gd")
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")
const KIND := "assimilator_mudbeast"
const CENTER := Vector2(74, 36)
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("Mudbeast sludge: ", message)

func _initialize() -> void:
	for team in 2:
		_spread(team)
		_threshold(team)
		_trail(team)
	_death()
	_death_info()
	_melt()
	_dispatch()
	if not failures:print("PASS mudbeast sludge")
	quit(int(failures != 0))

func _spread(team: int) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var beast: Dictionary = sim.spawn_unit(team, KIND, CENTER)
	var ability = sim.skill_system.get_component(beast, "sludge_trail")
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var rear := CENTER - forward * 1.45
	var front := CENTER + forward * 1.45
	var side := CENTER + Vector2.UP * 1.45
	check(sim.sludge.contains(team,CENTER) and not sim.sludge.contains(team,front), "Starts at body center")
	check(sim._movement_speed(beast)==2.25, "Open ground")
	var rate := int(sim.rules.tick_rate)
	for i in range(1, roundi(1.2*rate)+1):
		sim.tick = i
		ability.on_frame({"sim":sim})
		sim.sludge.after_movement(sim,{})
		if i == roundi(0.4*rate):
			check(sim.sludge.contains(team,rear) and not sim.sludge.contains(team,side), "Rear first")
		if i == roundi(0.8*rate):
			check(sim.sludge.contains(team,side) and not sim.sludge.contains(team,front), "Sides before front")
	check(sim.sludge.contains(team,front) and sim.sludge.coverage(sim,team,CENTER,1.6)==1., "Full stationary circle")
	check(sim._movement_speed(beast)==4.5, "No second friendly speed boost")
	check(not sim.sludge.contains(team, CENTER + forward*1.5 + Vector2.DOWN*1.5), "Round footprint")
	var until: int = sim.tick + 15*rate
	for i in range(sim.tick+1,until):sim.sludge.expire(i)
	check(sim.sludge.contains(team,CENTER), "Refresh restarts 15 s")
	sim.sludge.expire(until)
	check(sim.sludge.pixels.is_empty(), "Normal expiry")

func _threshold(team: int) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var beast: Dictionary = sim.spawn_unit(team, KIND, CENTER)
	var skill = sim.skill_system.get_component(beast, "sludge_trail")
	sim.sludge.clear()
	# 四个等面积象限中的三个，含中心所在细格。
	for p in Sludge.disk(sim,CENTER,1.6):
		var offset := Sludge.center(p)-CENTER
		if offset.x > 0 or offset.y > 0:
			sim.sludge.paint(team,p,100,0)
		else:
			sim.sludge.paint(1-team,p,100,0)
	skill.on_frame({"sim":sim})
	check(skill.state.sludge_coverage==0.75 and sim._movement_speed(beast)==4.5, "Inclusive threshold")
	sim.sludge.clear()
	for p in Sludge.disk(sim,CENTER,1.6):
		var offset := Sludge.center(p)-CENTER
		if offset.x < 0 or offset.y < 0:
			sim.sludge.paint(team,p,100,0)
	skill.on_frame({"sim":sim})
	check(skill.state.sludge_coverage==0.75 and sim._movement_speed(beast)==2.25, "Center must also be covered")
	sim.sludge.clear()
	sim.place_sludge(team,CENTER)
	skill.on_frame({"sim":sim})
	check(skill.state.sludge_coverage<0.75 and sim._movement_speed(beast)==2.25, "Partial coverage")
	sim.catalog.ally_probe = {"tags":["assimilator"],"speed":2.0}
	var ally: Dictionary = sim.spawn_unit(team,"ally_probe",CENTER)
	var enemy: Dictionary = sim.spawn_unit(1-team,"ally_probe",CENTER)
	var soldier: Dictionary = sim.spawn_unit(team,"expedition_assault",CENTER)
	check(is_equal_approx(sim._movement_speed(ally),2.4), "Friendly ground assimilator bonus")
	check(sim._movement_speed(enemy)==2. and sim._movement_speed(soldier)==2.25, "No enemy penalty or faction bonus")

func _trail(team: int) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var beast: Dictionary = sim.spawn_unit(team, KIND, CENTER)
	var skill = sim.skill_system.get_component(beast, "sludge_trail")
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	for i in range(1, 61):
		sim.tick = i
		skill.on_frame({"sim":sim})
		var point := CENTER + forward * (i*2.25/float(sim.rules.tick_rate))
		sim.sludge.after_movement(sim,{beast.id:point})
		beast.pos = point
		check(not skill.state.sludge_fast, "Fresh trail cannot propel its own front")
		check(sim.sludge.contains(team,point), "Continuous center line")
	var follower: Dictionary = sim.spawn_unit(team,KIND,beast.pos-forward*3.)
	check(sim._movement_speed(follower)==4.5, "Follower on established trail")

func _death() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var beast: Dictionary = sim.spawn_unit(0,KIND,CENTER)
	sim.skill_system.death({"sim":sim,"dead":beast})
	var until := int(sim.rules.tick_rate)*30
	check(sim.sludge.contains(0,CENTER+Vector2(1.9,0)) and not sim.sludge.contains(0,CENTER+Vector2(1.9,1.9)), "Death circle")
	for p in Sludge.disk(sim,CENTER,1.6):sim.sludge.paint(0,p,until-1,1)
	for i in range(1,until):sim.sludge.expire(i)
	check(sim.sludge.contains(0,CENTER), "Normal refresh cannot shorten death pool")
	sim.sludge.expire(until)
	check(sim.sludge.pixels.is_empty(), "Death pool expires at 30 s")

func _death_info() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var soldier: Dictionary = sim.spawn_unit(1,"expedition_assault",CENTER)
	var event := {}
	sim.sludge.record_death(sim,soldier,event)
	sim.place_sludge(0,CENTER)
	check(event.get("kind") == soldier.kind and event.get("biological",false) and not event.has("sludge_team"), "Dry death cannot gain sludge retroactively")
	sim.sludge.record_death(sim,soldier,event)
	check(event.get("sludge_team")==0 and event.get("kind")==soldier.kind and event.get("tick")==0, "Biological enemy on sludge")
	for unit in [sim.spawn_unit(0,"expedition_assault",CENTER), sim.spawn_unit(1,"expedition_breaker",CENTER)]:
		var ignored := {}
		sim.sludge.record_death(sim,unit,ignored)
		check(not ignored.has("sludge_team"), "Friendly or mechanical casualty has no enemy sludge mark")
		if unit.kind == "expedition_breaker":check(ignored.is_empty(), "Mechanical casualty ignored")

func _melt() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var beast: Dictionary = sim.spawn_unit(0,KIND,CENTER)
	sim.place_sludge(1,CENTER+Vector2(1,1))
	sim.melt_sludge(CENTER,3)
	sim.skill_system.death({"sim":sim,"dead":beast})
	check(sim.sludge_cells.is_empty() and not sim.sludge.contains(0,CENTER), "Melt wins over same-step death")
	check(sim.sludge.contains(0,CENTER-Vector2(1.9,0)), "Melt leaves exterior intact")
	sim.sludge.paint(0,Vector2i(CENTER*Sludge.SCALE),400,1)
	check(sim.sludge.contains(0,CENTER), "New deposits possible next tick")
	sim.melt_sludge(CENTER,3)
	check(not sim.sludge.contains(0,CENTER), "Existing death pool can be cleared")
	var patch := Vector2i(CENTER*Sludge.SCALE)
	sim.sludge.paint(0,patch,200,2)
	sim.sludge.paint(1,patch,250,2)
	check(sim.sludge.contains(0,CENTER) and sim.sludge.contains(1,CENTER), "Both teams keep independent trails")
	sim.sludge.expire(200)
	check(not sim.sludge.contains(0,CENTER) and sim.sludge.contains(1,CENTER), "One team expires independently")

func _dispatch() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var funds: Array = sim.minerals.duplicate()
	check(sim.debug_mudbeast()=="" and sim.units.size()==1, "Single debug dispatch")
	check(sim.units[0].force_id=="assimilator" and sim.journal.actions.back().type=="debug_mudbeast", "Force and replay identity")
	check(sim.apply_action(sim.journal.actions.back())=="" and sim.units.size()==2, "Replayed dispatch")
	check(sim.units[0].pos.distance_to(sim.units[1].pos)>=2., "Separate spawn positions")
	check(sim.minerals==funds and sim.wave==0 and sim.tick==0, "No economy or clock change")
	sim.debug_clear_units()
	check(sim.sludge.pixels.is_empty() and sim.sludge_cells.is_empty(), "Debug clear skips death pool")
	sim.debug_spawn(0)
	check(sim.units.size()==7 and sim.units.all(func(u):return u.force_id=="expedition"), "Regular reinforcements unchanged")
