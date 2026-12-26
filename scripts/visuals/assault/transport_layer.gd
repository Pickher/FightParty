extends RefCounted
## Presentation in the shared battle viewport. Passengers are skinned actors
## only. Their passage never spawns, moves or removes a member of a real squad.
const KIND := "expedition_transport"
const BOARDING := "res://scripts/visuals/assault/boarding.gd"
# Measured nose-to-tail span of the parked rig, including the tail fins.
const LENGTH_METRES := 7.607
const WIDTH_METRES := 5.899
const VIEW_MARGIN := 1.4 # Room beyond the tail for disembarking troops.
var entries := {}

func reset() -> void:
	for actor in entries.values():
		actor.hide()
		actor.queue_free()
	entries.clear()

func sync(scene: Node3D, units: Array, game, view, alpha: float) -> void:
	if units.is_empty() and entries.is_empty(): return
	var retained := {}
	for unit in units:
		if not game._unit_visible(unit): continue
		var position: Vector2 = unit.prev.lerp(unit.pos,alpha)
		var body: Array = game.sim.catalog[KIND].size
		var length := float(body[0])
		if not game._camera_rect().grow(length*VIEW_MARGIN).has_point(position): continue
		retained[unit.id] = true
		if not entries.has(unit.id):
			# Load the two GLBs only when the first transport is in view.
			var boarding = load(BOARDING).new()
			scene.add_child(boarding)
			boarding.setup()
			entries[unit.id] = boarding
		var actor = entries[unit.id]
		var screen: Vector2 = view.point(position)
		var scale_px: float = view.pixels(length)/LENGTH_METRES
		# The infantry atlas uses a camera at (0,8,7). Apply that camera angle
		# to the complete scene so boots, hatch and ramp stay on the same plane.
		var facing := PI*.5 if unit.team==0 else -PI*.5
		var orientation := Basis(Vector3.RIGHT,-atan2(7.,8.))*Basis(Vector3.UP,facing)
		actor.transform = Transform3D(orientation.scaled(Vector3.ONE*scale_px),
				Vector3(screen.x,0.,screen.y))
		var seconds := (float(game.sim.tick-unit.born)+alpha)/float(game.sim.rules.tick_rate)
		actor.sample_passage(seconds)
	for id in entries.keys():
		if not retained.has(id):
			entries[id].hide()
			entries[id].queue_free()
			entries.erase(id)
