extends SceneTree
## 只走管虫的目标、武器和地表接口，按固定位置采样，不推进对战。
const Sim = preload("res://scripts/battle_sim.gd")
const Slow = preload("res://scripts/skills/services/slow_service.gd")
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")
const KIND := "assimilator_sprayer"
const LIGHT := "gale_raider"
const HEAVY := "expedition_transport"
const CENTER := Vector2(74,36)
var failures := 0

func check(ok: bool, label: String) -> void:
	if ok:return
	failures += 1
	printerr("Sludge jet: ",label)

func _initialize() -> void:
	_access()
	_bands(LIGHT,[8,7,7,6,6])
	_bands(HEAVY,[14,11,11,7,7])
	_slow()
	_deposit()
	_angles()
	_tracking()
	_sweep(0,true)
	_sweep(1,false)
	_priority()
	if failures == 0:print("PASS sprayer firing conditions, damage bands, slow, angular transfer, tracking, sweep contacts, deposition and targeting")
	quit(int(failures != 0))

func _new_sim():
	return Sim.new(42,{"frontier":true,"structures":false})

func _sample(sim, unit: Dictionary) -> Dictionary:
	sim.tick += 1
	sim.active_beams.clear()
	sim.events.clear()
	sim.sludge.expire(sim.tick)
	sim._build_buckets()
	var ctx := {"sim":sim,"unit":unit,"dt":1.0/sim.rules.tick_rate,"moves":{},
		"handled":false,"hits":{},"pending_slows":{},"base_hits":[0.0,0.0]}
	if sim.skill_system.before_target(ctx):return ctx
	ctx.target = sim.skill_system.select_target(sim,unit,sim._target(unit))
	ctx.weapon = sim._weapon_stats(unit)
	ctx.weapon_engaged = not ctx.target.is_empty() and unit.pos.distance_to(ctx.target.pos)<=ctx.weapon.range
	sim.skill_system.before_action(ctx)
	if ctx.handled:return ctx
	sim._tick_attack_clock(unit,ctx.dt)
	var beam = Sim.AttackTypes.for_weapon(ctx.weapon)
	beam.tick(ctx,unit,ctx.weapon,ctx.target,ctx.target.id)
	sim.skill_system.after_action(ctx)
	sim.sludge.after_movement(sim,ctx.moves)
	sim.skill_system.survived(ctx)
	return ctx

func _period(sim, unit: Dictionary) -> Dictionary:
	for i in int(0.2*sim.rules.tick_rate)-1:
		check(_sample(sim,unit).hits.is_empty(),"No early pulse")
	return _sample(sim,unit)

func _access() -> void:
	var sim = _new_sim()
	var unit: Dictionary = sim.spawn_unit(0,KIND,CENTER)
	var stats: Dictionary = sim.catalog[KIND]
	check(stats.cost == 880 and stats.spawn_count == 2 and unit.hp == 125 and stats.armor_type == "light"
		and stats.armor == 1 and stats.energy == 0 and sim.body_radius(unit) == 0.6,"Stats")
	check(stats.target_layers == ["air"] and not stats.attacks_structures and not stats.attacks_base,"Air only")
	var plane: Dictionary = sim.spawn_unit(1,LIGHT,CENTER+Vector2.RIGHT*4)
	sim.spawn_unit(1,"expedition_assault",CENTER+Vector2.RIGHT*3)
	sim.spawn_unit(0,LIGHT,CENTER+Vector2.LEFT)
	sim.place_sludge(1,CENTER)
	_sample(sim,unit)
	check(sim.active_beams.is_empty() and sim._target(unit).is_empty(),"Enemy sludge is not a firing position")
	sim.place_sludge(0,CENTER)
	plane.cloaked = true
	_sample(sim,unit)
	check(sim.active_beams.is_empty() and sim._target(unit).is_empty(),"Skip concealed, ground and friendly units")
	plane.cloaked = false
	for i in 3:_sample(sim,unit)
	check(sim.active_beams.size()==1 and unit.jet_phase=="spray","Beam starts before first hit")
	sim.melt_sludge(CENTER,1)
	check(_sample(sim,unit).hits.is_empty() and unit.jet_phase=="idle" and unit.locked_target_id==0
		and sim.active_beams.is_empty(),"Melt cancels the partial pulse")
	sim.place_sludge(0,CENTER)
	check(_period(sim,unit).hits.has(plane.id),"Wet again needs a full pulse")
	sim.melt_sludge(CENTER,3)
	sim.skill_system.survived({"sim":sim,"unit":unit})
	check(unit.jet_phase=="idle" and sim.active_beams.is_empty(),"Late melt clears the visible jet in the same tick")
	sim.place_sludge(0,CENTER)
	_sample(sim,unit)
	sim.skill_system.interrupt(sim,unit)
	check(unit.jet_phase=="idle" and unit.beam_state.accumulator == 0.0,"Interrupt resets tracking and clock")
	plane.pos = CENTER+Vector2.RIGHT*8.51
	_sample(sim,unit)
	check(sim.active_beams.is_empty() and sim._target(unit).is_empty(),"Outside 8.5")

