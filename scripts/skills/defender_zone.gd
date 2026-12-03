extends "res://scripts/skills/skill.gd"
const Deployment = preload("res://scripts/skills/services/deployment_service.gd")

func contains(_sim, unit: Dictionary, point: Vector2) -> bool:
	if state.get("siege_state","mobile")=="mobile":return true
	var offset: Vector2 = point - unit.pos
	var reach := float(config.weapon.range)
	return offset.length_squared() <= reach * reach and Deployment.within_sector_angle(offset, state.defender_direction, config.angle_degrees)

func prepare(sim, unit: Dictionary, motion: Dictionary) -> bool:
	var reach: float = float(config.weapon.range)
	unit.erase("defender_goal")
	var context := {"config":config,"range":reach,"target_layers":config.weapon.target_layers,
		"attacks_structures":config.weapon.attacks_structures,"sector_angle_degrees":config.angle_degrees}
	if state.siege_state=="mobile":
		var nearest: Dictionary = {}
		if sim._target(unit).is_empty():
			nearest = sim.nearest_ground_enemy(unit, reach * 1.5)
		if nearest.is_empty():
			state.siege_scan_ids=[]
			state.siege_scan_tick=0
			return true
		unit.defender_goal = nearest.pos
		var offset: Vector2 = nearest.pos - unit.pos
		var direction := offset.normalized()
		if direction.is_zero_approx(): # 敌人恰在机身正下方，没有水平瞄准方向。
			direction = Vector2.RIGHT if unit.team == 0 else Vector2.LEFT
		context.sector_direction = direction
		var can_act := Deployment.can_act(sim,unit,state,offset.length_squared() <= reach * reach,false,motion,context)
		if state.siege_state == "deploying":
			state.defender_direction = direction
		return can_act
	context.sector_direction = state.defender_direction
	var occupied := false
	for enemy in sim.visible_enemies_near(unit.pos,reach,int(unit.team)):
		if enemy.hp>0 and sim.catalog[enemy.kind].get("layer","ground")=="ground" and not sim.is_structure(enemy) and contains(sim,unit,enemy.pos):
			occupied=true
			break
	var can_act := Deployment.can_act(sim,unit,state,occupied,false,motion,context)
	if state.siege_state == "mobile":
		state.erase("defender_direction")
	return can_act

var weapon_cache: Dictionary = {}
func _init() -> void:
	priority=30
	view_fields=["siege_state","siege_until_tick","siege_scan_tick","siege_scan_ids","defender_direction"]
func on_spawn(_sim) -> void: Deployment.initialize(state)
func before_target(ctx: Dictionary) -> bool:
	ctx.can_act=prepare(ctx.sim,owner,ctx.motion)
	return false
func modify_weapon(sim, weapon: Dictionary) -> Dictionary:
	if state.get("siege_state","mobile")=="mobile":return weapon
	if weapon_cache.is_empty():
		weapon_cache=weapon.duplicate(true)
		weapon_cache.merge(config.weapon.duplicate(true),true)
	return weapon_cache
func can_target(sim, victim: Dictionary) -> bool: return contains(sim,owner,victim.pos)
