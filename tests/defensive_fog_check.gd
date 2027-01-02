extends SceneTree
## 只驱动命中、幸存回调、区域计时和决战兵力统计，不调用整场战斗步。
const Sim = preload("res://scripts/battle_sim.gd")
const Fog = preload("res://scripts/skills/defensive_fog.gd")
const Projectiles = preload("res://scripts/skills/services/projectile_service.gd")
const Beams = preload("res://scripts/skills/services/beam_service.gd")
const Lines = preload("res://scripts/skills/services/line_service.gd")
const CORONER := "assimilator_coroner"
const CENTER := Vector2(70, 30)
const FAR := CENTER + Vector2(6, 0)
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Defensive fog: ", label)

func _initialize() -> void:
	_trigger()
	_protection()
	_wave()
	_periodic()
	for team in [0,1]:_final_phase(team)
	if not failures:print("PASS defensive fog")
	quit(int(failures != 0))

func _shot(sim, victim: Dictionary, origin: Vector2, ranged := true) -> Dictionary:
	var hits := {}
	sim.queue_hit(hits, victim, 20, ranged, true, 0, 1, 0, {"team":1-victim.team,"pos":origin})
	return hits[victim.id][0]

func _trigger() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var caster: Dictionary = sim.spawn_unit(0, CORONER, CENTER)
	var ally: Dictionary = sim.spawn_unit(0, CORONER, CENTER+Vector2.LEFT)
	var enemy: Dictionary = sim.spawn_unit(1, CORONER, CENTER)
	var duration := 5 * int(sim.rules.tick_rate)
	var ctx := {"sim":sim,"unit":caster,"dt":1.0 / sim.rules.tick_rate}
	check(not _shot(sim,caster,CENTER+Vector2(2,0)).has("ranged_impact"), "Inside projected cloud")
	check(not _shot(sim,caster,FAR,false).has("ranged_impact"), "Periodic damage cannot trigger")
	sim.skill_system.survived(ctx)
	check(sim.skill_areas.is_empty(), "No damage")
	var hit := _shot(sim,caster,FAR)
	check(hit.raw == 20 and hit.get("ranged_impact") == CENTER, "First hit unmitigated")
	ctx.ranged_impact=hit.ranged_impact
	caster.energy=9
	sim.skill_system.survived(ctx)
	check(caster.energy==9 and sim.skill_areas.is_empty(), "Insufficient energy")
	caster.energy=150
	caster.pos+=Vector2(0.2,0)
	sim.skill_system.survived(ctx)
	var clouds := Fog.allied_clouds(sim,0)
	check(clouds.size()==1 and clouds[0].pos==CENTER and clouds[0].expires_tick==duration, "Anchored at impact")
	check(caster.energy==140 and caster.fog_ready_tick==duration, "One payment and cooldown")
	for second in [ally,enemy]:
		sim.skill_system.survived({"sim":sim,"unit":second,"ranged_impact":second.pos})
		check(second.energy==150 and sim.skill_areas.size()==1, "No repeat inside any cloud")
	caster.pos=FAR
	ctx.ranged_impact=FAR
	sim.tick=duration-1
	sim.skill_system.survived(ctx)
	check(caster.energy==140, "Cooldown outside cloud")
	sim.tick=duration
	sim.skill_system.survived(ctx)
	check(caster.energy==130 and Fog.allied_clouds(sim,0).size()==1, "Ready at five seconds")
	enemy.hp=0
	check(not sim.skill_system.get_component(enemy,"defensive_fog").try_cast(sim), "Lethal damage cannot trigger")

