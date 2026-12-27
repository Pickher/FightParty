extends RefCounted
## Shared battle viewport for the force transport. Flight and passenger changes
## come from the simulation. Re-entering the camera never starts a new trip.
const KIND := "expedition_transport"
const BOARDING := "res://scripts/visuals/assault/boarding.gd"
const TROOPER := "expedition_assault"
const VEHICLE := "expedition_breaker"
const LENGTH_METRES := 7.607
const WIDTH_METRES := 5.899
const VIEW_MARGIN := 1.4
var entries := {}
var shots := {}

func reset() -> void:
	for actor in entries.values():
		actor.hide()
		actor.queue_free()
	entries.clear()
	shots.clear()

func fire(event: Dictionary) -> void:
	shots[int(event.source_id)] = {"at":event.time,"target":event.to}

static func progress(unit: Dictionary, alpha: float, rate: float) -> float:
	var duration := float(unit.get("airlift_duration",0.))
	if duration <= 0.: return 0.
	return clampf(float(unit.airlift_progress)-(1.-alpha)/(rate*duration),0.,1.)

## Offset in view space so the ship clears the top even at full-map zoom.
## Model, hull ring, cargo indicators and health all use this same position.
static func display_position(unit: Dictionary, alpha: float, rate: float, view: Rect2) -> Vector2:
	var p: Vector2 = unit.prev.lerp(unit.pos,alpha)
	var phase: String = unit.get("airlift_phase","escort")
	if phase in ["takeoff","arrival"] and view.grow(4.).has_point(p):
		var u := progress(unit,alpha,rate)
		var flight := u if phase == "takeoff" else 1.-u
		# Clear the top before the last simulation step removes the actor.
		flight = clampf(flight/.86,0.,1.)
		p.y = lerpf(p.y,view.position.y-maxf(4.,view.size.y*.1),flight*flight)
	return p

static func heading(unit: Dictionary) -> Vector2:
	var direction: Vector2 = unit.get("airlift_heading",Vector2.ZERO)
	if direction.is_zero_approx():
		direction = Vector2.RIGHT if unit.team==0 else Vector2.LEFT
	return direction.normalized()

# Read the simulation's lock only. No extra search or turn of the airframe.
func _gun_target(unit: Dictionary, game, alpha: float) -> Vector2:
	var id := int(unit.get("locked_target_id",0))
	if id <= 0 and unit.get("attack_phase","") in ["windup","firing"]:
		id = int(unit.get("attack_target_id",0))
	if id <= 0: return Vector2.INF
	var target: Dictionary = game.sim.by_id.get(id,{})
	if target.is_empty() or target.team==unit.team or target.hp<=0. or not game._unit_visible(target):
		return Vector2.INF
	if game.sim.catalog[target.kind].layer != "ground":
		return Vector2.INF
	return target.prev.lerp(target.pos,alpha)

func sync(scene: Node3D, units: Array, game, view, alpha: float) -> void:
	if units.is_empty() and entries.is_empty() and shots.is_empty(): return
	var retained := {}
	var rate := float(game.sim.rules.tick_rate)
	var now := (float(game.sim.tick)-1.+alpha)/rate
	var bounds: Rect2 = game._camera_rect()
	for unit in units:
		if not game._unit_visible(unit): continue
		var position := display_position(unit,alpha,rate,bounds)
		var length := float(game.sim.catalog[KIND].size[0])
		if not bounds.grow(length*VIEW_MARGIN).has_point(position): continue
		retained[unit.id] = true
		if not entries.has(unit.id):
			var boarding = load(BOARDING).new()
			scene.add_child(boarding)
			boarding.setup(0)
			entries[unit.id] = boarding
		var actor = entries[unit.id]
		var screen: Vector2 = view.point(position)
		var scale_px: float = view.pixels(length)/LENGTH_METRES
		# Same camera angle as the ground atlas. Local +Z is the aircraft's nose.
		var yaw := Basis(Vector3.UP,PI*.5-heading(unit).angle())
		var tilt := -atan2(7.,8.)
		var orientation := Basis(Vector3.RIGHT,tilt)*yaw
		actor.transform = Transform3D(orientation.scaled(Vector3.ONE*scale_px),Vector3(screen.x,0.,screen.y))
		var flash := 0.
		var goal := _gun_target(unit,game,alpha)
		if shots.has(unit.id):
			var shot: Dictionary = shots[unit.id]
			flash = 1.-smoothstep(0.,.14,now-float(shot.at))
			# A lethal shot can remove the target in the same tick.
			if flash > 0. and not goal.is_finite(): goal = shot.target
		var aim := Vector3.INF
		if goal.is_finite():
			var delta: Vector2 = view.point(goal)-screen
			aim = yaw.inverse()*Vector3(delta.x,0.,delta.y/cos(tilt))/scale_px
		_sample(actor,unit,now,progress(unit,alpha,rate),aim,flash)
	for id in entries.keys():
		if not retained.has(id):
			entries[id].hide()
			entries[id].queue_free()
			entries.erase(id)
	for id in shots.keys():
		if now - float(shots[id].at) >= .14: shots.erase(id)

func _sample(actor, unit: Dictionary, now: float, t: float, aim: Vector3, flash: float) -> void:
	var phase: String = unit.get("airlift_phase","escort")
	var passenger: String = unit.get("airlift_passenger","")
	var lift := 1.
	var door := 0.
	var passage := -1.
	match phase:
		"escort","standby":
			# Retract the ramp before climbing back to patrol height.
			var elapsed: float = now-actor.last_transfer
			door = 1.-smoothstep(0.,.22,elapsed)
			lift = lerpf(.1,1.,smoothstep(.14,.44,elapsed))
		"landing":
			lift = 1.-smoothstep(0.,.68,t)
			door = smoothstep(.68,1.,t)
		"takeoff":
			door = 1.-smoothstep(0.,.24,t)
			lift = smoothstep(.2,.8,t)
		"arrival":
			lift = 1.-.9*smoothstep(.16,.83,t)
			door = smoothstep(.65,1.,t)
		"boarding","dropping":
			lift = .1 if phase == "dropping" else 0.
			door = 1.
			actor.last_transfer = now
			if passenger == TROOPER and (phase == "dropping" or t < 1.): passage = t
	if VEHICLE in unit.get("cargo_kinds",[]) or passenger == VEHICLE:
		door = 0.
		actor.last_transfer = -INF
	actor.sample_battle(now,door,lift,passage,phase=="boarding",aim,flash)
