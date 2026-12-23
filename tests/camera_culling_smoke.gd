## 真实主场景切换镜头，另跑一份无表现层的相同战斗作对照。
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
const CENTER := Vector2(98, 59)
const AWAY := Vector2(36, 59)

class RifleProbe extends "res://scripts/rifle_visual.gd":
	var drawn: Array = []

	func draw_unit(canvas: CanvasItem, point: Vector2, unit: Dictionary, size: float = 66.0) -> void:
		drawn.append(unit.id)
		super.draw_unit(canvas, point, unit, size)

var game
var probe := RifleProbe.new()
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Camera culling: ", label)

func battle():
	var sim = Sim.new(42, {"races":["terran","terran"], "structures":false, "first_wave_seconds":1000.0})
	sim.revealed = true
	sim.tick = 30
	sim.spawn_unit(0, "rifle", CENTER + Vector2.LEFT * 2)
	sim.spawn_unit(1, "rifle", CENTER + Vector2.RIGHT * 2)
	return sim

func draw_at(center: Vector2) -> void:
	game.camera_center = center
	probe.drawn.clear()
	game.battle_viewport.get_child(0).queue_redraw()
	await process_frame
	await process_frame

func run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.speaker.stream = null
	game.started = true
	game.setup_open = false
	game.rifle_visual = probe
	game.sim = battle()
	game._set_camera_scale(48.0)
	game.camera_center = AWAY
	var reference = battle()
	for i in 3:
		game.advance_tick()
		reference.step()
	await draw_at(AWAY)
	check(game.combat_focus_tick >= 31 and game.sim.damage_done[0] > 0, "offscreen combat and camera follow")
	check(game.effects.is_empty() and probe.poses.is_empty() and probe.drawn.is_empty(), "distant rifles sleep")
	await draw_at(CENTER)
	check(probe.drawn.has(game.sim.units[0].id) and probe.drawn.has(game.sim.units[1].id), "jump back without a tick")
	check(probe.poses.get(game.sim.units[0].id, {}).get("state") == "fire" and game.effects.is_empty(),
			"restore the current firing pose without replaying the old shot")
	game.advance_tick()
	reference.step()
	check(probe.poses.size() == 2, "visible poses resume")
	game.camera_center = AWAY
	game.advance_tick()
	reference.step()
	check(probe.poses.is_empty(), "poses released on leaving")
	check(game.sim.units == reference.units and game.sim.damage_done == reference.damage_done
			and game.sim.projectiles == reference.projectiles, "camera changes do not alter combat")
	var soldier = game.sim.units[0]
	soldier.attack_rate = 1.5
	soldier.attack_phase = "idle"
	soldier.cooldown = 0.0
	soldier.prev = soldier.pos
	await draw_at(CENTER)
	check(probe.poses[soldier.id].state == "idle", "expired firing cycle does not restart on return")
	check_bounds()
	check_offscreen_launch()
	await check_roach_buffer()
	await check_heavy_ground()
	game.queue_free()
	await process_frame
	if not failures:print("PASS: camera culling and combat equivalence")
	quit(1 if failures else 0)

func check_bounds() -> void:
	game.camera_center = CENTER
	var right := Vector2(game._camera_rect().end.x, CENTER.y)
	var band: Dictionary = game.sim.spawn_unit(0, "rifle", right + Vector2(2.45, 0))
	game.sim.spawn_unit(0, "rifle", right + Vector2(8, 0))
	var moving: Dictionary = game.sim.spawn_unit(0, "rifle", right + Vector2(9, 0))
	moving.prev = CENTER
	var caster: Dictionary = game.sim.spawn_unit(0, "adept", AWAY)
	caster.shade_previous = CENTER
	caster.shade_position = CENTER + Vector2.RIGHT
	check(game.view_units() == [game.sim.units[0], game.sim.units[1], band, moving, caster],
			"preload band, interpolation and projection preserve unit order")
	check(not probe.poses.has(band.id), "outer band has no active rifle pose")
	check(not game.BattleView.line_in_view(Rect2(0,0,20,10), Vector2(-2,8), Vector2(2,14)),
			"diagonal misses view despite bounding box overlap")
	var far := right + Vector2(8, 0)
	check(game.effect_in_view({"type":"line_attack", "from":AWAY, "to":far, "half_width":0.5}),
			"line crosses view with both ends outside")
	check(not game.effect_in_view({"type":"attack", "from":AWAY, "to":AWAY + Vector2.RIGHT}),
			"offscreen attack rejected")
	var edge := right + Vector2(4, 0)
	check(game.effect_in_view({"type":"area_impact", "from":edge, "to":edge, "radius":5.0}),
			"offscreen impact reaches view")
	var roach: Dictionary = game.sim.spawn_unit(0, "roach", CENTER)
	var defender: Dictionary = game.sim.spawn_unit(0, "liberator", right + Vector2(11, 0))
	defender.defender_direction = Vector2.LEFT
	check(game.view_model_units().has(roach) and not game.view_model_units().has(defender),
			"only nearby models are prepared")
	check(game.view_area_sources().has(defender), "distant Liberator sector can still overlap view")
	game.camera_zoom = 1.0
	check(game.view_units() == game.sim.units and game.view_model_units().has(defender),
			"overview refreshes all candidates without ticking")

