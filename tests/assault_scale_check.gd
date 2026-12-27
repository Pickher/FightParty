extends SceneTree
## Check registered infantry and transport visuals with fixed samples, without loading a battle.
const Catalog := preload("res://scripts/catalog.gd")
const Rifle := preload("res://scripts/rifle_visual.gd")
const Layer := preload("res://scripts/visuals/assault/transport_layer.gd")
const Boarding := preload("res://scripts/visuals/assault/boarding.gd")

class Stage:
	var sim: Dictionary
	var zoom := 22.
	var visible := true
	func _unit_visible(unit) -> bool: return visible and not unit.get("hidden",false)
	func _camera_rect() -> Rect2: return Rect2(-20,-20,40,40)
	func point(p: Vector2) -> Vector2: return Vector2(600,300)+p*zoom
	func pixels(n: float) -> float: return n*zoom

var issues: Array[String] = []

func _initialize() -> void:
	call_deferred("_check")

func _expect(ok: bool, reason: String) -> void:
	if not ok: issues.append(reason)

func _check_aim(ship: Boarding, target: Vector2, reason: String) -> void:
	var muzzle := ship.transform * ship.craft.transform * ship.craft.mount("Muzzle")
	var bore := Vector2(muzzle.basis.z.x,muzzle.basis.z.z).normalized()
	var expected := Vector2(muzzle.origin.x,muzzle.origin.z).direction_to(target)
	_expect(bore.dot(expected)>.9999 and ship.basis.z.x < 0.,reason)

