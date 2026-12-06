extends RefCounted
## The battle camera and all eight headings are baked in world space.
const CELL := 80
const DIRECTIONS := 8
const LIVE_SPAN := 1.90
const CHARGE_SPAN := 2.55
const SLASH_SPAN := 2.85
const WRECK_SPAN := 3.80
# First cell and number of samples within one heading.
const CLIPS := {
	&"idle": Vector2i(0, 1), &"move": Vector2i(1, 8), &"attack": Vector2i(9, 12),
	&"skill": Vector2i(21, 8), &"death": Vector2i(29, 11),
}
const SECOND_WEAPON := Vector2i(40, 12)
const PREPARE := Vector2i(52, 8)
const SINGLE_STRIKE := Vector2i(60, 12)
const PATHS := {
	"vanguard": "res://assets/units/vanguard/actions.png",
	"stalker": "res://assets/units/stalker/actions.png",
}
static var _sheets: Dictionary = {}

static func heading_cells(kind: String) -> int:
	return SECOND_WEAPON.x + SECOND_WEAPON.y if kind == "stalker" else SINGLE_STRIKE.x + SINGLE_STRIKE.y

static func columns(kind: String) -> int:
	return 24 if kind == "vanguard" else 20

static func clip_range(action: StringName) -> Vector2i:
	if action == &"attack_alt":
		return SECOND_WEAPON
	if action == &"prepare":
		return PREPARE
	if action == &"attack_single":
		return SINGLE_STRIKE
	return CLIPS.get(action, CLIPS[&"idle"])

static func tile(kind: String, direction: int, frame: int) -> Vector2i:
	var index := direction * heading_cells(kind) + frame
	var width := columns(kind)
	return Vector2i(index % width, floori(float(index) / width))

static func span(kind: String, action: StringName) -> float:
	if action == &"death":
		return WRECK_SPAN
	if kind == "stalker":
		return 2.20
	if kind == "vanguard":
		if action in [&"prepare", &"attack", &"attack_alt", &"attack_single"]:
			return SLASH_SPAN
		if action == &"skill":
			return CHARGE_SPAN
	return LIVE_SPAN

static func draw(canvas: CanvasItem, center: Vector2, diameter: float, alpha: float,
		kind: String, heading: float, action: StringName, phase: float) -> void:
	if not _sheets.has(kind):
		_sheets[kind] = load(PATHS[kind])
	var sheet := _sheets[kind] as Texture2D
	var direction := posmod(roundi(heading * DIRECTIONS / TAU), DIRECTIONS)
	if kind == "vanguard" and action == &"attack":
		# The combat event maps each native contact to half the attack phase.
		if phase >= 0.5:
			action = &"attack_alt"
			phase = phase * 2.0 - 1.0
		else:
			phase *= 2.0
	var clip := clip_range(action)
	var index := clampi(floori(phase * clip.y), 0, clip.y - 1)
	var source := Rect2i(tile(kind, direction, clip.x + index) * CELL, Vector2i.ONE * CELL)
	var size := Vector2.ONE * diameter * span(kind, action)
	canvas.draw_texture_rect_region(sheet, Rect2(center - size * 0.5, size), source, Color(Color.WHITE, alpha))
