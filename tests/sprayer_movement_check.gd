extends SceneTree
## 直接给定位置与地表快照，只测试移动意图和开火交接，不推进战斗。
const Sim = preload("res://scripts/battle_sim.gd")
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")
const SPRAYER := "assimilator_sprayer"
const AIR := "gale_raider"
const CENTER := Vector2(74.5,36.5)
var failures := 0

func check(ok: bool, label: String) -> void:
	if ok:return
	failures += 1
	printerr("Sprayer movement: ",label)

func _initialize() -> void:
	_terrain()
	_seek()
	_follow(0)
	_follow(1)
	_retreat(0)
	_retreat(1)
	_route()
	if failures == 0:print("PASS sprayer positioning, mud access, speed, retreat and mirrored escort")
	quit(int(failures != 0))

func _next(sim, unit: Dictionary) -> Vector2:
	sim._build_buckets()
	var ctx := {"sim":sim,"unit":unit,"moves":{},"combat_detour_goals":{},"dt":1.0/sim.rules.tick_rate}
	var movement = sim.skill_system.get_component(unit,"sludge_positioning")
	var moving: bool = movement.before_target(ctx)
	movement.publish()
	check(moving == ctx.moves.has(unit.id), "Only movement owns the destination")
	check(moving == (unit.sprayer_motion != "fire"), "Fire yields to jet skill")
	var point: Vector2 = ctx.moves.get(unit.id,unit.pos)
	check(unit.pos.distance_to(point) <= sim._march_speed(unit) * ctx.dt + 0.00001,"Speed cap")
	return point

func _terrain() -> void:
	var sim = Sim.new(42,{"frontier":true,"structures":false})
	var unit: Dictionary = sim.spawn_unit(0,SPRAYER,CENTER)
	var plane: Dictionary = sim.spawn_unit(1,AIR,CENTER-Vector2.RIGHT*8.5)
	sim.place_sludge(1,CENTER)
	check(sim._march_speed(unit)==0.5 and _next(sim,unit).x>CENTER.x,"Enemy sludge grants neither speed nor fire")
	sim.place_sludge(0,CENTER)
	check(is_equal_approx(sim._march_speed(unit),1.8),"Own mud speed")
	check(_next(sim,unit)==CENTER and unit.sprayer_motion=="fire","Holds at maximum range")
	unit.cloud_until = 1
	unit.cloud_range_loss = 1.0
	check(_next(sim,unit).x>CENTER.x and unit.sprayer_motion=="march","Reduced weapon range prevents chasing")
	unit.cloud_until = 0
	plane.pos.x -= 0.01
	check(_next(sim,unit).x>CENTER.x and unit.sprayer_motion=="march","No pursuit beyond reach")
	plane.pos = CENTER-Vector2.RIGHT
	plane.cloaked = true
	check(_next(sim,unit).x>CENTER.x,"No pursuit of cloaked aircraft")
	plane.cloaked = false
	sim.melt_sludge(CENTER,1)
	unit.root_until_tick = 5
	check(_next(sim,unit)==CENTER and unit.sprayer_motion!="fire","Clearing interrupts fire and root prevents walking")

func _seek() -> void:
	var sim = Sim.new(42,{"frontier":true,"structures":false})
	var unit: Dictionary = sim.spawn_unit(0,SPRAYER,CENTER)
	sim.spawn_unit(1,AIR,CENTER+Vector2.RIGHT*8)
	sim.place_sludge(1,CENTER+Vector2.LEFT)
	sim.place_sludge(0,CENTER+Vector2.LEFT*2)
	sim.place_sludge(0,CENTER+Vector2.UP*2)
	sim.place_sludge(0,CENTER+Vector2.DOWN*3)
	sim.spawn_unit(1,"forge_guard",CENTER+Vector2.UP*3)
	check(_next(sim,unit).y>CENTER.y and unit.sprayer_motion=="seek","Avoid unsafe or out-of-range firing points")
	sim.melt_sludge(CENTER+Vector2.DOWN*3,1)
	sim.place_sludge(0,CENTER+Vector2.RIGHT*3)
	check(_next(sim,unit).x>CENTER.x and unit.sprayer_motion=="seek","Replan when destination melts")
	unit.pos = CENTER+Vector2.RIGHT*3
	check(_next(sim,unit)==unit.pos and unit.sprayer_motion=="fire","Resume fire on entry")
	sim.sludge.clear()
	unit.pos = CENTER
	sim.place_sludge(0,CENTER+Vector2.RIGHT*7)
	_next(sim,unit)
	check(unit.sprayer_motion!="seek","Six-cell search limit")