func check_roach_buffer() -> void:
	game.medivac_visual.reset()
	game.sim = Sim.new(42, {"races":["zerg","terran"], "structures":false})
	game.sim.revealed = true
	game.sim.tick = 30
	game._set_camera_scale(48.0)
	var roach: Dictionary = game.sim.spawn_unit(0, "roach", CENTER)
	roach.burrowed = true
	roach.burrow_phase = "buried"
	game.sim._build_buckets()
	var layer = game.medivac_visual.swarm_units
	var edge := CENTER - Vector2(game._camera_rect().size.x * 0.5 + 2.0, 0.0)
	await draw_at(edge)
	check(layer.entries.has(roach.id) and not layer.has_model(roach.id) and not layer.active(),
			"preloaded underground rig keeps the 3D viewport asleep")
	if not layer.entries.has(roach.id):
		return
	var warmed = layer.entries[roach.id].actor
	await draw_at(CENTER)
	check(layer.has_model(roach.id) and layer.entries[roach.id].actor == warmed
			and layer.entries[roach.id].soil.visible, "reuse preloaded rig with 3D soil")
	await draw_at(edge)
	check(not layer.active() and not layer.entries[roach.id].soil.visible, "suspend soil in outer band")
	await draw_at(AWAY)
	check(layer.entries.is_empty() and not layer.active(), "release distant rig")
	game.sim.tick += 1
	roach.pos += Vector2.DOWN
	layer.observe([], {}, game) # 低帧率补两步，中间没有绘制。
	game.sim.tick += 1
	roach.prev = roach.pos
	await draw_at(CENTER)
	check(layer.has_model(roach.id) and layer.entries[roach.id].soil.visible
			and is_equal_approx(layer.entries[roach.id].heading, PI * 0.5),
			"resume at last underground movement heading without replay")

func check_offscreen_launch() -> void:
	game._set_camera_scale(48.0)
	var sim = game.sim
	game.camera_center = AWAY
	var shooter = sim.spawn_unit(0, "liberator", CENTER)
	shooter.siege_state = "deployed"
	var victim = sim.units[1]
	sim._build_buckets()
	var launch := {"type":"attack", "kind":"liberator", "team":0, "mode":"defender_cannon",
			"source_id":shooter.id, "target_id":victim.id, "time":1.0, "strike":0,
			"from":CENTER, "to":victim.pos, "projectile":true}
	var shot := {"kind":"liberator", "source_id":shooter.id, "weapon":{"id":launch.mode},
			"target_id":victim.id, "launch_time":1.0, "impact_time":1.5, "strike":0}
	sim.projectiles.append(shot)
	game.view_units()
	check(game._presentation_events([launch]).size() == 1, "offscreen launch keeps detection record")
	var layer = game.medivac_visual.liberators
	layer.event(launch, {}, game, 1.0)
	shooter.siege_state = "mobile"
	game.camera_center = CENTER
	check(layer.shots.is_empty() and layer.show_native_projectile(shot, game),
			"missile remains visible after offscreen launch and fold")

func check_heavy_ground() -> void:
	game.medivac_visual.reset()
	game.sim = Sim.new(42, {"races":["terran","zerg"], "structures":false, "first_wave_seconds":1000.0})
	game.sim.revealed = true
	game.sim.tick = 100
	game.camera_center = CENTER
	game._set_camera_scale(48.0)
	var edge := Vector2(game._camera_rect().position.x, CENTER.y)
	var origin := edge + Vector2.LEFT * 4.0
	var herc: Dictionary = game.sim.spawn_unit(0, "herc", origin)
	game.sim.spawn_unit(1, "ultralisk", edge + Vector2.RIGHT * 4.0)
	var layer = game.medivac_visual.heavy_ground
	game.advance_tick()
	await draw_at(CENTER)
	check(game._camera_rect().has_point(herc.pos) and layer.has_model(herc.id)
			and layer.entries[herc.id].pos.is_equal_approx(origin),
			"incoming HERC grapple starts at the offscreen launch point")
	var strikes := 0
	await draw_at(AWAY)
	for i in 24:
		game.advance_tick()
		for event in game.sim.events:
			if event.type == "attack" and event.get("source_id") == herc.id:
				strikes += 1
		if strikes > 0:
			break
	check(strikes == 1 and layer._next.get(herc.id) == 1 and not layer.active(),
			"offscreen strike advances HERC variant without waking the viewport")
