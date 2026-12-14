extends RefCounted
## 空中单位按本步预计落点避让。飞行、治疗、护航和停火共用同一套圆形占位。
const EPS := 0.00001
const PASSES := 3

class Body:
	var unit: Dictionary
	var radius: float
	var point: Vector2
	var budget := -1.0

	func _init(sim, flyer: Dictionary, moves: Dictionary) -> void:
		unit = flyer
		radius = sim.body_radius(unit)
		point = moves.get(unit.id, unit.pos)
		if sim.teleports.has(unit.id) or unit.get("siege_state", "mobile") != "mobile" \
				or unit.get("watch_state", "mobile") != "mobile" or unit.has("yamato_target"):
			budget = 0.0

	# 只在实际接触后查移速。即使同点出生，也要逐步分开；保留技能给出的加速位移。
	func can_shift(sim, dt: float) -> bool:
		if budget < 0.0:
			budget = maxf(point.distance_to(unit.pos), sim._march_speed(unit) * dt)
		return budget > 0.0

	func shift(sim, normal: Vector2, amount: float, slide: bool = true) -> void:
		var delta: Vector2 = point - unit.pos
		var adjusted := delta + normal * amount
		# 正对挡路的机体时给一点侧向速度，避免后排一直停在原处。
		if slide and adjusted.length_squared() < delta.length_squared() * 0.01:
			var side := Vector2(-normal.y, normal.x)
			if side.y < 0.0:
				side = -side
			adjusted += side * (0.5 * delta.length() if int(unit.id) % 2 == 0 else -0.5 * delta.length())
		point = sim.clamp_to_field(unit.pos + adjusted.limit_length(budget))

static func can_collide(sim, a: Dictionary, b: Dictionary) -> bool:
	# 拦截机可以出入母舰、掠过目标，仅与其他拦截机相互避让。
	if a.has("strafe_phase") != b.has("strafe_phase"):
		return false
	return a.team == b.team or (sim.is_visible_to(a.team, b) and sim.is_visible_to(b.team, a))

static func _separate(sim, a: Body, b: Body, dt: float) -> bool:
	var offset := a.point - b.point
	var contact := a.radius + b.radius
	if offset.length_squared() >= contact * contact:
		return false
	if not can_collide(sim, a.unit, b.unit):
		return false
	var free_a := a.can_shift(sim, dt)
	var free_b := b.can_shift(sim, dt)
	if not free_a and not free_b:
		return false
	var start: Vector2 = a.unit.pos - b.unit.pos
	# 高速相向移动不互换位置。完全重合时用稳定编号决定上下方向。
	var axis := start if offset.dot(start) < 0.0 or offset.is_zero_approx() else offset
	var normal := axis.normalized() if axis.length_squared() > EPS * EPS else (Vector2.UP if a.unit.id < b.unit.id else Vector2.DOWN)
	var overlap := contact - offset.dot(normal)
	if overlap <= EPS:
		return false
	if free_a and free_b:
		# 优先退回本步主动挤入的部分，避免把悬停开火的前排一路推走。
		var approach_a := normal.dot(a.unit.pos - a.point)
		var approach_b := normal.dot(b.point - b.unit.pos)
		var share := clampf((overlap + approach_a - approach_b) * 0.5, 0.0, overlap)
		# 两架一起靠拢同一跟随点时，贴边即可，避免在目标旁不断绕圈。
		if share > EPS:
			a.shift(sim, normal, share, approach_b <= EPS)
		if overlap - share > EPS:
			b.shift(sim, -normal, overlap - share, approach_a <= EPS)
	elif free_a:
		a.shift(sim, normal, overlap)
	else:
		b.shift(sim, -normal, overlap)
	return true

static func resolve(sim, flyers: Array[Dictionary], moves: Dictionary, dt: float) -> void:
	if flyers.size() < 2:
		return
	var bodies: Array[Body] = []
	var cell := 1.0
	for unit in flyers:
		if unit.hp <= 0 or sim.self_destruct.has(unit.id):
			continue
		var body := Body.new(sim, unit, moves)
		cell = maxf(cell, body.radius * 2.0)
		bodies.append(body)
	# 桶边长至少覆盖最大直径，只与相邻桶里已登记的飞机比较。
	for _pass in range(PASSES):
		var buckets := {}
		var changed := false
		for body in bodies:
			var key := Vector2i((body.point / cell).floor())
			for x in range(key.x - 1, key.x + 2):
				for y in range(key.y - 1, key.y + 2):
					var nearby = buckets.get(Vector2i(x, y))
					if nearby == null:
						continue
					for other in nearby:
						if _separate(sim, body, other, dt):
							changed = true
			key = Vector2i((body.point / cell).floor())
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(body)
		if not changed:
			break
	for body in bodies:
		if body.point != body.unit.pos or moves.has(body.unit.id):
			moves[body.unit.id] = body.point