func _protection() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var caster: Dictionary = sim.spawn_unit(1, CORONER, CENTER)
	var air: Dictionary = sim.spawn_unit(1,"expedition_transport",CENTER+Vector2(2.1,0))
	var ground: Dictionary = sim.spawn_unit(1,"expedition_assault",CENTER)
	var enemy: Dictionary = sim.spawn_unit(0,"expedition_assault",FAR)
	var collision: Dictionary = sim.spawn_unit(0,"scourge",CENTER+Vector2(2.2,0))
	sim._build_buckets()
	sim.skill_system.get_component(caster,"defensive_fog").try_cast(sim)
	sim.tick=1
	check(_shot(sim,caster,FAR).raw==10 and _shot(sim,caster,CENTER).raw==20, "Outside versus inside")
	check(_shot(sim,caster,FAR,false).raw==20 and _shot(sim,ground,FAR).raw==20, "No ground or status protection")
	check(_shot(sim,air,FAR).raw==20, "Outside target")
	var dt: float = 1.0 / sim.rules.tick_rate
	var frame := {"sim":sim,"dt":dt,"hits":{},"pending_slows":{},"moves":{air.id:CENTER+Vector2(1.7,0)}}
	var weapon := Sim.WeaponDefinition.new({"damage":20,"range":7,"target_layers":["air"],
		"delivery":{"type":"fixed","seconds":dt*0.5}}).to_data()
	Projectiles.launch(sim,{"source_id":enemy.id,"team":0,"kind":enemy.kind,"target_id":air.id,"weapon":weapon,
		"impact_skills":{},"damage_multiplier":1.0},FAR,air.pos,0,0)
	enemy.pos=CENTER
	Projectiles.advance(sim,frame)
	check(frame.hits[air.id][0].raw==10, "Original muzzle and interpolated impact")
	frame.unit=collision
	sim.queue_direct_strike(frame,sim._weapon_stats(collision),caster,0)
	check(frame.hits[caster.id][0]==190, "Contact from outside bypasses fog")
	frame.unit=enemy
	enemy.pos=FAR
	weapon.delivery={"type":"beam","tick_interval":dt,"switch_delay":0}
	Beams.apply(frame,enemy,weapon,caster,caster.id)
	check(frame.hits[caster.id][1]==10, "Beam pulse protected")

func _wave() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var caster: Dictionary = sim.spawn_unit(1,CORONER,CENTER)
	var gun: Dictionary = sim.spawn_unit(0,"expedition_assault",FAR)
	var victim: Dictionary = sim.spawn_unit(1,"expedition_transport",CENTER+Vector2(2.1,0))
	sim._build_buckets()
	sim.skill_system.get_component(caster,"defensive_fog").try_cast(sim)
	sim.tick=1
	var dt: float = 1.0 / sim.rules.tick_rate
	var moves := {victim.id:CENTER+Vector2(1.7,0)}
	var hits := {}
	var weapon := Sim.WeaponDefinition.new({"damage":20,"range":8,"target_layers":["air"]}).to_data()
	var config := {"pattern":"forward","effect":"test","speed":8.0/dt,"half_width":0.5}
	Lines.launch_strike(sim,gun,CENTER,config,weapon,0,1.0,FAR,0.0,{},victim.id)
	Lines.advance(sim,dt,moves,hits,[0.0,0.0],{})
	check(hits[victim.id][0].raw==10, "Crossing position of line attack")
	var frame := {"dt":dt,"moves":moves,"hits":{},"motion_margin":0.5}
	var gamma := {"muzzle_offset":0,"speed":8.0/dt,"air_half_width":0.5,"air_path_damage":20,"damage":30}
	Sim.GammaWaves.launch(sim,gun,gamma,caster.id,CENTER,"air")
	Sim.GammaWaves.advance(sim,frame)
	check(frame.hits[victim.id][0].raw==10 and frame.hits[caster.id][0].raw==15, "Gamma path and direct hit")

