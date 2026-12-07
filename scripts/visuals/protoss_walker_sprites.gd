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

# The far-camera stalker keeps its four-foot base while aiming its upper rig.
# Both layers use the same 80 px camera and ground anchor as the full model.
const STALKER_PARTS := "res://assets/units/stalker/articulation.png"
const STALKER_PORTS := "res://data/stalker_firing_ports.json"
const STALKER_MOUNTS := "res://data/stalker_gait_mounts.json"
const PARTS_WIDTH := 2048
const LEGS_PER_HEADING := 25 # stance, eight walk phases, eight landing, eight planted
const UPPER_CELL := 58
const UPPER_ORIGIN := Vector2i(11, 3)
const SHOT_SAMPLES := 6
const UPPER_PER_AIM := 1 + 2 * SHOT_SAMPLES
static var _parts: Texture2D
static var _mounts: Array = []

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

static func leg_region(direction: int, gait: int) -> Rect2i:
	var index := direction * LEGS_PER_HEADING + gait
	var count := floori(float(PARTS_WIDTH) / CELL)
	return Rect2i(Vector2i(index % count, floori(float(index) / count)) * CELL, Vector2i.ONE * CELL)

static func upper_region(direction: int, aim: int, slot: int) -> Rect2i:
	var index := (direction * DIRECTIONS + aim) * UPPER_PER_AIM + slot
	var count := floori(float(PARTS_WIDTH) / UPPER_CELL)
	var first_row := leg_region(DIRECTIONS - 1, LEGS_PER_HEADING - 1).end.y
	return Rect2i(Vector2i(index % count, floori(float(index) / count)) * UPPER_CELL + Vector2i(0, first_row), Vector2i.ONE * UPPER_CELL)

static func _stalker_gait(action: StringName, phase: float, settle_age: float) -> int:
	var step := clampi(floori(phase * 8), 0, 7)
	if action == &"move":
		return 1 + step
	if action == &"settle":
		if settle_age < 0.02:
			return 1 + step
		return (9 if settle_age < 0.07 else 17) + step
	return 0

# Coordinates are in battlefield footprints, matching the projectile sockets.
static func stalker_mount(heading: float, action: StringName, phase: float, settle_age: float = 0.1) -> Transform2D:
	var gait := _stalker_gait(action, phase, settle_age)
	if gait == 0:
		return Transform2D.IDENTITY
	if _mounts.is_empty():
		_mounts = JSON.parse_string(FileAccess.get_file_as_string(STALKER_MOUNTS))
	var direction := posmod(roundi(heading * DIRECTIONS / TAU), DIRECTIONS)
	var m: Array = _mounts[direction][gait]
	return Transform2D(Vector2(m[0], m[1]), Vector2(m[2], m[3]), Vector2(m[4], m[5]))

static func draw_stalker(canvas: CanvasItem, center: Vector2, diameter: float, alpha: float,
		heading: float, action: StringName, phase: float, aim_heading: float,
		shot_side: int = -1, shot_phase: float = 0.0, settle_age: float = 0.1) -> void:
	if _parts == null:
		_parts = load(STALKER_PARTS) as Texture2D
	var direction := posmod(roundi(heading * DIRECTIONS / TAU), DIRECTIONS)
	var aim := posmod(roundi(aim_heading * DIRECTIONS / TAU), DIRECTIONS)
	if direction == aim and shot_side < 0 and action == &"move":
		draw(canvas, center, diameter, alpha, "stalker", heading, action, phase)
		return
	var gait := _stalker_gait(action, phase, settle_age)
	var slot := 0
	if shot_side >= 0:
		slot = 1 + shot_side * SHOT_SAMPLES + clampi(floori(shot_phase * SHOT_SAMPLES), 0, SHOT_SAMPLES - 1)
	var scale_px := diameter * span("stalker", &"idle") / CELL
	var origin := center - Vector2.ONE * (CELL * scale_px * 0.5)
	var modulation := Color(Color.WHITE, alpha)
	canvas.draw_texture_rect_region(_parts, Rect2(origin, Vector2.ONE * CELL * scale_px), leg_region(direction, gait), modulation)
	var mount := stalker_mount(heading, action, phase, settle_age)
	mount.origin = center + mount.origin * diameter
	canvas.draw_set_transform_matrix(mount)
	var upper := Rect2((Vector2(UPPER_ORIGIN) - Vector2.ONE * CELL * 0.5) * scale_px, Vector2.ONE * UPPER_CELL * scale_px)
	canvas.draw_texture_rect_region(_parts, upper, upper_region(direction, aim, slot), modulation)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