func _bands(kind: String, values: Array) -> void:
	var sim = _new_sim()
	var unit: Dictionary = sim.spawn_unit(0,KIND,CENTER)
	var plane: Dictionary = sim.spawn_unit(1,kind,CENTER)
	sim.place_sludge(0,CENTER)
	var ranges := [3.0,3.01,6.0,6.01,8.5]
	for i in ranges.size():
		plane.pos = CENTER+Vector2.RIGHT*ranges[i]
		var ctx := _period(sim,unit)
		check(ctx.hits.size()==1 and ctx.hits.has(plane.id),"One hit at %s" % ranges[i])
		if not ctx.hits.has(plane.id):continue
		var hit: Dictionary = ctx.hits[plane.id][0]
		check(hit.raw == values[i] and hit.armor_multiplier == 0.5,"Damage at %s vs %s" % [ranges[i],kind])
		if kind == HEAVY:
			check(sim.expected_damage(ctx.weapon,plane)==values[i]-2,"Heavy armor calculated after range bonus")
		check(unit.jet_phase=="spray" and not ctx.moves.has(unit.id),"Stationary while firing")
		check(ctx.pending_slows[plane.id].multiplier==0.75,"Non-massive slow")
	check(sim._weapon_stats(unit).damage == 6 and sim._weapon_stats(unit).bonus.heavy == 1,"Shared weapon unchanged")

func _slow() -> void:
	var sim = _new_sim()
	sim.place_sludge(0,CENTER)
	var unit: Dictionary = sim.spawn_unit(0,KIND,CENTER)
	var star: Dictionary = sim.spawn_unit(1,"expedition_star",CENTER+Vector2.RIGHT*8)
	var first := _period(sim,unit)
	Slow.apply(star,first.pending_slows[star.id],sim.tick)
	check(Slow.speed_multiplier(star,sim.tick+1) == 0.875,"Massive applies half slow")
	var second := _period(sim,unit)
	Slow.apply(star,second.pending_slows[star.id],sim.tick)
	check(Slow.speed_multiplier(star,sim.tick+12)==0.875 and Slow.speed_multiplier(star,sim.tick+13)==1.0,
		"Duration refreshes for 0.6 seconds without multiplying")