func _follow(team: int) -> void:
	var sim = Sim.new(42,{"frontier":true,"structures":false})
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var unit: Dictionary = sim.spawn_unit(team,SPRAYER,CENTER)
	sim.spawn_unit(team,"assimilator_sprayer",CENTER+forward*4)
	check((_next(sim,unit)-CENTER).dot(forward)>0 and unit.sprayer_motion=="march","March independently")
	sim.spawn_unit(team,"assimilator_infector",CENTER+forward*5+Vector2.DOWN*2)
	check(_next(sim,unit).y>CENTER.y,"Stay with ground force")
	sim.spawn_unit(team,"assimilator_mother",CENTER+forward*4+Vector2.UP*2)
	check(_next(sim,unit).y<CENTER.y,"Prefer mother over ordinary troops")
	var beast: Dictionary = sim.spawn_unit(team,"assimilator_mudbeast",CENTER+forward*6+Vector2.DOWN*2)
	check(_next(sim,unit).y>CENTER.y,"Prefer mudbeast over mother")
	beast.pos = CENTER+forward*2.5
	check(_next(sim,unit)==CENTER and unit.sprayer_motion=="follow","Keep escort spacing")

func _retreat(team: int) -> void:
	var sim = Sim.new(42,{"frontier":true,"structures":false})
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var unit: Dictionary = sim.spawn_unit(team,SPRAYER,CENTER)
	var threat: Dictionary = sim.spawn_unit(1-team,"forge_guard",CENTER+forward*1.5)
	sim.spawn_unit(1-team,AIR,CENTER+forward*4)
	sim.place_sludge(team,CENTER)
	sim.place_sludge(team,CENTER-forward*2+Vector2.UP*2)
	var next := _next(sim,unit)
	check((next-CENTER).dot(forward)<0 and next.y<CENTER.y and unit.sprayer_motion=="retreat","Retreat to rear mud before firing")
	threat.pos += forward*3
	check(_next(sim,unit)==CENTER and unit.sprayer_motion=="fire","Reestablish a firing position")

	sim.sludge.clear()
	threat.pos = CENTER+forward
	next = _next(sim,unit)
	check((next-CENTER).dot(forward)<0 and unit.sprayer_motion=="retreat","Retreat over dry ground")
	threat.pos = CENTER-forward
	next = _next(sim,unit)
	check(next.distance_to(threat.pos)>1 and next.y!=CENTER.y,"Sidestep an attacker behind us")

func _route() -> void:
	var sim = Sim.new(42,{"frontier":true,"structures":false})
	var unit: Dictionary = sim.spawn_unit(0,SPRAYER,CENTER)
	sim.spawn_unit(0,"assimilator_mudbeast",CENTER+Vector2.RIGHT*6)
	unit.pos += Vector2(0.175,-0.05)
	for offset in [Vector2.ZERO,Vector2(0.35,-0.35)]:
		sim.sludge.paint(0,Vector2i(((unit.pos+offset)*Sludge.SCALE).floor()),60,0)
	var next := _next(sim,unit)
	check(next.x>unit.pos.x and next.y<unit.pos.y and sim.sludge.contains(0,next),"Follow a bend in the mud trail")
