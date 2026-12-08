extends RefCounted
## Pose and muzzle use the same tile so the shot leaves the rifle at every bearing.
const ATLAS := "res://assets/units/ghost/battle_atlas.png"
const SOCKETS := "res://assets/units/ghost/battle_ports.tres"
const CELL := 72
const COLUMNS := 28
const SPAN := 2.90
const HEADINGS := 8
const WALK_FRAMES := 8
const AIM_FRAMES := 4
const FIRE_TIMES := [0.0, 0.045, 0.105, 0.16, 0.24]
const FIRE_END := 0.32
const WALK := 1
const AIM := WALK + WALK_FRAMES
const SHOT := AIM + AIM_FRAMES
const FIRE_FRAMES := 5
const BRACED_SHOT := SHOT + FIRE_FRAMES
const POSES := BRACED_SHOT + FIRE_FRAMES
const CLOAK_STAGES := 4
static var _sheet: Texture2D
static var _muzzles: PackedVector2Array

static func _pose(phase: float, moving: bool, aiming: float, shot_age: float) -> int:
	if shot_age >= 0.0 and shot_age < FIRE_END:
		var index := 0
		for i in range(1, FIRE_TIMES.size()):
			if shot_age < (FIRE_TIMES[i - 1] + FIRE_TIMES[i]) * 0.5:
				break
			index = i
		return (BRACED_SHOT if aiming >= 0.5 else SHOT) + index
	var aim_frame := roundi(clampf(aiming, 0.0, 1.0) * AIM_FRAMES)
	if aim_frame > 0:
		return AIM + aim_frame - 1
	if moving:
		return WALK + posmod(floori(phase * WALK_FRAMES), WALK_FRAMES)
	return 0

static func _index(heading: float, pose: int) -> int:
	var bearing := posmod(roundi(heading * HEADINGS / TAU), HEADINGS)
	return pose * HEADINGS + bearing

static func tile(index: int) -> Vector2i:
	return Vector2i(index % COLUMNS, floori(float(index) / COLUMNS)) * CELL

static func draw(canvas: CanvasItem, center: Vector2, diameter: float, heading: float,
		gait_phase: float, moving: bool, aiming: float = 0.0, recoil_age: float = INF,
		cloak: float = 0.0, alpha: float = 1.0) -> void:
	if _sheet == null:
		_sheet = load(ATLAS)
	var index := _index(heading, _pose(gait_phase, moving, aiming, recoil_age))
	var size := Vector2.ONE * diameter * SPAN
	var rect := Rect2(center - size * 0.5, size)
	var stage := clampf(cloak, 0.0, 1.0) * (CLOAK_STAGES - 1)
	var row := floori(stage)
	var blend := stage - row
	index += row * HEADINGS * POSES
	var region := Rect2i(tile(index), Vector2i.ONE * CELL)
	canvas.draw_texture_rect_region(_sheet, rect, region, Color(Color.WHITE, alpha * (1.0 - blend)))
	if blend > 0.0:
		region.position = tile(index + HEADINGS * POSES)
		canvas.draw_texture_rect_region(_sheet, rect, region, Color(Color.WHITE, alpha * blend))

static func muzzle_offset(heading: float, gait_phase: float = 0.0, moving: bool = false,
		aiming: float = 0.0, recoil_age: float = INF) -> Vector2:
	if _muzzles.is_empty():
		var sockets: Resource = load(SOCKETS)
		_muzzles = sockets.get_meta("muzzles")
	return _muzzles[_index(heading, _pose(gait_phase, moving, aiming, recoil_age))]
