extends "res://scripts/visuals/tracked_projectile_layer.gd"
## The same airframe flies, locks a defensive sector, and packs up in place.
const Actor = preload("res://scripts/visuals/liberator_actor.gd")
const AirMissile = preload("res://scripts/visuals/viking_ordnance.gd")
const DefenderRound = preload("res://scripts/visuals/liberator_round.gd")
const MODEL_PATH := Actor.RIG_PATH
const AIR := "anti_air_burst"
const DEFENDER := "defender_cannon"
var _packing_from: Dictionary = {}

func _init() -> void:
	super("liberator", AIR, "air", Actor, AirMissile, 3.0)
	_weapons[DEFENDER] = DefenderRound
	_turn_to_target_at_rest = true

func reset() -> void:
	super()
	_packing_from.clear()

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
	return remaining * float(_packing_from.get(unit.id, 1.0))

func observe_step(game, before: Dictionary) -> void:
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

func event(data: Dictionary, before: Dictionary, game, clock: float) -> bool:
	var owned := super(data, before, game, clock)
	if data.type in ["death", "expired"]:
		_packing_from.erase(data.id)
	return owned