func _periodic() -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var overlap := CENTER+Vector2(1.5,0)
	for center in [CENTER,CENTER+Vector2(3,0)]:
		var caster: Dictionary = sim.spawn_unit(0,CORONER,center)
		check(sim.skill_system.get_component(caster,"defensive_fog").try_cast(sim), "Distinct cloud centers")
		caster.hp=0
	var bio: Dictionary = sim.spawn_unit(1,"scourge",overlap)
	var mech: Dictionary = sim.spawn_unit(1,"expedition_transport",overlap)
	var ally: Dictionary = sim.spawn_unit(0,"expedition_transport",overlap)
	sim.spawn_unit(1,CORONER,overlap)
	sim.spawn_unit(1,"expedition_assault",overlap)
	sim.spawn_unit(1,"scourge",FAR)
	check(_shot(sim,ally,FAR).raw==10 and _shot(sim,bio,FAR).raw==20, "Only allied air, no stacking")
	var rate := int(sim.rules.tick_rate)
	for t in range(1,5*rate+1):
		sim.tick=t
		var hits := {}
		Sim.AreaService.advance(sim,1.0/rate,{},hits,[0.0,0.0])
		check(hits.size()==2 and hits[bio.id].size()==1 and hits[mech.id].size()==1, "Nonstacking target filter")
		check(is_equal_approx(hits[bio.id][0].raw*rate,50) and hits[bio.id][0].ignore_armor, "Biological DPS")
		check(is_equal_approx(hits[mech.id][0].raw*rate,5) and hits[mech.id][0].ignore_armor, "Mechanical DPS")
	check(sim.skill_areas.is_empty() and _shot(sim,ally,FAR).raw==20, "Five second expiration")

func _final_phase(team: int) -> void:
	var sim = Sim.new(42, {"frontier":true, "structures":false})
	var caster: Dictionary = sim.spawn_unit(team,CORONER,CENTER)
	var rifle: Dictionary = sim.spawn_unit(1-team,"rifle",CENTER)
	check(sim.skill_system.get_component(caster,"defensive_fog").try_cast(sim), "Cast before defeat")
	# 验尸官阵亡时毒雾还剩 3.7 秒，枪兵即使站在雾心也不会受伤。
	var rate := int(sim.rules.tick_rate)
	for t in range(1,roundi(1.3*rate)+1):
		sim.tick = t
		Sim.AreaService.advance(sim,1.0/rate,{},{},[0.0,0.0])
	caster.hp = 0
	sim.skill_system.death({"sim":sim,"dead":caster})
	sim.units.erase(caster)
	check(sim.combat_units(team)==0 and sim.combat_units(1-team)==1, "Ground survivor wins immediately")
	check(sim.skill_areas[0].expires_tick-sim.tick==roundi(3.7*rate), "Settlement does not clear the cloud")
	sim.units.erase(rifle)
	check(sim.combat_units(team)==0 and sim.combat_units(1-team)==0, "Empty cloud cannot break a draw")
	sim.spawn_unit(team,"medivac",CENTER)
	sim.spawn_unit(1-team,CORONER,CENTER)
	var air: Dictionary = sim.spawn_unit(1-team,"scourge",FAR)
	check(sim.combat_units(team)==0, "Friendly air, immune coroner and distant air are not exposed")
	air.pos = CENTER+Vector2.RIGHT*2
	air.invulnerable_until_tick = sim.tick+1
	check(sim.combat_units(team)==0, "Invulnerable aircraft cannot take damage")
	air.invulnerable_until_tick = sim.tick
	check(sim.combat_units(team)==1, "Residual fog can still hit air at the boundary")
	air.pos = CENTER+Vector2.RIGHT*2.01
	check(sim.combat_units(team)==0, "Last aircraft left the cloud")
	air.pos = CENTER
	air.hp = 0
	check(sim.combat_units(team)==0, "Dead aircraft cannot prolong the fight")
	sim.units.erase(air)
	# 跳过无目标毒雾后，仍要检查同队尚未结算的其他伤害区域。
	var infector: Dictionary = sim.spawn_unit(team,"assimilator_infector",FAR)
	infector.hp = 0
	sim.skill_system.death({"sim":sim,"dead":infector})
	sim.units.erase(infector)
	check(sim.combat_units(team)==1, "Pending death blast still counts")
	sim.tick += 1
	Sim.AreaService.advance(sim,1.0/rate,{},{},[0.0,0.0])
	check(sim.combat_units(team)==0, "No delay after the blast resolves")
