extends SceneTree
## 只验证真菌的选点、扣费和状态队列，避免普通武器影响伤害与能量断言。
const Sim = preload("res://scripts/battle_sim.gd")
const Status = preload("res://scripts/skills/services/status_service.gd")

var failed := false

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		printerr("Fungal growth: " + message)

func _initialize() -> void:
	for team in [0, 1]:
		_check_cast(team)
	quit(1 if failed else 0)

func _check_cast(team: int) -> void:
	var sim = Sim.new(23, {"structures":false})
	var enemy := 1 - team
	var center := Vector2(98, 59)
	var forward := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var source := center - forward * 10.0
	var first: Dictionary = sim.spawn_unit(team, "infestor", source)
	var second: Dictionary = sim.spawn_unit(team, "infestor", source)
	var spell = sim.skill_system.get_component(first, "fungal_growth")
	var backup = sim.skill_system.get_component(second, "fungal_growth")
	if spell == null or backup == null:
		check(false, "Infestors need the fungal_growth component")
		return
	var ctx := {"sim":sim, "unit":first}
	var anchor: Dictionary = sim.spawn_unit(enemy, "rifle", center)
	var flyer: Dictionary = sim.spawn_unit(enemy, "viking", center + forward)
	sim.spawn_unit(enemy, "rifle", center + forward + Vector2.UP)
	sim.spawn_unit(enemy, "rifle", center + forward + Vector2.DOWN)
	var cloaked: Dictionary = sim.spawn_unit(enemy, "dark_templar", center + Vector2.UP)
	var buried: Dictionary = sim.spawn_unit(enemy, "roach", center + Vector2.DOWN)
	buried.burrowed = true
	var massive: Dictionary = sim.spawn_unit(enemy, "battlecruiser", center)
	var building: Dictionary = sim.spawn_unit(enemy, "treasury", center)
	var protected_unit: Dictionary = sim.spawn_unit(enemy, "rifle", center)
	protected_unit.invulnerable_until_tick = 10
	var ally: Dictionary = sim.spawn_unit(team, "rifle", center)
	var outside: Dictionary = sim.spawn_unit(enemy, "rifle", center + forward * 2.5)
	sim._build_buckets()
	check(not spell.before_target(ctx) and first.energy == 200, "four visible eligible enemies are insufficient")
	# 搜索圆边缘的第 5 人有效。此前不可见的单位与搜索圈外的边缘单位只参与实际命中。
	sim.spawn_unit(enemy, "rifle", center + forward * 2.0)
	var edge: Dictionary = sim.spawn_unit(enemy, "rifle", center + forward * 2.25)
	sim._build_buckets()
	first.neural_target_id = anchor.id
	check(not spell.before_target(ctx), "no cast during a neural channel")
	first.erase("neural_target_id")
	first.energy = 74
	check(not spell.before_target(ctx) and first.energy == 74, "insufficient energy does not spend a charge")
	first.energy = 200
	check(spell.before_target(ctx) and first.energy == 125, "instant cast at ten cells consumes 75 energy")
	check(not backup.before_target({"sim":sim, "unit":second}) and second.energy == 200, "a concurrent cast cannot target the same cluster")
	Status.apply(sim)
	for victim in [anchor, flyer, cloaked, buried, edge]:
		check(sim._movement_speed(victim) == 0.0 and victim.get("dots", []).size() == 1, "root and a single DoT on " + victim.kind)
		check(sim.is_visible_to(team, victim), "the effect reveals " + victim.kind)
	for victim in [massive, building, protected_unit, ally, outside]:
		check(not victim.has("fungal_until_tick"), "no effect on " + victim.kind)
	var damage := 0.0
	var dt := 1.0 / float(sim.rules.tick_rate)
	for step in range(1, ceili(2.85 * sim.rules.tick_rate) + 1):
		sim.tick = step
		var hits := {}
		Status.tick(sim, dt, hits)
		for hit in hits.get(anchor.id, []):
			damage += float(hit.raw)
	check(is_equal_approx(damage, 25.0), "a complete infection deals 25 damage")
	sim.tick += 1
	check(sim._movement_speed(anchor) > 0.0 and not sim.is_visible_to(team, cloaked), "movement and cloak return after expiry")
	check(not spell.before_target(ctx) and first.energy == 125, "a spent Infestor cannot cast again even after expiry")
	check(backup.before_target({"sim":sim, "unit":second}), "a second Infestor can cast once the cluster is clear")
