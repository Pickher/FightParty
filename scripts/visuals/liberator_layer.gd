extends "res://scripts/visuals/tracked_projectile_layer.gd"
## The same airframe flies, locks a defensive sector, and packs up in place.
const Actor = preload("res://scripts/visuals/liberator_actor.gd")
const AirMissile = preload("res://scripts/visuals/liberator_flak.gd")
const DefenderRound = preload("res://scripts/visuals/liberator_round.gd")
const MODEL_PATH := Actor.RIG_PATH
const AIR := "anti_air_burst"
const DEFENDER := "defender_cannon"
var _packing_from: Dictionary = {}
var _rest_sockets: Dictionary = {}
var _unclaimed: Dictionary = {} # Native dots for hidden shooters or missing 3D resources.

func _init() -> void:
	super("liberator", AIR, "air", Actor, AirMissile, 3.0)
	_weapons[DEFENDER] = DefenderRound
	_turn_to_target_at_rest = true

func reset() -> void:
	super()
	_packing_from.clear()
	_unclaimed.clear()

func deployment_progress(unit: Dictionary, sim, tick: float) -> float:
	var state: String = unit.get("siege_state", "mobile")
	if state == "deployed":
		return 1.0
	if state != "deploying" and state != "packing":
		return 0.0
	var config: Dictionary = sim.catalog.liberator.skills.defender_zone
	var seconds: float = config.deploy_seconds if state == "deploying" else config.pack_seconds
	var duration := maxi(1, ceili(seconds * float(sim.rules.tick_rate)))
	var remaining := clampf((float(unit.get("siege_until_tick", tick)) - tick) / duration, 0.0, 1.0)
	if state == "deploying":
		return 1.0 - remaining
	# Pull the barrel clear early, leaving the aft engines time to turn level
	# and swing in. A cancelled deploy starts on its exact current joint poses.
	return packing_progress(remaining, float(_packing_from.get(unit.id, 1.0)))

static func packing_progress(remaining: float, deployed_fraction: float = 1.0) -> float:
	return deployed_fraction * remaining * lerpf(0.60, 1.0, remaining)

static func hud_clearance(fold: float) -> float:
	# At an oblique heading the fully swept, still-horizontal nozzle passes
	# above the usual bar. It drops back under it as the nozzle tips down.
	var swept := smoothstep(0.07, 0.22, fold) * (1.0 - smoothstep(0.36, 0.58, fold))
	return 0.66 + 0.18 * swept

func observe_step(game, before: Dictionary) -> void:
	if not _unclaimed.is_empty():
		var now := float(game.sim.tick - 1) / float(game.sim.rules.tick_rate)
		for key in _unclaimed.keys():
			if now >= float(_unclaimed[key].until):
				_unclaimed.erase(key)
	for id in before:
		var source: Dictionary = before[id]
		if source.kind != "liberator":
			continue
		var unit = game.sim.by_id.get(id)
		if unit == null:
			continue # The death event may still sample this partial fold.
		if unit.get("siege_state", "mobile") != "packing":
			_packing_from.erase(id)
		elif source.get("siege_state", "mobile") == "deploying":
			_packing_from[id] = deployment_progress(source, game.sim, float(game.sim.tick))

func _target_layer_for(unit: Dictionary) -> String:
	return "air" if unit.get("siege_state", "mobile") == "mobile" else "ground"

func _initial_heading(id: int, source: Dictionary) -> float:
	if source.has("defender_direction"):
		return Vector2(source.defender_direction).angle()
	return super(id, source)

func _sample_form(entry: Dictionary, unit: Dictionary, sim, time: float) -> void:
	entry.height = 0.0
	entry.actor.set_deployment_progress(deployment_progress(unit, sim, time * float(sim.rules.tick_rate)))
	if unit.has("defender_direction"):
		entry.heading = Vector2(unit.defender_direction).angle()
		_last_headings[unit.id] = entry.heading

# Inspect the firing state once, at launch. Later packing, death or target loss
# must not erase a pair of missiles that is already in the air.
func _correct_form(unit: Dictionary, mode: String) -> bool:
	if unit.get("kind") != _kind:
		return false
	var state: String = unit.get("siege_state", "mobile")
	return (mode == AIR and state == "mobile") or (mode == DEFENDER and state == "deployed")

func _correct_target(target_id: int, mode: String, source: Dictionary, sim, before: Dictionary) -> bool:
	if target_id <= 0:
		return false # Neither weapon is allowed to attack a base.
	var target: Dictionary = sim.by_id.get(target_id, before.get(target_id, {}))
	if target.is_empty():
		# The native launch still identifies the victim after a same-tick kill.
		return true
	var stats: Dictionary = sim.catalog.get(target.kind, {})
	var layer: String = stats.get("layer", "ground")
	return target.team != source.team and not stats.get("structure", false) and layer == ("air" if mode == AIR else "ground")

func _launch_source(id: int, data: Dictionary, before: Dictionary, game) -> Dictionary:
	var current: Dictionary = game.sim.by_id.get(id, {})
	var source := current
	if not _correct_form(source, data.mode):
		# A launch and the beginning of a transition can land in the same step.
		if not current.is_empty() and current.get("siege_state", "mobile") not in ["deploying", "packing"]:
			return {}
		source = before.get(id, {})
	if not _correct_form(source, data.mode):
		return {}
	if not game._unit_visible(source, false):
		return {}
	var target_id := int(data.get("target_id", source.get("attack_target_id", 0)))
	if target_id == 0:
		target_id = int(source.get("locked_target_id", 0))
	return source if _correct_target(target_id, data.mode, source, game.sim, before) else {}

