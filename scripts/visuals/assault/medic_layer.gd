extends RefCounted
## The simulation owns patients, pulses and corpse recovery. Keep only pose
## history outside the viewport so pausing or culling never restarts a stride.
const KIND := "expedition_medic"
const MODEL := "res://assets/models/expedition_medic/expedition_medic.glb"
const RIG := "res://scripts/visuals/assault/medic.gd"
const TILT := -atan2(7.,8.)
const FALL_TIME := 3.2
const SETTLE := 2.6
var entries := {}
var captured := {}
var _available := ResourceLoader.exists(MODEL)
var _motion := {}
var _fallen := {}

func active() -> bool:
	return not entries.is_empty()

func has_model(id: int) -> bool:
	return entries.has(id) and not _fallen.has(id)

# The beam list and spatial index refer to the start of the tick. If the
# source fell in this tick, suppress the stale line even during the fall.
func owns_heal(id: int) -> bool:
	return entries.has(id) or _fallen.has(id)

func _remove(id: int) -> void:
	entries[id].hide()
	entries[id].queue_free()
	entries.erase(id)

func reset() -> void:
	captured.clear()
	for id in entries.keys(): _remove(id)
	_motion.clear()
	_fallen.clear()

# Undo the battlefield camera tilt. Unlike the heavy infantry, the medic's
# neutral pose faces local +Z. A retreat must not rotate her away from care.
func _bearing(delta: Vector2) -> float:
	return atan2(delta.x,delta.y/cos(TILT))

func _facing(pose: Dictionary, now: float) -> float:
	return lerp_angle(pose.previous,pose.heading,smoothstep(0.,.14,now-pose.turned))

func _lift(pose: Dictionary, now: float) -> float:
	return lerpf(pose.arm,1. if pose.treating else 0.,smoothstep(0.,.16,now-pose.changed))

func _track(unit: Dictionary, patient: Dictionary, tick: int, rate: float) -> Dictionary:
	if not _motion.has(unit.id):
		var forward := PI*.5 if unit.team==0 else -PI*.5
		_motion[unit.id] = {"pos":unit.prev,"travel":0.,"heading":forward,"stride":forward,
				"turned":-INF,"previous":forward,"lean":0.,"speed":0.,"stop":-INF,"coast":0.,
				"arm":0.,"changed":-INF,"treating":false,"dose_at":-INF,"dose_id":0}
	var pose: Dictionary = _motion[unit.id]
	var now := float(tick-1)/rate
	if pose.pos!=unit.pos:
		pose.travel += pose.pos.distance_to(unit.pos)
		pose.pos = unit.pos
	var direction: Vector2 = unit.pos-unit.prev
	var speed := direction.length()*rate
	if speed<=.0001 and pose.speed>.0001:
		pose.stop = now
		pose.coast = pose.speed
	pose.speed = speed
	if speed>.0001: pose.stride = _bearing(direction)
	var treating := not patient.is_empty()
	if pose.treating!=treating:
		pose.arm = _lift(pose,now)
		pose.changed = now
		pose.treating = treating
	if pose.treating:
		direction = patient.pos-unit.pos
	if not direction.is_zero_approx():
		var heading := _bearing(direction)
		if absf(angle_difference(pose.heading,heading))>.001:
			pose.previous = _facing(pose,now)
			pose.lean = clampf(3.*angle_difference(pose.previous,heading),-1.,1.)
			pose.turned = now
			pose.heading = heading
	return pose

func _visible(id: int, game) -> Dictionary:
	var target: Dictionary = game.sim.by_id.get(id,{})
	if target.is_empty() or target.hp<=0. or not game._unit_visible(target): return {}
	return target

func observe(events: Array, before: Dictionary, game) -> void:
	if not _available: return
	var sim = game.sim
	var rate := float(sim.rules.tick_rate)
	var now := float(sim.tick-1)/rate
	# Several ticks may occur between rendered frames. The published patient
	# remains selected through switch_delay even when no beam exists yet.
	for id in before:
		if before[id].get("kind")!=KIND: continue
		var unit: Dictionary = sim.by_id.get(id,{})
		if unit.is_empty(): continue
		var chosen: int = unit.get("skill_states",{}).get("healing",{}).get("patient_id",0)
		_track(unit,_visible(chosen,game),sim.tick,rate)
	for event in events:
		if event.type=="skill_used" and event.skill=="painkiller":
			var unit := _visible(event.id,game)
			if unit.get("kind")!=KIND: continue
			if not _motion.has(event.id): _track(unit,{},sim.tick,rate)
			var pose: Dictionary = _motion[event.id]
			pose.dose_at = now
			pose.dose_id = event.target
		elif event.type=="death" or event.type=="expired":
			# A freshly unloaded medic can die before the first render.
			var prior: Dictionary = before.get(event.id,sim.by_id.get(event.id,{}))
			if prior.get("kind")!=KIND or not game._unit_visible(prior): continue
			if not _motion.has(event.id): _track(prior,{},sim.tick-1,rate)
			var pose: Dictionary = _motion[event.id]
			_motion.erase(event.id)
			if event.type!="death" or game._hidden_team(prior.team): continue
			var style: String = event.get("death_style","")
			var hold: bool = style!="burn" and sim.get("assimilation")!=null and sim.assimilation.corpses.has(event.id)
			_fallen[event.id] = {"team":prior.team,"pos":event.pos,"at":now,"travel":pose.travel,
					"heading":_facing(pose,now),"style":style,"hold":hold,"settled":false}

