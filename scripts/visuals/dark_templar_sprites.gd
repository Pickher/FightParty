extends RefCounted
## Each row of poses shares the live actor's ground anchor and screen heading.
const PATH := "res://assets/units/dark_templar/battle_atlas.png"
const ATTACK_PATH := "res://assets/units/dark_templar/battle_attacks.png"
const ATTACK_ACTIONS := [&"prepare", &"attack"]
const CELL := 92
const COLUMNS := 22
const BEARINGS := 8
# (first pose, frame count) for each bearing.
const CLIPS := {
	&"idle": Vector2i(0, 4), &"move": Vector2i(4, 10), &"prepare": Vector2i(14, 5),
	&"attack": Vector2i(19, 19), &"blink": Vector2i(38, 9), &"death": Vector2i(47, 13),
}
const CUT_POSES := CLIPS[&"prepare"].y + CLIPS[&"attack"].y
# The forward cut covers more ground than the longer recovery. Give it ten
# frame intervals so the two ends of the scythe read as one continuous sweep.
const SWEEP_END := 0.4
const SWEEP_FRAME := 10
static var _sheet: Texture2D
static var _attacks: Texture2D

static func span(action: StringName) -> float:
	match action:
		&"prepare", &"attack":
			return 3.90
		&"blink", &"death":
			return 3.30
		_:
			return 2.85

static func tile(bearing: int, pose: int, style: int = 0) -> Rect2i:
	# Each extra cut has just the two contiguous attack clips, starting at frame zero.
	if style > 0:
		pose += (style - 1) * CUT_POSES - CLIPS[&"prepare"].x
	var index := pose * BEARINGS + bearing
	return Rect2i(Vector2i(index % COLUMNS, floori(float(index) / COLUMNS)) * CELL, Vector2i.ONE * CELL)

static func sample_phase(action: StringName, frame: int) -> float:
	var count: int = CLIPS[action].y
	if action in [&"idle", &"move"]:
		return float(frame) / count
	if action == &"attack":
		if frame <= SWEEP_FRAME:
			return remap(frame, 0, SWEEP_FRAME, 0.0, SWEEP_END)
		return remap(frame, SWEEP_FRAME, count - 1, SWEEP_END, 1.0)
	return float(frame) / (count - 1)

static func frame_at(action: StringName, phase: float) -> int:
	var count: int = CLIPS[action].y
	if action in [&"idle", &"move"]:
		return floori(fposmod(phase, 1.0) * count)
	var t := clampf(phase, 0.0, 1.0)
	if action == &"attack":
		if t <= SWEEP_END:
			return roundi(remap(t, 0.0, SWEEP_END, 0, SWEEP_FRAME))
		return roundi(remap(t, SWEEP_END, 1.0, SWEEP_FRAME, count - 1))
	return roundi(t * (count - 1))

static func draw(canvas: CanvasItem, center: Vector2, diameter: float, opacity: float,
		heading: float, action: StringName, phase: float, style: int = 0) -> void:
	if style > 0 and action in ATTACK_ACTIONS:
		if _attacks == null:
			_attacks = load(ATTACK_PATH) as Texture2D
	else:
		style = 0
		if _sheet == null:
			_sheet = load(PATH) as Texture2D
	var bearing := posmod(roundi(heading * BEARINGS / TAU), BEARINGS)
	var pose: int = CLIPS[action].x + frame_at(action, phase)
	var size := Vector2.ONE * diameter * span(action)
	canvas.draw_texture_rect_region(_attacks if style > 0 else _sheet, Rect2(center - size * 0.5, size),
		tile(bearing, pose, style), Color(Color.WHITE, opacity))