func _deposit() -> void:
	var sim = _new_sim()
	var unit: Dictionary = sim.spawn_unit(0,KIND,CENTER)
	var plane: Dictionary = sim.spawn_unit(1,LIGHT,CENTER+Vector2.RIGHT*5)
	var source := Vector2i(CENTER*Sludge.SCALE)
	sim.sludge.paint(0,source,70,sim.tick)
	_period(sim,unit)
	var first: int = sim.tick
	check(sim.sludge.contains(0,plane.pos) and not sim.sludge.contains(1,plane.pos),"Pool on first hit for owner's team")
	check(sim.sludge.contains(0,plane.pos+Vector2.UP*0.6) and not sim.sludge.contains(0,plane.pos+Vector2.UP*0.9),"0.75 radius")
	check(sim.sludge.snapshot().end_ticks[0][source]==70,"Mud supply not consumed or extended")
	plane.pos += Vector2.UP*2
	_period(sim,unit)
	check(not sim.sludge.contains(0,plane.pos),"No new pool after just 0.2s")
	_period(sim,unit)
	check(sim.sludge.contains(0,plane.pos),"Moving target deposits again at 0.4s")
	var pixel := Vector2i(plane.pos * Sludge.SCALE)
	sim.sludge.paint(0,pixel,320,sim.tick)
	_period(sim,unit)
	_period(sim,unit)
	check(sim.sludge.snapshot().end_ticks[0][pixel]==320,"Longer-lived ally mud wins")
	var old := CENTER+Vector2.RIGHT*5
	for t in range(sim.tick+1,first+100):sim.sludge.expire(t)
	check(sim.sludge.contains(0,old),"Pool survives until last tick")
	sim.sludge.expire(first+100)
	check(not sim.sludge.contains(0,old) and sim.sludge.contains(0,plane.pos),"Exactly five seconds")

func _point(degrees: float, radius: float, team := 0) -> Vector2:
	var offset := Vector2.from_angle(deg_to_rad(degrees)) * radius
	if team == 1:offset.x = -offset.x
	return CENTER + offset

func _at_tip(unit: Dictionary, expected: Vector2) -> bool:
	return unit.jet_tip.distance_to(expected) < 0.001 \
		and absf(angle_difference(unit.jet_heading,(expected-CENTER).angle())) < 0.0001

func _angles() -> void:
	# 20 步/秒，每步转 15 度。近远同角度耗时相同，变距随转角同步完成。
	for radii in [Vector2(2,2),Vector2(8,8),Vector2(2,8),Vector2(8,2)]:
		var sim = _new_sim()
		var unit: Dictionary = sim.spawn_unit(0,KIND,CENTER)
		sim.place_sludge(0,CENTER)
		var old: Dictionary = sim.spawn_unit(1,LIGHT,_point(0,radii.x))
		_sample(sim,unit)
		old.hp = 0
		sim.spawn_unit(1,LIGHT,_point(90,radii.y))
		for i in range(1,7):
			_sample(sim,unit)
			check(_at_tip(unit,_point(i*15,lerpf(radii.x,radii.y,i/6.0))),"Quarter turn %s step %d" % [radii,i])
			check(unit.jet_phase==("spray" if i==6 else "sweep"),"90 degrees needs exactly six ticks")
	var first_side := 0.0
	for team in [0,1]:
		var sim = _new_sim()
		var unit: Dictionary = sim.spawn_unit(team,KIND,CENTER)
		sim.place_sludge(team,CENTER)
		var old: Dictionary = sim.spawn_unit(1-team,LIGHT,_point(0,6,team))
		_sample(sim,unit)
		old.hp = 0
		sim.spawn_unit(1-team,LIGHT,_point(180,6,team))
		for i in range(1,13):
			_sample(sim,unit)
			if team==0 and i==1:first_side = signf(unit.jet_tip.y-CENTER.y)
			check(_at_tip(unit,_point(first_side*i*15,6,team)),"Mirrored half-turn %d step %d" % [team,i])
			check(unit.jet_phase==("spray" if i==12 else "sweep"),"180 degrees needs exactly twelve ticks")

