extends SceneTree
## Hand-authored display snapshots only. No battle or attack service is started.
const Layer = preload("res://scripts/visuals/piercer_layer.gd")
const ORIGIN := Vector2(6, 8)
const KEY := Vector3i(1, 95, 0)

class Display:
	var area := Rect2(0, 0, 40, 24)
	var sim := {"tick":0, "rules":{"tick_rate":20}, "finished":false, "revealed":true,
		"units":[], "by_id":{}, "attack_waves":[], "attack_sequences":[],
		"catalog":{"piercer":{"size":[1, 1], "layer":"ground",
			"skills":{"deployment":{"deploy_seconds":1.5, "pack_seconds":0.75}}}}}
	func _hidden_team(team: int) -> bool:
		return team != 0 and not sim.revealed
	func _unit_visible(unit: Dictionary, _require_revealed: bool = true) -> bool:
		return not _hidden_team(unit.team)
	func _camera_rect() -> Rect2:
		return area
	func point(p: Vector2) -> Vector2:
		return (p - area.position) * 20.0
	func pixels(distance: float) -> float:
		return distance * 20.0

var layer := Layer.new()
var display := Display.new()
var unit := {"id":1, "kind":"piercer", "team":0, "pos":ORIGIN, "prev":ORIGIN, "hp":190,
	"siege_state":"mobile", "siege_until_tick":0, "attack_phase":"idle", "attack_phase_left":0.0,
	"attack_rate":1.0, "attack_target_id":0, "locked_target_id":0, "engage_id":0}
var before := {}
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)

func _frame(tick: int, events: Array = []) -> void:
	var dt := minf((tick - display.sim.tick) / 20.0, 0.1)
	display.sim.tick = tick
	layer.observe(events, before, display)
	layer.sync(display.sim.units, display, display, dt, 1.0)
	before = display.sim.by_id.duplicate(true)

func _walk_and_dig() -> void:
	unit.pos += Vector2(0.2, 0)
	_frame(2)
	var entry: Dictionary = layer.entries[1]
	_check(entry.distance > 0.0 and entry.depth == 0.0, "Surface stride follows displacement")
	var distance: float = entry.distance
	layer.sync(display.sim.units, display, display, 0.0, 1.0)
	_check(entry.distance == distance, "Paused frame does not advance the stride")
	unit.prev = unit.pos
	unit.siege_state = "deploying"
	unit.siege_until_tick = 33
	_frame(3)
	_frame(15)
	_check(is_equal_approx(entry.depth, 0.4), "Deployment follows the native clock")
	unit.siege_state = "packing"
	unit.siege_until_tick = 31
	_frame(16)
	_frame(22)
	_check(entry.depth > 0.0 and entry.depth < 0.4, "Interrupted dig emerges from partial depth")
	unit.siege_state = "mobile"
	_frame(31)
	_check(entry.depth == 0.0, "Return to the surface")
	unit.siege_state = "deploying"
	unit.siege_until_tick = 90
	_frame(60)
	unit.siege_state = "deployed"
	unit.attack_phase = "firing"
	unit.attack_phase_left = 0.21
	_frame(90)
	_check(entry.depth == 1.0, "Fully buried before the attack")

func _strike() -> void:
	unit.attack_phase = "idle"
	unit.attack_phase_left = 0.0
	var wave := {"source_id":1, "team":0, "kind":"piercer", "effect":"spike", "born":95, "strike":0,
		"origin":unit.pos, "source":unit.pos, "direction":Vector2.RIGHT, "launch_offset":0.01,
		"length":9.0, "speed":18.5714, "half_width":0.5}
	wave.distance = 0.04 * wave.speed
	var segment := {"type":"line_attack", "kind":"piercer", "team":0, "effect":"spike", "half_width":0.5,
		"source":unit.pos, "from":unit.pos, "to":unit.pos + Vector2.RIGHT * wave.distance}
	display.sim.attack_waves.append(wave)
	var original := wave.duplicate(true)
	_frame(95, [segment])
	_check(wave == original and layer.owns_segment(segment), "Replace the native line without editing its wave")
	_check(layer.shots.has(KEY), "Register the visible wave once")
	if not layer.shots.has(KEY):
		return
	var node = layer.shots[KEY].node
	display.sim.units.clear()
	display.sim.by_id.clear()
	wave.distance = 0.09 * wave.speed
	_frame(96, [{"type":"death", "kind":"piercer", "team":0, "id":1, "pos":unit.pos}])
	_check(not layer.has_model(1) and layer.entries[1].dead and layer.entries[1].depth == 1.0,
		"Death keeps the last buried pose")
	_check(layer.shots.size() == 1 and layer.shots[KEY].node == node and node.visible,
		"Independent wave survives its launcher")
	display.area.position = Vector2(50, 0)
	_frame(97)
	_check(not layer.active() and not layer.owns_segment(segment), "Cull the trail outside the camera")
	display.area.position = Vector2(10, 0)
	wave.distance = 0.44 * wave.speed
	_frame(103)
	node = layer.shots[KEY].node
	_check(node != null and node.visible and not layer.has_model(1), "A trail can enter the camera without its launcher")
	segment.from = unit.pos + Vector2.RIGHT * wave.distance
	wave.distance = wave.length
	segment.to = unit.pos + Vector2.RIGHT * wave.length
	display.sim.attack_waves.clear()
	_frame(104, [segment])
	_check(node.visible and layer.owns_segment(segment), "Keep the last segment covered during the dust tail")
	segment.kind = "colossus"
	_check(not layer.owns_segment(segment), "Leave unrelated attacks alone")
	_frame(140)
	_check(not layer.active() and layer.entries.is_empty() and layer.shots.is_empty(), "Reclaim remains and spikes")

func _run() -> void:
	layer.scene = Node3D.new()
	root.add_child(layer.scene)
	display.sim.units = [unit]
	display.sim.by_id = {1:unit}
	_frame(1)
	_check(layer.has_model(1), "Visible piercer gets a model")
	if layer.has_model(1):
		_walk_and_dig()
		_strike()
	display.area.position = Vector2.ZERO
	display.sim.revealed = false
	unit.team = 1
	display.sim.units = [unit]
	_frame(141)
	_check(not layer.has_model(1), "Do not expose unrevealed units")
	layer.reset()
	layer.scene.free()
	print("Piercer layer failures: ", failures)
	quit(1 if failures else 0)
