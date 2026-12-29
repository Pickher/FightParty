extends SceneTree
## 只给地面占位组件传入固定移动意图，不推进战斗时钟。
const Sim = preload("res://scripts/battle_sim.gd")
const GroundContact = preload("res://scripts/units/ground_contact.gd")
const Sludge = preload("res://scripts/skills/services/sludge_service.gd")
const TONGUE := "assimilator_mudtongue"
const SOLDIER := "expedition_assault"
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Mudtongue contact: ", label)

func _initialize() -> void:
	for team in 2:
		var sim = Sim.new(42, {"frontier":true, "structures":false})
		var enemy := 1 - team
		_pair(sim, team, TONGUE, enemy, SOLDIER, team, true)
		_pair(sim, enemy, SOLDIER, team, TONGUE, team, true)
		_pair(sim, team, TONGUE, team, SOLDIER, team, true)
		_pair(sim, team, TONGUE, team, TONGUE, team, false)
		_pair(sim, team, TONGUE, enemy, TONGUE, team, false)
		_pair(sim, team, TONGUE, enemy, "treasury", team, false)
		_pair(sim, team, TONGUE, enemy, SOLDIER, enemy, false)
		_pair(sim, team, TONGUE, enemy, SOLDIER, -1, false)
		_pair(sim, team, TONGUE, team, "assimilator_mudbeast", -1, true)
		_boundary(sim, team)
		check(sim.tick == 0, "unchanged battle clock")
	if not failures:print("PASS mudtongue contact")
	quit(int(failures != 0))

func _pair(sim, team: int, kind: String, side: int, obstacle: String, mud: int, passable: bool) -> void:
	var start := Vector2(74.5, 8.5 + 2 * sim.units.size())
	var axis := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var a: Dictionary = sim.spawn_unit(team, kind, start)
	var b: Dictionary = sim.spawn_unit(side, obstacle, start + axis * 3)
	sim.sludge.clear()
	if mud >= 0:
		for i in 7:sim.place_sludge(mud, start + axis * i)
	sim._build_buckets()
	var label := "%s (%d) / %s (%d), mud %d" % [kind, team, obstacle, side, mud]
	var goal := start + axis * 6
	var moves := {a.id:goal}
	var routes := {}
	GroundContact.new().resolve(sim, moves, {}, {}, {a.id:goal}, routes)
	check(moves[a.id].is_equal_approx(goal) == passable and routes.is_empty() == passable, "path " + label)
	check(not moves.has(b.id), "no push " + label)
	# 旧武器按圆心给出的短射程也不能压缩干地接触半径或同类间距。
	moves = {a.id:goal}
	GroundContact.new().resolve(sim, moves, {a.id:[b.id, 0.1]})
	if passable:
		check(moves[a.id].is_equal_approx(goal), "cross " + label)
	else:
		check(absf(moves[a.id].distance_to(b.pos) - sim.body_radius(a) - sim.body_radius(b)) < 0.0002, "stop " + label)
	b.pos = start + axis * 0.5
	sim._build_buckets()
	for until in [0, 60]:
		if a.kind == TONGUE:a.sludge_exposed_until_tick = until
		if b.kind == TONGUE:b.sludge_exposed_until_tick = until
		check(sim._separation(a).is_zero_approx() == passable, "separation " + label)
		check(sim._separation(b).is_zero_approx() == passable, "reverse separation " + label)

func _boundary(sim, team: int) -> void:
	var start := Vector2(74.125, 54.125)
	var axis := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var tongue: Dictionary = sim.spawn_unit(team, TONGUE, start)
	var soldier: Dictionary = sim.spawn_unit(1 - team, SOLDIER, start + axis * 1.5)
	sim.sludge.clear()
	sim._build_buckets()
	# 通过敌方体积时，起点、目标脚下和终点有泥，途中只有一个 1/4 格的缺口。
	var pixel := Vector2i((start * Sludge.SCALE).floor())
	for i in 13:
		if i != 4:sim.sludge.paint(team, pixel + Vector2i(axis) * i, 20, 0)
	var moves := {tongue.id:start + axis * 3}
	GroundContact.new().resolve(sim, moves, {}, {tongue.id:true})
	check(absf(moves[tongue.id].distance_to(start) - 0.875) < 0.0002, "dry break stops crossing")
	check(sim.sludge.contains(team, moves[tongue.id]), "still inside the last wet cell")
	# 从敌方正下方向外走，离开淤泥前也必须先走出对方的碰撞体积。
	soldier.pos = start
	sim._build_buckets()
	moves = {tongue.id:start + axis}
	GroundContact.new().resolve(sim, moves, {}, {tongue.id:true})
	check(absf(moves[tongue.id].distance_to(start) - 0.875) < 0.0002, "wet overlap cannot spill onto dry land")
	# 泥被清除时可以脱离先前的重叠，不能继续穿向另一侧。
	sim.sludge.clear()
	soldier.pos = start + axis * 0.5
	sim._build_buckets()
	moves = {tongue.id:start - axis}
	GroundContact.new().resolve(sim, moves, {}, {tongue.id:true})
	check(moves[tongue.id].is_equal_approx(start - axis), "leave overlap after melt")
