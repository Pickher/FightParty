extends "res://scripts/attacks/attack_behavior.gd"
## 定点燃烧型。武器伤害和轻甲加成均按秒配置，每瓶独立保存出手时的落点和归属。
## 不保存攻击者或目标的实体，飞行和燃烧都能在双方离场后继续。
const EPS := 0.000001

func type_id() -> String:
	return "incendiary"

func expected_dps(sim, weapon: Dictionary, victim: Dictionary) -> float:
	# 单一目标全程停留在火区内的理论上限。
	return super.expected_dps(sim, weapon, victim) * float(weapon.delivery.duration)

func emit(ctx: Dictionary, sequence: Dictionary) -> void:
	var delivery: Dictionary = ctx.weapon.delivery
	if delivery.tick_interval <= 0.0 or delivery.duration <= 0.0:
		push_error("燃烧区域的持续时间和结算间隔必须大于零")
		return
	ctx.sim.incendiaries.append({
		"source_id": sequence.source_id, "kind": sequence.kind, "team": sequence.team,
		"source": ctx.source_position, "center": ctx.goal, "cloaked": ctx.sim.is_cloaked(ctx.unit),
		"projectile": true, "death_style": "burn", "weapon": sequence.weapon, "multiplier": sequence.damage_multiplier,
		"age": -float(ctx.fire_offset), "flight": float(delivery.seconds),
		"radius": float(delivery.radius), "duration": float(delivery.duration), "pulse": 0
	})

func advance(sim, frame: Dictionary) -> void:
	if sim.incendiaries.is_empty():
		return
	var active: Array[Dictionary] = []
	for area in sim.incendiaries:
		var previous: float = area.age
		area.age = previous + float(frame.dt)
		var period: float = area.weapon.delivery.tick_interval
		var end: float = area.flight + area.duration
		# 按出手时刻推导结算时间，避免取整或逐次减计时造成漂移。
		# 落地无直击伤害，末次结算包含火区到期的瞬间。
		var elapsed: float = int(area.pulse) * period
		while elapsed + EPS < float(area.duration):
			var due := minf(end, float(area.flight) + elapsed + period)
			if due > float(area.age) + EPS:
				break
			var fraction := clampf((due - previous) / float(frame.dt), 0.0, 1.0)
			_burn(sim, frame, area, fraction, minf(period, float(area.duration) - elapsed))
			area.pulse += 1
			elapsed = int(area.pulse) * period
		if float(area.age) + EPS < end:
			active.append(area)
	sim.incendiaries = active

func _burn(sim, frame: Dictionary, area: Dictionary, fraction: float, seconds: float) -> void:
	var enemy := 1 - int(area.team)
	var weapon: Dictionary = area.weapon
	var radius: float = area.radius
	var center: Vector2 = area.center
	var scale := seconds * float(area.multiplier)
	# 桶中是步初位置，精筛时取本次结算瞬间的位置。离开火区后不附带灼烧。
	for victim in sim.nearby_team(center, radius + float(frame.motion_margin), enemy):
		if not sim._weapon_affects_unit(area, victim, weapon):
			continue
		var position: Vector2 = frame.moves.get(victim.id, victim.pos)
		if not sim.teleports.has(victim.id):
			position = victim.pos.lerp(position, fraction)
		if center.distance_squared_to(position) > radius * radius:
			continue
		var raw: float = sim.raw_damage(weapon, victim.kind) * scale
		sim.queue_weapon_hit(frame.hits, victim, weapon, raw, false, scale, 0, area)
		sim.damage_done[int(area.team)] += sim.expected_damage(weapon, victim) * scale
	if weapon.attacks_base and center.distance_to(sim.base_pos(enemy)) <= radius + float(sim.rules.layout.base_radius):
		sim.queue_base_hit(frame.base_hits, enemy, float(weapon.damage) * scale, area)