func _tracking() -> void:
	var sim = _new_sim()
	var unit: Dictionary = sim.spawn_unit(0,KIND,CENTER)
	sim.place_sludge(0,CENTER)
	var old: Dictionary = sim.spawn_unit(1,LIGHT,_point(0,2))
	_sample(sim,unit)
	old.hp = 0
	var plane: Dictionary = sim.spawn_unit(1,LIGHT,_point(0,8))
	var frame := _sample(sim,unit)
	check(frame.hits.is_empty() and unit.jet_phase=="spray" and _at_tip(unit,plane.pos),"Same bearing changes reach immediately")
	check(sim.sludge.contains(0,_point(0,5)) and not sim.sludge.contains(0,_point(0,5)+Vector2.DOWN*0.5),"Radial sweep leaves a narrow trail")
	plane.pos = _point(165,8)
	_sample(sim,unit)
	check(unit.jet_phase=="spray" and _at_tip(unit,plane.pos),"Locked target tracks immediately")
	check(not sim.active_beams[0].has("sweep_path"),"No stale path on tracking frames")
	check(not sim.sludge.contains(0,_point(90,8)) and not sim.sludge.contains(0,_point(15,8)),"Tracking leaves no sweep trail")
	plane.hp = 0
	var next: Dictionary = sim.spawn_unit(1,LIGHT,_point(-165,8))
	_sample(sim,unit)
	check(_at_tip(unit,_point(180,8)) and unit.jet_phase=="sweep","Short turn crosses angle seam")
	_sample(sim,unit)
	check(_at_tip(unit,next.pos) and unit.jet_phase=="spray","Seam crossed in two ticks")
	next.hp = 0
	var lost: Dictionary = sim.spawn_unit(1,LIGHT,_point(-75,8))
	_sample(sim,unit)
	check(_at_tip(unit,_point(-150,8)),"First step toward new aircraft")
	lost.hp = 0
	var replacement: Dictionary = sim.spawn_unit(1,LIGHT,_point(165,8))
	_sample(sim,unit)
	check(_at_tip(unit,_point(-165,8)) and unit.jet_phase=="sweep","Redirect from current heading after target dies")
	replacement.pos = _point(-170,5)
	frame = _sample(sim,unit)
	check(unit.jet_phase=="spray" and _at_tip(unit,replacement.pos) and frame.hits.has(replacement.id),
		"Finish a partial turn at the moving target's current position and hit on schedule")

