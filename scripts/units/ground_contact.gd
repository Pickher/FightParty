extends RefCounted
## 战场地面占位。读取已决定的行动，只修正位置，不修改攻击、施法或技能状态。
const CELL := 2.0
const EPS := 0.00005
const MAX_PUSH_DEPTH := 8
# 防止把旧阵容重叠、闪现重叠一次变成很大的瞬移。
const MAX_SHOVE := 1.0
const DETOUR_PROBE := 2.5
const DETOUR_SWITCH_AFTER := 4
const DETOUR_ANGLES := [0.85, 1.22, PI * 0.5, 1.83, 2.09, 2.45, 2.70]

class Body:
	var id: int
	var point: Vector2
	var radius: float
	var kind: String
	var massive: bool
	var structure: bool
	var fixed: bool
	var forward: int
	var target := -1
	var reach := INF

	# 当这个实体是当前探测的候选时，缓存不随探测方向改变的两项。
	var offset: Vector2
	var contact_term: float

var bodies: Dictionary[int, Body] = {}
var buckets: Dictionary[Vector2i, Array] = {}
var _candidates: Array[Body] = []
var _probe_body: Body
var _probe_start: Vector2
var _probe_ignored := -1
var _probe_length := 0.0
var max_radius := 0.0

static func passes_under(first_kind: String, first_massive: bool, first_fixed: bool,
		second_kind: String, second_massive: bool, second_fixed: bool) -> bool:
	return not first_fixed and not second_fixed and (
		(first_kind == "colossus" and not second_massive) or
		(second_kind == "colossus" and not first_massive))

func _key(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / CELL), floori(point.y / CELL))

func _add(body: Body, key: Vector2i) -> void:
	if not buckets.has(key):
		buckets[key] = []
	buckets[key].append(body)

func _set_point(id: int, point: Vector2) -> void:
	var body := bodies[id]
	var key := _key(body.point)
	var next_key := _key(point)
	if key != next_key:
		buckets[key].erase(body)
		if buckets[key].is_empty():
			buckets.erase(key)
		_add(body, next_key)
	body.point = point
	# 同格位移、推挤与回滚也会改变相对位置。
	_probe_body = null

# 只保留一个起点的候选。前进、滑动和多角度绕行共享以起点为圆心的搜索范围。
func _prepare_probe(body: Body, start: Vector2, length: float, ignored: int) -> void:
	_probe_body = body
	_probe_start = start
	_probe_ignored = ignored
	# 预留归一化和浮点运算的微小误差，等长的相邻试探可以复用。
	_probe_length = length + EPS
	_candidates.clear()
	var reach := body.radius + _probe_length
	var margin := Vector2.ONE * (reach + max_radius)
	var low := _key(start - margin)
	var high := _key(start + margin)
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			var bucket = buckets.get(Vector2i(x, y))
			if bucket == null:
				continue
			for other: Body in bucket:
				if other == body or other.id == ignored:
					continue
				var offset := start - other.point
				var distance_sq := offset.length_squared()
				var limit := reach + other.radius
				if distance_sq > limit * limit:
					continue
				if passes_under(body.kind, body.massive, body.structure, other.kind, other.massive, other.structure):
					continue
				var contact := body.radius + other.radius
				# 兼容少数旧兵种按圆心配置、短于体积之和的近战距离；仅对其当前敌方目标。
				if ignored < 0 and body.target == other.id:
					contact = minf(contact, body.reach)
				contact = maxf(0.0, contact - EPS)
				other.offset = offset
				other.contact_term = distance_sq - contact * contact
				_candidates.append(other)

# 返回沿本步路径最早接触的实体，用稳定编号破除等距平局。允许从既有重叠向外离开。
# 仅判断能否通过的绕行探测使用 any_hit，命中即停。
func _first_block(id: int, start: Vector2, end: Vector2, ignored: int = -1, any_hit: bool = false) -> Dictionary:
	var delta := end - start
	var length_sq := delta.length_squared()
	if length_sq <= EPS * EPS:
		return {}
	var body := bodies[id]
	if body != _probe_body or start != _probe_start or ignored != _probe_ignored or length_sq > _probe_length * _probe_length:
		_prepare_probe(body, start, sqrt(length_sq), ignored)
	var best := 1.0
	var other_id := -1
	for other in _candidates:
		var toward := other.offset.dot(delta)
		if toward >= 0.0:
			continue
		var discriminant := toward * toward - length_sq * other.contact_term
		if discriminant <= 0.0:
			continue
		var time := maxf(0.0, (-toward - sqrt(discriminant)) / length_sq)
		if time < best or (time == best and other_id >= 0 and other.id < other_id):
			best = time
			other_id = other.id
			if any_hit:
				break
	return {"id":other_id, "time":best} if other_id >= 0 else {}

