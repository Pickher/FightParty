extends SceneTree
## 单独推进武器时钟与投射物，不进行对战或推进其他单位的行动。
const Sim = preload("res://scripts/battle_sim.gd")
const Projectiles = preload("res://scripts/skills/services/projectile_service.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("Salvo: ",message)

func _initialize() -> void:
	for team in 2:
		_check_salvos(team)
	if failures == 0:print("PASS alternating missile pods")
	quit(int(failures != 0))

func _check_salvos(team: int) -> void:
	var sim = Sim.new(42,{"frontier":true,"structures":false})
	var heading := Vector2.RIGHT if team == 0 else Vector2.LEFT
	var vehicle: Dictionary = sim.spawn_unit(team,"expedition_breaker",Vector2(74,36))
	var first: Dictionary = sim.spawn_unit(1-team,"expedition_assault",vehicle.pos + heading * 4)
	var other: Dictionary = sim.spawn_unit(1-team,"expedition_demolisher",vehicle.pos + heading * 5)
	sim._build_buckets()
	var pods = sim.skill_system.get_component(vehicle,"alternating_pods")
	var weapon: Dictionary = sim._weapon_stats(vehicle)
	check(sim.expected_damage(weapon,first) == 4 and sim.expected_damage(weapon,other) == 7, "Per-missile armor")
	var dt := 1.0 / float(sim.rules.tick_rate)
	var frame := {"sim":sim,"unit":vehicle,"weapon":weapon,"dt":dt,"moves":{},"hits":{},
		"motion_margin":0.0,"base_hits":[0.0,0.0],"pending_slows":{}}
	for tick in range(1,roundi(4.3 / dt)+1):
		sim.tick = tick
		# 第一仓发出五枚后移除目标，第二个敌人始终在射程内。
		if tick == roundi(0.25 / dt) + 1:
			Sim.AttackSequences.target_died(sim,first)
			Projectiles.target_died(sim,first)
			sim.units.erase(first)
			sim._build_buckets()
		pods.on_frame(frame)
		frame.target = sim.skill_system.select_target(sim,vehicle,sim._target(vehicle))
		frame.weapon_engaged = not frame.target.is_empty()
		frame.armed = true
		frame.handled = false
		sim.skill_system.on_target(frame)
		sim.skill_system.before_action(frame)
		sim._tick_attack_clock(vehicle,dt)
		if frame.weapon_engaged and sim.unit_model(vehicle).ready_to_fire(weapon,frame.target.id,frame.armed):
			frame.goal = frame.target.pos
			Sim.AttackSequences.launch(frame,vehicle)
		Sim.AttackSequences.advance(sim,frame)
		Projectiles.advance(sim,frame)
		if tick == roundi(1.0 / dt):
			check(is_equal_approx(pods.state.ready_at[0],3.0), "Left pod reload starts on last missile")
		if tick == roundi(2.5 / dt):
			check(is_equal_approx(pods.state.ready_at[1],4.5), "Right pod reload is independent")
	var shots: Array = sim.events.filter(func(e):return e.type == "attack")
	check(shots.size() == 60, "Three salvos of twenty")
	for i in shots.size():
		var shot: Dictionary = shots[i]
		var salvo := floori(float(i) / 20.0)
		var side := -1 if salvo % 2 == 0 else 1
		check(shot.target_id == (first.id if salvo == 0 else other.id), "Single target per pod")
		check(is_equal_approx(shot.time,1.5 * salvo + 0.05 * (1 + i % 20)), "Launch timing")
		check(heading.cross(shot.from - vehicle.pos) * side > 0.0, "Mirrored left and right muzzles")
	check(frame.hits.get(other.id,[]).size() == 40, "No spillover from a defeated target")
