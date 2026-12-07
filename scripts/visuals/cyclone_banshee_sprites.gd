extends RefCounted
## Eight overhead bearings. The Cyclone's chassis and turret may face independently.
const ROOT := "res://assets/units/"
static var _sheets: Dictionary = {}
static var _ports: Dictionary = {}
const DIRECTIONS := 8
const PHASES := 4
const CELL := 96
const COLUMNS := 16
const SPAN := 1.75  # One square covers this many gameplay diameters.

static func _sheet(kind: String) -> Texture2D:
	if not _sheets.has(kind):
		_sheets[kind] = load(ROOT + kind + "/battle_atlas.png")
	return _sheets[kind]

static func _sockets(kind: String) -> Resource:
	if not _ports.has(kind):
		_ports[kind] = load(ROOT + kind + "/battle_ports.tres")
	return _ports[kind]

static func _bearing(angle: float) -> int:
	return posmod(roundi(angle * DIRECTIONS / TAU), DIRECTIONS)

static func _tile(canvas: CanvasItem, sheet: Texture2D, center: Vector2, diameter: float, direction: int, row: int, alpha: float) -> void:
	var index := row * DIRECTIONS + direction
	var origin := Vector2i(index % COLUMNS, floori(float(index) / COLUMNS)) * CELL
	var size := Vector2.ONE * diameter * SPAN
	canvas.draw_texture_rect_region(sheet, Rect2(center - size / 2.0, size),
		Rect2(origin, Vector2i.ONE * CELL), Color(Color.WHITE, alpha))

static func draw_unit(canvas: CanvasItem, kind: String, center: Vector2, diameter: float, heading: float, aim_heading: float,
		travel_phase: float, shot_age: float = INF, side: int = 0, alpha: float = 1.0, mode: String = "", moving: bool = false) -> void:
	var body := _bearing(heading)
	var phase := posmod(floori(travel_phase * PHASES), PHASES)
	var shot := 0
	if shot_age >= 0.0 and shot_age < 0.12:
		shot = 1 + 2 * posmod(side, 2) + int(shot_age >= 0.055)
	if kind == "banshee":
		# Each movement phase has a neutral pose and two stages for either rack.
		var row := (int(moving) * PHASES + phase) * 5 + shot
		_tile(canvas, _sheet(kind), center, diameter, body, row, alpha)
		return
	var gun := _bearing(aim_heading) if is_finite(aim_heading) else body
	var pivots: PackedVector2Array = _sockets(kind).get_meta("pivots")
	_tile(canvas, _sheet(kind), center, diameter, body, phase, alpha)
	if shot != 0 and mode == "typhoon_air":
		shot += 4
	var mount := center + diameter * (pivots[body] - pivots[gun])
	_tile(canvas, _sheet(kind), mount, diameter, gun, PHASES + shot, alpha)

static func muzzle_offset(kind: String, heading: float, aim_heading: float, mode: String, side: int, moving: bool = false) -> Vector2:
	var body := _bearing(heading)
	var port := posmod(side, 2)
	if kind == "banshee":
		var rails: PackedVector2Array = _sockets(kind).get_meta("backlash_rockets")
		return rails[2 * body + port + int(moving) * DIRECTIONS * 2]
	var gun := _bearing(aim_heading) if is_finite(aim_heading) else body
	var pivots: PackedVector2Array = _sockets(kind).get_meta("pivots")
	var ports: PackedVector2Array = _sockets(kind).get_meta("typhoon_air" if mode == "typhoon_air" else "rapid_pod")
	return pivots[body] - pivots[gun] + ports[2 * gun + port]