# Cache the exact neutral pose of each physical port for culled/offscreen aircraft.
# Opposite headings separate horizontal socket displacement (which rotates)
# from the elevation projected onto screen north (which stays fixed).
func configure(shared: Node3D, resource: PackedScene, model_bounds: AABB) -> void:
	super(shared, resource, model_bounds)
	_rest_sockets.clear()

func _calibrate_sockets() -> void:
	var samples := {}
	for heading in [0.0, PI]:
		var probe := Actor.new()
		probe.hide()
		scene.add_child(probe)
		if not probe.setup(model, bounds, heading):
			probe.free()
			return
		for mode in [AIR, DEFENDER]:
			probe.set_deployment_progress(1.0 if mode == DEFENDER else 0.0)
			var ports := PackedVector2Array()
			for side in (2 if mode == AIR else 1):
				ports.append(probe.muzzle_screen_offset(mode, side))
			if heading == 0.0:
				samples[mode] = ports
			else:
				var frames: Array[Dictionary] = []
				for side in ports.size():
					var east: Vector2 = samples[mode][side]
					var rotating := (east - ports[side]) * 0.5
					frames.append({"offset": rotating, "elevation": east - rotating})
				_rest_sockets[mode] = frames
		probe.free()

func _rest_origins(mode: String, source: Dictionary, origin: Vector2, diameter: float) -> PackedVector2Array:
	if _rest_sockets.is_empty():
		_calibrate_sockets()
	var heading := _initial_heading(int(source.id), source)
	var origins := PackedVector2Array()
	for port: Dictionary in _rest_sockets.get(mode, []):
		origins.append(origin + (Vector2(port.offset).rotated(heading) + Vector2(port.elevation)) * diameter)
	return origins

func _register(key: Array, data: Dictionary, source: Dictionary, side: int, origin: Vector2, direction: Vector2, sim) -> void:
	super(key, data, source, side, origin, direction, sim)
	var shot: Dictionary = shots[key]
	var count := 2 if data.mode == AIR else 1
	var forward := Vector2.from_angle(_initial_heading(key[0], source))
	var origins := PackedVector2Array()
	var axes := PackedVector2Array()
	for _port in count:
		origins.append(origin)
		axes.append(forward)
	shot.origins = origins
	shot.directions = axes
	# The base layer binds the live sockets immediately after registration.
	# When the 3D actor cap is reached, derive the same ports from the baked pose.
	if not has_model(key[0]):
		var rest := _rest_origins(data.mode, source, origin, _diameter(sim))
		if rest.size() == count:
			shot.origins = rest
			shot.origin = rest[0]
	if data.mode == DEFENDER:
		var due := float(shot.impact_time)
		var travel := maxf(0.065, origin.distance_to(data.to) / DefenderRound.SPEED)
		shot.release_time = maxf(float(data.time), due - travel)

func _bind_sockets(shot: Dictionary, actor: Node3D, pos: Vector2, diameter: float) -> void:
	var air: bool = shot.mode == AIR
	var expected := 0.0 if air else 1.0
	if not is_equal_approx(actor.deployment_progress, expected):
		return # Keep the last firing-pose sockets if the shooter has begun folding.
	var origins := PackedVector2Array()
	var axes := PackedVector2Array()
	for side in (2 if air else 1):
		var socket := _socket(actor, shot.mode, side)
		origins.append(pos + socket.origin * diameter)
		axes.append(socket.x)
	shot.origins = origins
	shot.directions = axes
	shot.origin = origins[0]
	shot.direction = axes[0]

func _draw_in_flight(canvas: CanvasItem, view, area: Rect2, shot: Dictionary, goal: Vector2, progress: float) -> void:
	if shot.mode == AIR:
		AirMissile.draw_pair(canvas, view, area, shot.origins, shot.directions, goal, progress)
	else:
		super(canvas, view, area, shot, goal, progress)

# Unrevealed enemies keep the neutral dot. Reject impossible native dots too:
# a mobile-to-ground event must not leak through the generic projectile pass.
func show_native_projectile(projectile: Dictionary, game) -> bool:
	var key := _key(projectile)
	if owns_projectile(projectile):
		return false
	if _unclaimed.has(key):
		return _unclaimed[key].visible
	var mode: String = projectile.get("weapon", {}).get("id", "")
	var shooter: Dictionary = game.sim.by_id.get(int(projectile.get("source_id", -1)), {})
	if not _weapons.has(mode) or shooter.is_empty() or not _correct_form(shooter, mode):
		return false
	if not game._unit_visible(shooter, false):
		return false
	return _correct_target(int(projectile.get("target_id", 0)), mode, shooter, game.sim, {})

func event(data: Dictionary, before: Dictionary, game, clock: float) -> bool:
	var native_only: bool = data.type == "attack" and data.get("kind") == _kind and _use_native_dot(data, game)
	if not native_only and super(data, before, game, clock):
		return true
	if data.type in ["death", "expired"]:
		_packing_from.erase(data.id)
	if data.get("kind") != _kind:
		return false
	if data.type == "area_impact":
		return true # Flak owns its burst, and a defender round has no impact sprite.
	if data.type != "attack":
		return false
	if not _weapons.has(data.get("mode")) or not data.has("time"):
		return true
	# For an offscreen or hidden shooter, remember whether
	# its anonymous projectile was eligible when fired, even if it folds later.
	var id := int(data.get("source_id", -1))
	var valid := not _launch_source(id, data, before, game).is_empty()
	var key := [id, int(data.get("strike", 0)), float(data.time)]
	for native in game.sim.projectiles:
		if native.kind == _kind and _key(native) == key:
			_unclaimed[key] = {"visible": valid, "until": native.impact_time}
			break
	return not valid