func _blocked(id: int, start: Vector2, end: Vector2) -> bool:
	return not _first_block(id, start, end, -1, true).is_empty()

func _shove(sim, id: int, parent: int, center: Vector2, side: Vector2, originals: Dictionary, depth: int) -> bool:
	var body := bodies[id]
	if body.fixed or body.massive or originals.has(id) or depth >= MAX_PUSH_DEPTH:
		return false
	var point: Vector2 = body.point
	var offset := point - center
	var reach := float(body.radius) + float(bodies[parent].radius) + EPS
	var projection := offset.dot(side)
	var disc := reach * reach - (offset.length_squared() - projection * projection)
	if disc < 0.0:
		return false
	var amount := -projection + sqrt(disc)
	if amount <= EPS or amount > MAX_SHOVE:
		return false
	var destination := point + side * amount
	if destination != sim.clamp_to_field(destination):
		return false
	originals[id] = point
	# 推力只从巨型前进产生。被推单位将挤压沿同一方向传给身边的普通单位。
	for _attempt in range(MAX_PUSH_DEPTH):
		var blocker := _first_block(id, point, destination, parent)
		if blocker.is_empty():
			_set_point(id, destination)
			return true
		if not _shove(sim, int(blocker.id), id, destination, side, originals, depth + 1):
			return false
	return false

func _push(sim, id: int, start: Vector2, end: Vector2, axis: Vector2, first: Dictionary) -> bool:
	var side := Vector2(-axis.y, axis.x)
	# 正反阵营都用「上/下」打破正后方接触的平局，战场镜像不改变分流。
	if side.y < -EPS or (absf(side.y) <= EPS and signf(side.x) != float(bodies[id].forward)):
		side = -side
	var offset: Vector2 = bodies[first.id].point - end
	if offset.dot(side) < -EPS:
		side = -side
	for normal in [side, -side]:
		var originals: Dictionary = {id:start}
		var blocker := first
		for _attempt in range(MAX_PUSH_DEPTH):
			if not _shove(sim, int(blocker.id), id, end, normal, originals, 0):
				break
			blocker = _first_block(id, start, end)
			if blocker.is_empty():
				_set_point(id, end)
				return true
		for changed in originals:
			_set_point(int(changed), originals[changed])
	return false

# 只在前路发生碰撞后探测局部侧翼，不为所有单位计算全图路径。
func _free_length(sim, id: int, start: Vector2, direction: Vector2, length: float) -> float:
	var end: Vector2 = sim.clamp_to_field(start + direction * length)
	# 边界处不能把被截短或扭曲的移动误算为一条可走的侧路。
	var available := (end - start).dot(direction)
	var hit := _first_block(id, start, end)
	return available * float(hit.get("time", 1.0))

func _begin_detour(sim, id: int, start: Vector2, axis: Vector2) -> Dictionary:
	var side := Vector2(-axis.y, axis.x)
	# 平局使用稳定编号分流；不受当前帧的细小坐标变化影响。
	if side.y < -EPS or (absf(side.y) <= EPS and signf(side.x) != float(bodies[id].forward)):
		side = -side
	var left := _free_length(sim, id, start, side, DETOUR_PROBE)
	var right := _free_length(sim, id, start, -side, DETOUR_PROBE)
	if right > left + 0.05 or (absf(right - left) <= 0.05 and id % 2 == 0):
		side = -side
	return {"axis":axis, "side":side, "blocked":0, "last_angle":0}

func _follow_detour(sim, id: int, start: Vector2, budget: float, route: Dictionary) -> bool:
	var axis: Vector2 = route.axis
	var side: Vector2 = route.side
	# 已经沿墙成功走过的方向先试，避免密集队列每帧重复扫同样的失败角度。
	var last := int(route.last_angle)
	for attempt in range(DETOUR_ANGLES.size()):
		var index := last if attempt == 0 else (attempt - 1 if attempt <= last else attempt)
		var angle := float(DETOUR_ANGLES[index])
		var direction := axis * cos(angle) + side * sin(angle)
		var end: Vector2 = sim.clamp_to_field(start + direction * budget)
		var advance: Vector2 = end - start
		if advance.dot(side) < budget * 0.25 or _blocked(id, start, end):
			continue
		_set_point(id, end)
		route.blocked = 0
		route.last_angle = index if angle <= PI * 0.5 else 0
		return true
	route.blocked = int(route.blocked) + 1
	if int(route.blocked) >= DETOUR_SWITCH_AFTER:
		route.side = -side
		route.blocked = 0
		route.last_angle = 0
	return false