func _sweep(team: int, intercept: bool) -> void:
	var sim = _new_sim()
	var unit: Dictionary = sim.spawn_unit(team,KIND,CENTER)
	var old: Dictionary = sim.spawn_unit(1-team,LIGHT,_point(-60,8,team))
	sim.place_sludge(team,CENTER)
	_period(sim,unit)
	for i in 2:_sample(sim,unit)
	old.hp = 0
	var next: Dictionary = sim.spawn_unit(1-team,LIGHT,_point(60,8,team))
	var start: int = sim.tick
	var frame := _sample(sim,unit)
	check(frame.hits.is_empty() and unit.jet_phase=="sweep" and frame.target.id==next.id,"Begin turning immediately")
	check(_at_tip(unit,_point(-45,8,team)) and sim.active_beams[0].to==unit.jet_tip,"Turn 15 degrees on first tick")
	var path: PackedVector2Array = sim.active_beams[0].get("sweep_path",PackedVector2Array())
	check(path.size()>2,"Expose the swept arc to the beam renderer")
	for i in path.size():
		var angle := lerpf(-60,-45,float(i)/maxi(1,path.size()-1))
		check(path[i].distance_to(_point(angle,8,team))<0.001 and sim.sludge.contains(team,path[i]),"Visible sweep matches deposited arc")
	check(_sample(sim,unit).hits.is_empty() and unit.beam_state.accumulator < 0.00001,"Spent pulse in empty space without restarting clock")
	var trail := _point(-37,8,team)
	var mid := _point(0,8,team)
	var chord: Vector2 = old.pos.lerp(next.pos,0.5)
	check(sim.sludge.contains(team,trail) and not sim.sludge.contains(team,mid),"Paint only the traveled arc")
	# 弦线上的敌机与弧线上的敌机分开检测，不能击中弧线内侧的目标。
	sim.spawn_unit(1-team,LIGHT,chord)
	var crossed := {}
	if intercept:
		crossed = sim.spawn_unit(1-team,LIGHT,mid)
		sim.spawn_unit(1-team,LIGHT,mid)
		sim.spawn_unit(1-team,"expedition_assault",mid)
		sim.spawn_unit(team,LIGHT,mid)
	var hit := _period(sim,unit)
	if intercept:
		check(hit.hits.keys()==[crossed.id] and hit.hits[crossed.id].size()==1,"Only one swept aircraft")
		check(hit.pending_slows.keys()==[crossed.id] and sim.events.any(func(e):return e.type=="beam_tick" and e.target==crossed.id),"Slow and event use actual victim")
	else:
		check(hit.hits.is_empty(),"No hit on chord or before reaching destination")
	check(unit.jet_target_id==next.id and not hit.hits.has(next.id),"No premature destination damage or lost lock")
	check(_at_tip(unit,_point(30,8,team)) and not sim.sludge.contains(team,next.pos),"Thirty degrees still to travel")
	check(not sim.sludge.contains(team,chord) and not sim.sludge.contains(team,_point(-37,7.6,team)) \
		and not sim.sludge.contains(team,_point(-37,8.4,team)),"Narrow arc without a chord")
	check(_period(sim,unit).hits.has(next.id) and unit.jet_phase=="spray","Sustain on new target")
	check(sim.sludge.contains(team,next.pos),"Deposit at destination after contact")
	for angle in range(-60,61):
		check(sim.sludge.contains(team,_point(angle,8,team)),"No gap at %d degrees" % angle)
	var expires: int = sim.sludge.snapshot().end_ticks[team].get(Vector2i(trail*Sludge.SCALE),-1)
	check(expires==start+2+5*sim.rules.tick_rate,"Each segment expires five seconds after coverage")
	for t in range(sim.tick+1,expires):sim.sludge.expire(t)
	check(sim.sludge.contains(team,trail),"Arc persists until final tick")
	sim.sludge.expire(expires)
	check(not sim.sludge.contains(team,trail) and sim.sludge.contains(team,next.pos),"Arc expires independently of later deposits")
	for enemy in sim.units:
		if enemy.team != team:enemy.hp = 0
	var last_heading: float = unit.jet_heading
	_sample(sim,unit)
	check(sim.active_beams.is_empty() and unit.jet_phase=="idle","Stop when no alternative target")
	check(absf(angle_difference(last_heading,unit.jet_heading))<0.0001,"Keep last bearing when idle")

func _priority() -> void:
	var sim = _new_sim()
	var unit: Dictionary = sim.spawn_unit(0,KIND,CENTER)
	sim.place_sludge(0,CENTER)
	var far: Dictionary = sim.spawn_unit(1,LIGHT,CENTER+Vector2.RIGHT*7)
	var current: Dictionary = sim.spawn_unit(1,LIGHT,CENTER+Vector2.RIGHT*5)
	_sample(sim,unit)
	check(unit.jet_target_id==current.id,"Prefer nearest")
	far.pos = CENTER+Vector2.RIGHT*4
	_sample(sim,unit)
	check(unit.jet_target_id==current.id,"Keep equivalent lock")
	far.tongue_immune_until_tick = 200
	far.stun_until_tick = 40
	_sample(sim,unit)
	check(unit.jet_target_id==far.id,"Prefer controlled aircraft")
	var mother: Dictionary = sim.spawn_unit(0,"assimilator_mother",CENTER+Vector2.LEFT*3)
	current.locked_target_id = mother.id
	for i in 2:_sample(sim,unit)
	check(unit.jet_target_id==current.id,"Defend mother")
	var star: Dictionary = sim.spawn_unit(1,"expedition_star",CENTER+Vector2.RIGHT*8)
	var battery = sim.skill_system.get_component(star,"independent_weapons")
	battery.state.mounts[0].locked_target_id = mother.id
	sim.skill_system.publish(star)
	current.locked_target_id = 0
	_sample(sim,unit)
	check(unit.jet_target_id==star.id,"Defend mother against independent gun mounts")
	for i in 2:_sample(sim,unit)
	far.pos = CENTER+Vector2.RIGHT*2
	_sample(sim,unit)
	check(unit.jet_target_id==far.id,"Intercept backline intruder first")
