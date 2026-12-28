extends SceneTree
## 只检查固定位置的避让、占位和绕行，不推进战斗时钟。
const Sim = preload("res://scripts/battle_sim.gd")
const GroundContact = preload("res://scripts/units/ground_contact.gd")
const BEAST := "assimilator_mudbeast"
const ALLY := "assimilator_contact_probe"
var sim = Sim.new(42, {"frontier":true, "structures":false})
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Mudbeast contact: ",label)

func _initialize() -> void:
	sim.catalog[ALLY] = {"tags":["assimilator"], "collision_radius":0.4}
	sim.catalog.assimilator_structure_probe = {"tags":["assimilator"], "structure":true}
	for team in range(2):
		_pair(team, BEAST, team, ALLY, true)
		_pair(team, ALLY, team, BEAST, true)
		_pair(team, BEAST, team, BEAST, false)
		_pair(team, ALLY, team, ALLY, false)
		_pair(team, BEAST, 1 - team, ALLY, false)
		_pair(team, BEAST, team, "forge_guard", false)
		_pair(team, BEAST, team, "assimilator_structure_probe", false)
	check(sim.tick == 0, "unchanged battle clock")
	if not failures:
		print("PASS mudbeast contact")
	quit(int(failures != 0))

func _pair(team: int, kind: String, other_team: int, other_kind: String, passable: bool) -> void:
	# 每对单位隔开 4 格，各自占用单独的一行。
	var center := Vector2(74, 8 + sim.units.size() * 2)
	var axis := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var walker: Dictionary = sim.spawn_unit(team, kind, center)
	var other: Dictionary = sim.spawn_unit(other_team, other_kind, center + axis * 2.25)
	sim._build_buckets()
	var label := "%s (%d) / %s (%d)" % [kind, team, other_kind, other_team]
	var goal := center + axis * 4.5
	var moves := {walker.id:goal}
	var routes := {}
	GroundContact.new().resolve(sim, moves, {}, {}, {walker.id:goal}, routes)
	check(moves[walker.id].is_equal_approx(goal) == passable, "path " + label)
	check(routes.is_empty() == passable, "detour " + label)
	check(not moves.has(other.id), "no push " + label)
	other.pos = center + axis * 0.5
	sim._build_buckets()
	check(sim._separation(walker).is_zero_approx() == passable, "separation " + label)