func _walk(sim, id: int, delta: Vector2, spacing_only: bool, goal, detours: Dictionary) -> void:
	var body := bodies[id]
	var start: Vector2 = body.point
	var end: Vector2 = sim.clamp_to_field(start + delta)
	var block := _first_block(id, start, end)
	if goal != null and not spacing_only and not body.massive:
		var aim: Vector2 = Vector2(goal) - start
		var axis := aim.normalized()
		var route: Dictionary = detours.get(id, {})
		var corridor: float = minf(aim.length(), DETOUR_PROBE)
		var budget := delta.length()
		if not route.is_empty() and axis.dot(Vector2(route.axis)) <= 0.25:
			# 目标转到旁边或身后，不跟随旧路线兜圈。
			detours.erase(id)
			route = {}
		if not route.is_empty():
			var ahead := _first_block(id, start, sim.clamp_to_field(start + axis * corridor))
			if ahead.is_empty() or ahead.id == body.target:
				detours.erase(id)
				end = sim.clamp_to_field(start + axis * minf(aim.length(), budget))
				block = _first_block(id, start, end)
			elif block.is_empty() or block.id != body.target:
				# 若只看眼前一步，部队会刚侧移又朝目标折回。保持这侧直到前方走廊畅通。
				_follow_detour(sim, id, start, budget, route)
				return
		if not block.is_empty() and block.id != body.target and corridor > EPS:
			route = _begin_detour(sim, id, start, axis)
			detours[id] = route
			if _follow_detour(sim, id, start, budget, route):
				return
			_set_point(id, start.lerp(end, float(block.time)))
			return
	detours.erase(id)
	if block.is_empty():
		_set_point(id, end)
		return
	# 追击时先走到目标的接触点。只有遇到其他挡路者才需要挤推或绕行。
	if spacing_only or block.id == body.target:
		_set_point(id, start.lerp(end, float(block.time)))
		return
	var axis := delta.normalized()
	if body.massive and body.kind != "colossus" and _push(sim, id, start, end, axis, block):
		return
	# 普通行走不移动挡路者。尝试朝挡路者的外侧滑动，不足时停在接触边缘。
	var side := Vector2(-axis.y, axis.x)
	if side.y < -EPS or (absf(side.y) <= EPS and signf(side.x) != float(body.forward)):
		side = -side
	var obstacle: Vector2 = bodies[block.id].point - start
	if obstacle.dot(side) > EPS:
		side = -side
	for angle in [PI / 4.0, PI * 0.44, PI * 0.5]:
		for normal in [side, -side]:
			var direction: Vector2 = axis * cos(angle) + normal * sin(angle)
			var detour: Vector2 = sim.clamp_to_field(start + direction * delta.length())
			if start.distance_squared_to(detour) > EPS * EPS and not _blocked(id, start, detour):
				_set_point(id, detour)
				return
	_set_point(id, start.lerp(end, float(block.time)))

func resolve(sim, moves: Dictionary, contacts: Dictionary = {}, spacing: Dictionary = {},
		goals: Dictionary = {}, detours: Dictionary = {}) -> void:
	for id in detours.keys():
		if not goals.has(id) or not moves.has(id) or sim.teleports.has(id) or spacing.has(id):
			detours.erase(id)
	var walkers: Array[int] = []
	for id in moves:
		var unit: Dictionary = sim.by_id.get(id, {})
		if not unit.is_empty() and unit.hp > 0 and not sim.teleports.has(id) and sim.catalog[unit.kind].layer == "ground" and not sim.is_structure(unit):
			if Vector2(moves[id]).distance_squared_to(unit.pos) > EPS * EPS:
				walkers.append(int(id))
	if walkers.is_empty():
		return
	for unit in sim.units:
		if unit.hp <= 0 or sim.catalog[unit.kind].layer != "ground":
			continue
		var id := int(unit.id)
		var body := Body.new()
		body.id = id
		body.radius = sim.body_radius(unit)
		max_radius = maxf(max_radius, body.radius)
		body.point = moves[id] if sim.teleports.has(id) and moves.has(id) else unit.pos
		body.kind = unit.kind
		body.massive = sim.has_tag(unit,"massive")
		body.structure = sim.is_structure(unit)
		body.fixed = body.structure or sim.teleports.has(id)
		body.forward = 1 if unit.team == 0 else -1
		if contacts.has(id):
			body.target = int(contacts[id][0])
			body.reach = float(contacts[id][1])
		bodies[id] = body
		_add(body, _key(body.point))
	walkers.sort()
	for id in walkers:
		var original: Vector2 = sim.by_id[id].pos
		_walk(sim, id, Vector2(moves[id]) - original, spacing.has(id), goals.get(id), detours)
	for id in bodies:
		if sim.teleports.has(id):
			continue
		var point: Vector2 = bodies[id].point
		if moves.has(id) or point != sim.by_id[id].pos:
			moves[id] = point
