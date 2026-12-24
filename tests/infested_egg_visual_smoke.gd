## 用共享战场视口检查感染虫卵。运行前须导入模型资源。
extends "res://tests/medivac_visual_smoke.gd"

class CloseView:
	var scale := 24.0
	func viewport_size() -> Vector2: return Vector2(100,50)*scale
	func point(p: Vector2) -> Vector2: return p*scale
	func pixels(value: float) -> float: return value*scale

func run() -> void:
	var game := FakeGame.new()
	var view := CloseView.new()
	var visual := Visual.new()
	visual.game = game
	root.add_child(visual)
	var caster := {"id":1,"kind":"infestor","team":0,"pos":Vector2(20,20),"prev":Vector2(20,20)}
	var egg := {"kind":"infested_terran","owner_id":1,"team":0,"pos":caster.pos,"laid_tick":1,"hatch_tick":21}
	game.sim.spawn_queue = [egg]
	game.sim.by_id = {1:caster}
	game.sim.units = [caster]
	game.sim.tick = 11
	visual.sync(view,.016)
	var eggs = visual.eggs
	if not eggs.active() or eggs.items.size() != 1 or eggs.batch == null:
		printerr("Missing visible egg model")
		quit(1)
		return
	check(eggs.batch.multimesh.use_colors,
			"preserve the shell's vertex colors on Compatibility")
	var anchor: Vector2 = eggs.items[0].pos
	check(is_equal_approx(eggs.items[0].fraction,10.5/20.),"egg uses simulation tick and interpolation")
	caster.pos += Vector2(4,0)
	visual.sync(view,.016)
	check(eggs.items[0].pos == anchor,"egg stays at the laying site")
	var pose: Transform3D = eggs.batch.multimesh.get_instance_transform(0)
	game.paused = true
	visual.sync(view,.08)
	check(eggs.batch.multimesh.get_instance_transform(0) == pose,"pause freezes the egg")
	game.paused = false
	game.sim.units.clear()
	game.sim.by_id.clear()
	visual.sync(view,.016)
	check(eggs.active() and visual.viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
			"friendly egg keeps the viewport active after its caster dies")
	view.scale = 8.
	visual.sync(view,.016)
	check(not eggs.active() and eggs.batch.multimesh.visible_instance_count == 0,"overview hides eggs")
	view.scale = 24.
	caster.team = 1
	egg.team = 1
	game.sim.by_id = {1:caster}
	game.sim.units = [caster]
	visual.sync(view,.016)
	check(not eggs.active(),"unrevealed team hides eggs")
	game.hidden = false
	visual.sync(view,.016)
	check(eggs.active(),"visible enemy caster reveals egg")
	caster.cloaked = true
	visual.sync(view,.016)
	check(not eggs.active(),"undetected enemy hides egg")
	caster.detected = true
	visual.sync(view,.016)
	check(eggs.active(),"detection restores egg")
	game.sim.units.clear()
	game.sim.by_id.clear()
	visual.sync(view,.016)
	check(not eggs.active(),"missing enemy caster hides egg")
	egg.team = 0
	game.sim.tick = 20
	visual.sync(view,.016)
	check(eggs.active(),"friendly egg remains until hatch")
	game.sim.tick = 21
	game.sim.spawn_queue.clear()
	visual.sync(view,.016)
	check(not eggs.active() and eggs.items.is_empty() and eggs.batch.multimesh.visible_instance_count == 0,
			"hatching removes the egg in the same frame")
	game.sim.tick = 22
	game.sim.spawn_queue = [egg]
	visual.sync(view,.016)
	check(not eggs.active(),"do not revive an expired egg")
	egg.laid_tick = 22
	egg.hatch_tick = 42
	visual.sync(view,.016)
	check(eggs.active() and eggs.items[0].fraction < .05,"new egg starts a fresh incubation")
	visual.reset()
	check(not eggs.active() and eggs.items.is_empty(),"reset clears eggs")
	visual.queue_free()
	quit(1 if failures > 0 else 0)
