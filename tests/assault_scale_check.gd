extends SceneTree
## Check the registered infantry and the standalone transport preview without loading a battle.
const Catalog := preload("res://scripts/catalog.gd")
const Rifle := preload("res://scripts/rifle_visual.gd")
const Layer := preload("res://scripts/visuals/assault/transport_layer.gd")
const Boarding := preload("res://scripts/visuals/assault/boarding.gd")

class Stage:
	var sim: Dictionary
	var zoom := 22.
	var visible := true
	func _unit_visible(_unit) -> bool: return visible
	func _camera_rect() -> Rect2: return Rect2(-20,-20,40,40)
	func point(p: Vector2) -> Vector2: return Vector2(600,300)+p*zoom
	func pixels(n: float) -> float: return n*zoom

var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok: issues.append(reason)

func _check() -> void:
	var stats := Catalog.units(true)
	var rules := Catalog.rules(true)
	var definitions := Catalog.definitions(stats,rules)
	var soldier = definitions[Rifle.ASSAULT]
	_expect(not stats.has(Layer.KIND),"transport must stay out of the battle catalog")
	var transport: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/远征军/防卫运输机/unit.json"))
	var dimensions := Vector2(transport.size[0],transport.size[1])
	_expect(soldier.layer=="ground" and soldier.size.is_equal_approx(Vector2(.8,.8)) and is_equal_approx(soldier.collision_radius,.4),"soldier footprint")
	_expect(transport.layer=="air" and dimensions.is_equal_approx(Vector2(3.2,2.48)) and is_equal_approx(transport.collision_radius,1.28),"air footprint")
	var forces: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/front_forces.json"))
	var counts := {}
	for squad in forces.expedition.squads: counts[squad.kind] = squad.offsets.size()
	_expect(counts=={"expedition_demolisher":4,"expedition_assault":3},"normal expedition wave")
	var atlas: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/units/expedition_assault/manifest.json"))
	var cell_per_metre: float = soldier.size.x / atlas.model_height
	var frame_width: float = Rifle.frame_scale(Rifle.ASSAULT) * soldier.size.x
	_expect(is_equal_approx(frame_width * atlas.pixels_per_metre / atlas.frame_size[0],cell_per_metre),"atlas density")
	_expect(roundi(frame_width * atlas.display_pixels_per_cell)==int(atlas.display_size[0]),"reference display width")
	_expect(Rifle.frame_scale("rifle")==3.0,"legacy rifle scale")
	var span := Vector2(Layer.LENGTH_METRES,Layer.WIDTH_METRES)
	_expect(dimensions.distance_to(span*cell_per_metre)<.01,"model proportions")
	var fixture := Stage.new()
	fixture.sim = {"tick":0,"rules":rules,"catalog":{Layer.KIND: transport}}
	var unit := {"kind":Layer.KIND,"team":0,"id":5,"pos":Vector2(2,1),"prev":Vector2.ZERO,"born":0}
	var scene := Node3D.new()
	root.add_child(scene)
	var layer := Layer.new()
	for zoom in [16.,22.,72.]:
		fixture.zoom = zoom
		layer.sync(scene,[unit],fixture,fixture,.5)
		var actor: Boarding = layer.entries[unit.id]
		var center := fixture.point(unit.pos*.5)
		_expect(actor.position.is_equal_approx(Vector3(center.x,0,center.y)),"interpolated position")
		_expect(is_equal_approx(actor.basis.z.length()*Layer.LENGTH_METRES,fixture.pixels(dimensions.x)),"screen scale")
	fixture.sim.tick = roundi(Boarding.BOARD_DURATION*rules.tick_rate)
	layer.sync(scene,[unit],fixture,fixture,0.)
	var ship: Boarding = layer.entries[unit.id]
	_expect(ship.crew.all(func(member):return not member.visible),"passengers inside at takeoff")
	fixture.visible = false
	layer.sync(scene,[unit],fixture,fixture,0.)
	_expect(layer.entries.is_empty() and not ship.visible,"hidden ship")
	fixture.visible = true
	fixture.sim.tick = ceili((Boarding.BOARD_DURATION+Boarding.EXIT_DURATION)*rules.tick_rate)
	layer.sync(scene,[unit],fixture,fixture,0.)
	ship = layer.entries[unit.id]
	_expect(ship.crew.size()==3 and ship.crew.all(func(member):return member.visible) and ship.door==0.,"camera return after landing")
	layer.reset()
	_expect(layer.entries.is_empty() and not ship.visible,"reset")
	scene.free()
	for issue in issues: push_error(issue)
	if issues.is_empty(): print("PASS assault scale, transport excluded from roster, dimensions, wave, zoom and passenger visibility")
	quit(int(not issues.is_empty()))
