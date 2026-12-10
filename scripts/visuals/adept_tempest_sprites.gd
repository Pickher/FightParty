extends RefCounted
## Eight views from the battle camera. Ports share the model pose of the release frame.
const ROOT := "res://assets/units/"
const CELL := 80
const COLUMNS := 24
const BEARINGS := 8
# Each pair is (first pose, sample count) within a single bearing.
const ADEPT := {
	&"idle": Vector2i(0, 4), &"move": Vector2i(4, 8), &"prepare": Vector2i(12, 5),
	&"attack": Vector2i(17, 9), &"cast": Vector2i(26, 9), &"shade": Vector2i(35, 8),
	&"death": Vector2i(43, 12),
}
const TEMPEST := {
	&"idle": Vector2i(0, 6), &"move": Vector2i(6, 8), &"turn_left": Vector2i(14, 5),
	&"turn_right": Vector2i(19, 5), &"attack": Vector2i(24, 15), &"death": Vector2i(39, 12),
}
# The core is gone by the third wreck frame. Only the first two poses need
# variants for ships caught before their replacement core has finished growing.
const EARLY_WRECK_FRAMES := 2
const RECHARGE_STAGES := 4

static var _sheets: Dictionary = {}
static var _ports: Dictionary = {}

static func clips(kind: String) -> Dictionary:
	return ADEPT if kind == "adept" else TEMPEST

static func span(kind: String, action: StringName) -> float:
	if kind == "adept":
		return 2.45
	return 3.20 if action == &"death" else 1.55

static func cyclic(action: StringName) -> bool:
	return action in [&"idle", &"move", &"shade"]

static func tile(bearing: int, pose: int) -> Rect2i:
	var index := pose * BEARINGS + bearing
	return Rect2i(Vector2i(index % COLUMNS, floori(float(index) / COLUMNS)) * CELL, Vector2i.ONE * CELL)

static func _bearing(heading: float) -> int:
	return posmod(roundi(heading * BEARINGS / TAU), BEARINGS)

static func draw(canvas: CanvasItem, center: Vector2, diameter: float, kind: String,
		heading: float, action: StringName, phase: float, opacity: float = 1.0, recharge_at_death: float = 1.0) -> void:
	if not _sheets.has(kind):
		_sheets[kind] = load(ROOT + kind + "/battle_atlas.png")
	var sheet := _sheets[kind] as Texture2D
	var actions := clips(kind)
	var clip: Vector2i = actions.get(action, actions[&"idle"])
	var frame := floori(fposmod(phase, 1.0) * clip.y) if cyclic(action) else roundi(clampf(phase, 0.0, 1.0) * (clip.y - 1))
	var pose := clip.x + frame
	if kind == "tempest" and action == &"death" and frame < EARLY_WRECK_FRAMES:
		var stage := roundi(clampf(recharge_at_death, 0.0, 1.0) * RECHARGE_STAGES)
		if stage < RECHARGE_STAGES:
			pose = clip.x + clip.y + stage * EARLY_WRECK_FRAMES + frame
	var size := Vector2.ONE * diameter * span(kind, action)
	canvas.draw_texture_rect_region(sheet, Rect2(center - size * 0.5, size),
		tile(_bearing(heading), pose), Color(Color.WHITE, opacity))

static func socket(kind: String, heading: float) -> Transform2D:
	if not _ports.has(kind):
		_ports[kind] = load(ROOT + kind + "/battle_ports.tres")
	var resource := _ports[kind] as Resource
	var offsets: PackedVector2Array = resource.get_meta("offsets")
	var axes: PackedVector2Array = resource.get_meta("axes")
	var direction := _bearing(heading)
	return Transform2D(axes[direction].angle(), offsets[direction])