func _actor(scene: Node3D, id: int, heading: float, pos: Vector2, view):
	if not entries.has(id):
		var body = load(RIG).new()
		scene.add_child(body)
		body.setup()
		entries[id] = body
	var actor = entries[id]
	var center: Vector2 = view.point(pos)
	var axes := Basis(Vector3.RIGHT,TILT)*Basis(Vector3.UP,heading)
	var scale: float = view.pixels(1.)/actor.CELLS_TO_METRES
	actor.transform = Transform3D(axes.scaled(Vector3.ONE*scale),Vector3(center.x,0.,center.y))
	return actor

func _endpoint(patient: Dictionary, pos: Vector2, heading: float, alpha: float, cell: float, game) -> Vector3:
	var delta: Vector2 = patient.prev.lerp(patient.pos,alpha)-pos
	var air: bool = game.sim.catalog.get(patient.kind,{}).get("layer")=="air"
	var point := Vector3(delta.x*cell,2.15 if air else 1.1,delta.y*cell/cos(TILT))
	return Basis(Vector3.UP,-heading)*point

func sync(scene: Node3D, units: Array, game, view, alpha: float, healing: Dictionary) -> void:
	captured.clear()
	if not _available: return
	if units.is_empty() and _motion.is_empty() and _fallen.is_empty() and not active(): return
	var rate := float(game.sim.rules.tick_rate)
	var now := (float(game.sim.tick-1)+alpha)/rate
	var bounds: Rect2 = game._camera_rect().grow(3.5)
	var live := {}
	var retained := {}
	for unit in units:
		var state: Dictionary = unit.get("beam_state",{})
		var wait_until := float(state.get("wait_until",0.))
		var patient_id: int = healing.get(unit.id,0)
		var emitting := patient_id!=0 and now>=wait_until
		if patient_id==0 and now<wait_until:
			# beam_state.target_id alone can outlive an interrupted treatment.
			patient_id = unit.get("skill_states",{}).get("healing",{}).get("patient_id",0)
		var patient := _visible(patient_id,game)
		var pose := _track(unit,patient,game.sim.tick,rate)
		live[unit.id] = pose
		var pos: Vector2 = unit.prev.lerp(unit.pos,alpha)
		if not bounds.has_point(pos) or not game._unit_visible(unit): continue
		retained[unit.id] = true
		var heading := _facing(pose,now)
		var actor = _actor(scene,unit.id,heading,pos,view)
		# The tongue immunity clock starts at impact, even when another
		# stun overlaps this one. Only override the pose during this stun.
		var immune: int = unit.get("tongue_immune_until_tick",0)
		if immune>game.sim.tick and unit.get("stun_until_tick",0)>game.sim.tick:
			var rule: Dictionary = game.sim.catalog.assimilator_coroner.skills.capture_tongue
			var hit := immune-ceili(rule.immunity_seconds*rate)
			var age: float = (game.sim.tick+alpha-hit)/rate
			if age>=0. and age<rule.stun_seconds:
				captured[unit.id] = actor.pose_captured(age,rule)
				continue
		var cell: float = actor.CELLS_TO_METRES
		var distance := maxf(0.,pose.travel-pos.distance_to(pose.pos))*cell
		var velocity: float = pose.speed*cell
		if velocity<=.0001:
			velocity = minf(2.6,pose.coast*cell)*(1.-smoothstep(0.,.12,now-pose.stop))
		var turn: float = pose.lean*(1.-smoothstep(0.,.19,now-pose.turned))
		var target := Vector3(0.,1.1,3.)
		if not patient.is_empty(): target = _endpoint(patient,pos,heading,alpha,cell,game)
		actor.beam_enabled = emitting and not patient.is_empty()
		var phase := 0.
		if actor.beam_enabled:
			var period: float = game.sim.catalog[KIND].attack_modes[0].delivery.tick_interval
			# The accumulator is the end-of-step value. Undo just the unsampled
			# fraction, wrapping smoothly across an actual healing pulse.
			var lag := (1.-alpha)*float(unit.get("attack_rate",1.))/rate
			phase = fposmod(float(state.get("accumulator",0.))-lag,period)/period
		var dose := -1.
		var dose_target := Vector3.ZERO
		if now-pose.dose_at<actor.Dose.LIFE:
			var recipient := _visible(pose.dose_id,game)
			if not recipient.is_empty():
				dose = now-pose.dose_at
				dose_target = _endpoint(recipient,pos,heading,alpha,cell,game)
		actor.sample(now,distance,velocity,angle_difference(heading,pose.stride),turn,
				_lift(pose,now),target,dose,-1.,"",dose_target,phase)
	_motion = live
	for id in _fallen.keys():
		var pose: Dictionary = _fallen[id]
		var age: float = now-pose.at
		if pose.hold:
			var body: Dictionary = game.sim.assimilation.corpses.get(id,{})
			if body.is_empty():
				_fallen.erase(id)
				continue
			if body.has("remaining_ticks"): continue
			pose.pos = body.pos
		elif age>=FALL_TIME:
			_fallen.erase(id)
			continue
		if not bounds.has_point(pose.pos) or game._hidden_team(pose.team): continue
		retained[id] = true
		var frozen: bool = pose.settled and entries.has(id)
		var actor = _actor(scene,id,pose.heading,pose.pos,view)
		if frozen: continue
		actor.beam_enabled = false
		pose.settled = pose.hold and age>=SETTLE
		if pose.settled: age = SETTLE
		actor.sample(pose.at+age,pose.travel*actor.CELLS_TO_METRES,0.,0.,0.,0.,Vector3.ZERO,-1.,age,pose.style)
	for id in entries.keys():
		if not retained.has(id): _remove(id)
