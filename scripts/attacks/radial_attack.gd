extends "res://scripts/attacks/attack_behavior.gd"
## 周身攻击以出手瞬间的自身位置为圆心，目标按碰撞边缘接触判定。
const GroundContact = preload("res://scripts/units/ground_contact.gd")

## 可以潜到对方脚下时，必须有一方的中心落入另一方体内。小目标按攻击者的
## 椭圆体型判断，大目标允许多名攻击者从各自位置伸刺。双方占位时仍需贴身。
static func footprint_reach(sim, unit: Dictionary, target: Dictionary, half_size: Vector2, offset: Vector2) -> float:
	var radius: float = sim.body_radius(target)
	var direction := offset.normalized()
	# 探测下一小步，以免在最后一格泥的边界要求继续穿过挡路者。
	if GroundContact.can_pass(sim, unit, target, direction * GroundContact.EPS * 2.0):
		if direction.is_zero_approx():return maxf(half_size.x, half_size.y)
		return maxf(1.0 / (direction / half_size).length(), radius) + 0.0001
	return float(sim.body_radius(unit)) + radius + 0.0001

func type_id() -> String:
	return "radial"

func is_source_centered() -> bool:
	return true

func emit(ctx: Dictionary, _sequence: Dictionary) -> void:
	var sim = ctx.sim
	var unit: Dictionary = ctx.unit
	var weapon: Dictionary = ctx.weapon
	var center: Vector2 = ctx.source_position
	var radius: float = sim.attack_reach(unit, {}, weapon)
	var enemy := 1 - int(unit.team)
	var fraction := float(ctx.fire_offset) / float(ctx.dt)
	ctx.impact_time = float(sim.tick - 1) * float(ctx.dt) + float(ctx.fire_offset)
	sim.events.append({"type":"attack", "kind":unit.kind, "team":unit.team, "source_id":unit.id,
		"from":center, "to":center, "target_id":0, "splash":radius, "mode":weapon.id,
		"strike":ctx.strike, "projectile":false, "time":ctx.impact_time})
	# 先用步初位置粗筛，再在命中时检查所有接触者，包括从侧后方进入的单位。
	var search_radius: float = radius + sim.max_body_radius + ctx.motion_margin
	for victim in sim.nearby_team(center, search_radius, enemy):
		if victim.hp <= 0 or not sim._weapon_affects_unit(unit, victim, weapon):
			continue
		var position: Vector2 = ctx.moves.get(victim.id, victim.pos)
		if not sim.teleports.has(victim.id):
			position = victim.pos.lerp(position, fraction)
		var reach: float = (footprint_reach(sim, unit, victim, weapon.footprint_half_size, position - center)
			if weapon.has("footprint_half_size") else sim.attack_reach(unit, victim, weapon))
		if center.distance_to(position) <= reach:
			sim.queue_strike_hit(ctx, weapon, victim, ctx.strike, ctx.damage_multiplier, false)
	if weapon.attacks_base and center.distance_to(sim.base_pos(enemy)) <= radius + float(sim.rules.layout.base_radius):
		sim.queue_base_hit(ctx.base_hits, enemy, float(weapon.damage) * float(ctx.damage_multiplier), unit)
