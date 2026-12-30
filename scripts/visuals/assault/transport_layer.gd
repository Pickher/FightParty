extends RefCounted
## Shared battle viewport for the force transport. Flight and passenger changes
## come from the simulation. Re-entering the camera never starts a new trip.
const Flight := preload("res://scripts/visuals/assault/deployment.gd")
const MedicLayer := preload("res://scripts/visuals/assault/medic_layer.gd")
const KIND := "expedition_transport"
const BOARDING := "res://scripts/visuals/assault/boarding.gd"
const TROOPER := "expedition_assault"
const VEHICLE := "expedition_breaker"
const LENGTH_METRES := 7.607
const WIDTH_METRES := 5.899
const VIEW_MARGIN := 1.4
var entries := {}
var shots := {}
var _history := {}

## A model can be culled midway through a transfer. Keep only the timing
## needed for the next pose, independently of whether a model exists.
class TransferHistory:
	var last_transfer := -INF
	var last_release := -INF
	var from_ramp := false

	func observe(phase: String, tick: int, rate: float) -> void:
		if phase!="takeoff":
			from_ramp = phase in ["landing","boarding"]
		if phase in ["escort","standby"]:
			# A handoff can be observed twice at one tick. Anchor recovery to
			# the last completed tick, independent of render frames and alpha.
			var boundary := (tick-1.)/rate
			last_transfer = minf(last_transfer,boundary)
			last_release = minf(last_release,boundary)
		else:
			last_transfer = tick/rate if phase=="boarding" else -INF
			last_release = tick/rate if phase in ["arrival","dropping"] else -INF

func reset() -> void:
	for actor in entries.values():
		actor.hide()
		actor.queue_free()
	entries.clear()
	shots.clear()
	_history.clear()

func fire(event: Dictionary) -> void:
	shots[int(event.source_id)] = {"at":event.time,"target":event.to}

static func progress(unit: Dictionary, alpha: float, rate: float) -> float:
	var duration := float(unit.get("airlift_duration",0.))
	if duration <= 0.: return 0.
	return clampf(float(unit.airlift_progress)-(1.-alpha)/(rate*duration),0.,1.)

## Leave through the top and return through the edge behind this team.
## Model, hull ring, cargo indicators and health all use this same position.
static func display_position(unit: Dictionary, alpha: float, rate: float, view: Rect2) -> Vector2:
	var p: Vector2 = unit.prev.lerp(unit.pos,alpha)
	var phase: String = unit.get("airlift_phase","escort")
	if phase not in ["takeoff","arrival"]: return p
	# A destination far below a zoomed-in camera must not create a flyby
	# through an unrelated part of the battlefield.
	if not view.grow(Flight.EDGE).has_point(p): return p
	var side := _side(unit)
	var u := progress(unit,alpha,rate)
	if phase=="takeoff": return p + Flight.departure(p,view,u,side)
	var home := view.position.x if side>0. else view.end.x
	return p + Flight.arrival((p.x-home)*side+Flight.EDGE,heading(unit),u,side)

static func _side(unit: Dictionary) -> float:
	return 1. if unit.team==0 else -1.

static func display_heading(unit: Dictionary, alpha: float, rate: float) -> Vector2:
	return Flight.bearing(heading(unit),unit.get("airlift_phase","escort"),progress(unit,alpha,rate),_side(unit))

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
	if units.is_empty() and entries.is_empty() and shots.is_empty() and _history.is_empty(): return
	var retained := {}
	var present := {}
	var tick := int(game.sim.tick)
	var rate := float(game.sim.rules.tick_rate)
	var now := (tick-1.+alpha)/rate
	var bounds: Rect2 = game._camera_rect()
	for unit in units:
		var phase: String = unit.get("airlift_phase","escort")
		if phase=="transit": continue
		var history: TransferHistory = _history.get(unit.id)
		if history==null: history = TransferHistory.new()
		history.observe(phase,tick,rate)
		present[unit.id] = history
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
		var u := progress(unit,alpha,rate)
		var slung: bool = VEHICLE in unit.get("cargo_kinds",[]) or unit.get("airlift_passenger","")==VEHICLE
		var yaw := Basis(Vector3.UP,PI*.5-display_heading(unit,alpha,rate).angle())
		var tilt := -atan2(7.,8.)
		var bank := Flight.attitude(phase,u,_side(unit),slung,heading(unit))
		var orientation := Basis(Vector3.RIGHT,tilt)*yaw*bank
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
			aim = (yaw*bank).inverse()*Vector3(delta.x,0.,delta.y/cos(tilt))/scale_px
		var ramp := float(game.sim.catalog[KIND].skills.airlift.ramp_distance)
		sample_aircraft(actor,unit,history,now,u,aim,flash,slung,ramp*LENGTH_METRES/length,bank)
	# Missing and in-transit ships leave no state for a future flight.
	_history = present
	for id in entries.keys():
		if not retained.has(id):
			entries[id].hide()
			entries[id].queue_free()
			entries.erase(id)
	for id in shots.keys():
		if now - float(shots[id].at) >= .14: shots.erase(id)

func sample_aircraft(actor, unit: Dictionary, history: TransferHistory, now: float, t: float,
		aim: Vector3, flash: float, slung: bool, ramp_metres: float, bank: Basis) -> void:
	var phase: String = unit.get("airlift_phase","escort")
	var passenger: String = unit.get("airlift_passenger","")
	var lift := 1.
	var door := 0.
	var passage := -1.
	var height := 0.
	match phase:
		"escort","standby":
			var elapsed := now-history.last_transfer
			door = 1.-smoothstep(0.,.22,elapsed)
			lift = smoothstep(.14,.44,elapsed)
			height = Flight.HOVER*(1.-smoothstep(0.,.58,now-history.last_release))
		"landing":
			lift = 1.-smoothstep(0.,.68,t)
			door = smoothstep(.68,1.,t)
		"takeoff":
			# A wave may be preloaded aloft. Only close a ramp that was open.
			if history.from_ramp:
				door = 1.-smoothstep(0.,.23,t)
				lift = smoothstep(.16,.56,t)
		"arrival","dropping":
			height = Flight.HOVER
		"boarding":
			lift = 0.
			door = 1.
			if passenger in [TROOPER,MedicLayer.KIND] and t<1.: passage = t
	if slung:
		door = 0.
		lift = 1.
		height = 3.65
	actor.craft.position = Vector3.UP*height
	if phase=="arrival":
		# Roll around the hovering fuselage, not a point on the ground.
		var pivot := Vector3.UP*(height+1.8)
		actor.craft.position += bank.transposed()*pivot-pivot
	actor.boost = Flight.power(phase,t)
	actor.sample_battle(now,door,lift,passage,true,aim,flash,passenger)
	actor.sample_sling(slung)
	actor.sample_release(passenger if phase=="dropping" else "",t,ramp_metres)
