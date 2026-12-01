extends RefCounted
## The map, fine soil and tactical grid share the same world-space origin.
const GROUND = preload("res://assets/maps/dry_basin/ground.webp")
const DETAIL = preload("res://assets/maps/dry_basin/detail.png")
const SURROUND = preload("res://assets/maps/dry_basin/surround.png")
const DETAIL_CELLS := 4.5
const SURROUND_PIXELS := 192.0

# Each texture specifies its sampling locally so terrain never changes unit sprites or UI.
static func _surface(source: Texture2D, tiled: bool) -> CanvasTexture:
	var texture := CanvasTexture.new()
	texture.diffuse_texture = source
	texture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED if tiled else CanvasItem.TEXTURE_REPEAT_DISABLED
	return texture

static var ground := _surface(GROUND, false)
static var detail := _surface(DETAIL, true)
static var surround := _surface(SURROUND, true)

static func draw(canvas: CanvasItem, camera: Rect2, viewport_size: Vector2, world_size: Vector2, placing: bool) -> void:
	var world := Rect2(Vector2.ZERO, world_size)
	var visible := camera.intersection(world)
	var scale := viewport_size.x / camera.size.x
	var viewport := Rect2(Vector2.ZERO, viewport_size)
	var map_rect := Rect2(-camera.position * scale, world_size * scale)
	var has_margins := not world.encloses(camera)
	if has_margins:
		var surround_uv := Rect2(Vector2.ZERO, viewport_size * surround.get_size() / SURROUND_PIXELS)
		canvas.draw_texture_rect_region(surround, viewport, surround_uv, Color.WHITE, false, false)
	if not visible.has_area():
		return
	var region := Rect2((visible.position - camera.position) * scale, visible.size * scale)
	var density := ground.get_size() / world_size
	canvas.draw_texture_rect_region(ground, region, Rect2(visible.position * density, visible.size * density))
	var strength := smoothstep(10.0, 24.0, scale)
	if strength > 0.0:
		var detail_density := detail.get_size() / DETAIL_CELLS
		var detail_uv := Rect2(visible.position * detail_density, visible.size * detail_density)
		canvas.draw_texture_rect_region(detail, region, detail_uv, Color(Color.WHITE, strength), false, false)
	if placing:
		_draw_grid(canvas, visible, camera.position, scale)
	# Keep markings on the physical map. Its metal surround stays clear for navigation.
	var middle := map_rect.get_center().x
	canvas.draw_line(Vector2(middle, region.position.y), Vector2(middle, region.end.y), Color("c6c6ae", 0.48))
	if has_margins:
		canvas.draw_rect(map_rect.grow(3.5), Color("172630"), false, 3.0)
		_draw_edge_ticks(canvas, map_rect, visible, camera.position.y, viewport_size.x, scale)
	canvas.draw_rect(map_rect, Color("a3ab9e"), false, 1.5)

static func _draw_grid(canvas: CanvasItem, visible: Rect2, camera_origin: Vector2, scale: float) -> void:
	var spacing := 1 if scale >= 12.0 else 5
	var tint := Color("d5e0d7", 0.25)
	var start := (visible.position - camera_origin) * scale
	var finish := (visible.end - camera_origin) * scale
	for x in range(ceili(visible.position.x / spacing) * spacing, floori(visible.end.x) + 1, spacing):
		var screen_x := (float(x) - camera_origin.x) * scale
		canvas.draw_line(Vector2(screen_x, start.y), Vector2(screen_x, finish.y), tint)
	for y in range(ceili(visible.position.y / spacing) * spacing, floori(visible.end.y) + 1, spacing):
		var screen_y := (float(y) - camera_origin.y) * scale
		canvas.draw_line(Vector2(start.x, screen_y), Vector2(finish.x, screen_y), tint)

static func _draw_edge_ticks(canvas: CanvasItem, map_rect: Rect2, visible: Rect2, camera_y: float, width: float, scale: float) -> void:
	var tint := Color("92a3a9", 0.60)
	for y in range(ceili(visible.position.y / 10.0) * 10, floori(visible.end.y) + 1, 10):
		var py := (float(y) - camera_y) * scale
		var length := 10.0 if y % 20 == 0 else 6.0
		if map_rect.position.x >= 16.0:
			canvas.draw_line(Vector2(map_rect.position.x - length - 3, py), Vector2(map_rect.position.x - 3, py), tint)
		if map_rect.end.x <= width - 16.0:
			canvas.draw_line(Vector2(map_rect.end.x + 3, py), Vector2(map_rect.end.x + length + 3, py), tint)