func _check() -> void:
	var stats := Catalog.units(true)
	var rules := Catalog.rules(true)
	var definitions := Catalog.definitions(stats,rules)
	var soldier = definitions[Rifle.ASSAULT]
	_expect(stats.has(Layer.KIND),"transport in battle catalog")
	var transport: Dictionary = stats[Layer.KIND]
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
	fixture.sim = {"tick":0,"rules":rules,"catalog":stats,"by_id":{}}
	var unit := {"kind":Layer.KIND,"team":0,"id":5,"pos":Vector2(2,1),"prev":Vector2.ZERO,"born":0,
			"airlift_heading":Vector2.RIGHT,"airlift_phase":"escort","airlift_progress":0.,
			"airlift_duration":0.,"airlift_passenger":"","cargo_kinds":[]}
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
	var ship: Boarding = layer.entries[unit.id]
	_expect(ship.crew.is_empty() and ship.door==0.,"empty escort")
	unit.merge({"airlift_phase":"boarding","airlift_duration":.45,"airlift_progress":.5,
			"airlift_passenger":Rifle.ASSAULT,"cargo_kinds":[Rifle.ASSAULT]},true)
	layer.sync(scene,[unit],fixture,fixture,1.)
	_expect(ship.crew.size()==1 and ship.crew[0].visible and ship.door==1.,"one real passenger")
	unit.airlift_passenger = "expedition_demolisher"
	layer.sync(scene,[unit],fixture,fixture,1.)
	_expect(not ship.crew[0].visible,"no substitute soldier")
	unit.merge({"airlift_phase":"takeoff","airlift_duration":.8,"airlift_progress":1.,"airlift_passenger":""},true)
	_expect(Layer.display_position(unit,1.,rules.tick_rate,fixture._camera_rect()).y < -20.,"off screen")
	fixture.visible = false
	layer.sync(scene,[unit],fixture,fixture,1.)
	_expect(layer.entries.is_empty() and not ship.visible,"hidden ship")
	fixture.visible = true
	unit.merge({"airlift_phase":"arrival","airlift_progress":.95,"airlift_heading":Vector2.LEFT},true)
	layer.sync(scene,[unit],fixture,fixture,1.)
	ship = layer.entries[unit.id]
	_expect(ship.crew.is_empty() and ship.basis.z.x < 0.,"camera return and leftward approach")
	unit.merge({"airlift_phase":"dropping","airlift_duration":.45,"airlift_progress":.5,
			"airlift_passenger":Rifle.ASSAULT},true)
	layer.sync(scene,[unit],fixture,fixture,1.)
	_expect(ship.door==0. and ship.crew.is_empty(),"do not open the ramp for a drop")
	for kind in [Rifle.ASSAULT,"expedition_demolisher"]:
		unit.airlift_passenger = kind
		unit.airlift_heading = Vector2.UP if kind==Rifle.ASSAULT else Vector2.DOWN
		unit.airlift_progress = .5
		layer.sync(scene,[unit],fixture,fixture,1.)
		_expect(ship.releases.has(kind),"missing airborne "+kind)
		if not ship.releases.has(kind): continue
		var release: Boarding.Drop = ship.releases[kind]
		_expect(release.visible and release.offset.position.y>0.,"airborne "+kind)
		_expect(ship.releases.values().filter(func(r):return r.visible).size()==1,"duplicate drop")
		unit.airlift_progress = .8
		layer.sync(scene,[unit],fixture,fixture,1.)
		_expect(release.offset.position.is_zero_approx(),"no ground contact")
		var delta := release.global_position - ship.global_position
		var ramp_pixels := fixture.pixels(float(transport.skills.airlift.ramp_distance))
		_expect(Vector2(delta.x,delta.z).is_equal_approx(-unit.airlift_heading*ramp_pixels),"projected touchdown")
		unit.airlift_progress = 1.
		layer.sync(scene,[unit],fixture,fixture,1.)
		_expect(release.offset.position.is_zero_approx(),"blocked drop restarted")
	unit.merge({"airlift_phase":"escort","airlift_heading":Vector2.LEFT,"airlift_duration":0.,"airlift_passenger":"","cargo_kinds":[]},true)
	fixture.sim.tick = int(rules.tick_rate)
	var enemy := {"id":6,"kind":Rifle.ASSAULT,"team":1,"hp":50.,"prev":Vector2(5.,1.),"pos":Vector2(6.,1.)}
	fixture.sim.by_id[enemy.id] = enemy
	unit.prev = Vector2(2.1,1.)
	unit.locked_target_id = enemy.id
	layer.fire({"source_id":unit.id,"time":1.,"to":enemy.pos})
	layer.sync(scene,[unit],fixture,fixture,1.)
	_expect(ship.releases.values().all(func(r):return not r.visible) and ship.door==0.,"escort after drop")
	_check_aim(ship,fixture.point(enemy.pos),"fire aft while flying left")
	fixture.sim.tick += ceili(.3*float(rules.tick_rate))
	enemy.prev = Vector2(4.,0.)
	enemy.pos = Vector2(2.,-3.)
	layer.sync(scene,[unit],fixture,fixture,.5)
	_check_aim(ship,fixture.point(enemy.prev.lerp(enemy.pos,.5)),"track during cooldown")
	unit.locked_target_id = 0
	unit.attack_phase = "windup"
	unit.attack_target_id = enemy.id
	layer.sync(scene,[unit],fixture,fixture,1.)
	_check_aim(ship,fixture.point(enemy.pos),"track to the side before firing")
	unit.attack_target_id = 0
	layer.sync(scene,[unit],fixture,fixture,1.)
	var idle := ship.craft.mount("Muzzle")
	unit.attack_target_id = enemy.id
	enemy.hidden = true
	layer.sync(scene,[unit],fixture,fixture,1.)
	_expect(ship.craft.mount("Muzzle").is_equal_approx(idle),"ignore hidden targets")
	enemy.hidden = false
	enemy.kind = Layer.KIND
	layer.sync(scene,[unit],fixture,fixture,1.)
	_expect(ship.craft.mount("Muzzle").is_equal_approx(idle),"ignore air targets")
	layer.reset()
	_expect(layer.entries.is_empty() and not ship.visible,"reset")
	scene.free()
	for issue in issues: push_error(issue)
	if issues.is_empty(): print("PASS assault scale, transport registration, dimensions, wave, zoom, flight, passengers and independent gun")
	quit(int(not issues.is_empty()))
