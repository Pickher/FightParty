extends "res://scripts/skills/skill.gd"
## 只调整无交战目标时的行军意图。成员各自索敌、停步开火和承伤。
func after_action(ctx: Dictionary) -> void:
	if not ctx.target.is_empty() or ctx.weapon_engaged or not ctx.moves.has(owner.id):
		return
	var step: Vector2 = ctx.moves[owner.id] - owner.pos
	if step.is_zero_approx():return
	var pull := Vector2.ZERO
	var spacing := float(config.spacing)
	for member_id in owner.get("squad_ids", []):
		if member_id == owner.id:continue
		var ally: Dictionary = ctx.sim.by_id.get(member_id, {})
		if ally.is_empty() or ally.team != owner.team or ally.hp <= 0:continue
		var offset: Vector2 = ally.pos - owner.pos
		if offset.length_squared() > spacing * spacing:
			pull += offset - offset.limit_length(spacing)
	if pull.is_zero_approx():return
	# 走在前方的成员放慢脚步，偏离路线的成员向内靠拢。既不倒退也不额外加速。
	var adjusted := step + pull.limit_length(0.65) * step.length()
	ctx.moves[owner.id] = ctx.sim.clamp_to_field(owner.pos + adjusted.limit_length(step.length()))
