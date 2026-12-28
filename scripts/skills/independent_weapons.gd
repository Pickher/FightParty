extends "res://scripts/skills/skill.gd"
const AttackCycle = preload("res://scripts/units/attack_cycle.gd")
const Sequences = preload("res://scripts/skills/services/attack_sequence_service.gd")
const AttackTypes = preload("res://scripts/attacks/attack_registry.gd")
const SupportEffects = preload("res://scripts/skills/services/zerg_support_effects.gd")

## 独立炮位共用载体的生命和攻速，各自保留目标和攻击时钟。
## 移动载体按已解锁炮组的目标层导航，实际开火全部交给炮位。
var _mobile_search: Dictionary = {}

func _init() -> void:
	priority=20

func on_spawn(sim) -> void:
	state.mounts=[]
	if config.get("mobile", false):
		state.battery_heading = 0.0 if owner.team == 0 else PI
		view_fields = ["battery_heading"]
		_mobile_search = sim.definitions[owner.kind].primary_weapon_data.duplicate()
		_mobile_search.target_layers = []
	_add_mounts(1)

func modify_search(_sim, weapon: Dictionary) -> Dictionary:
	return weapon if _mobile_search.is_empty() else _mobile_search

func on_tower_upgrade(_sim, level: int) -> void:
	_add_mounts(level)

## 只追加本级新解锁的炮位；发射中的武器仍按原索引取回自己的攻击周期。
func _add_mounts(level: int) -> void:
	for group_index in range(config.weapons.size()):
		var group: Dictionary = config.weapons[group_index]
		var unlock_levels: Array = group.get("unlock_levels", [])
		for i in range(int(group.count)):
			var required := int(unlock_levels[i]) if i < unlock_levels.size() else 1
			if required != level:continue
			if not _mobile_search.is_empty():
				_mobile_search.range = maxf(_mobile_search.range, group.weapon.range)
				for layer in group.weapon.target_layers:
					if not _mobile_search.target_layers.has(layer):_mobile_search.target_layers.append(layer)
			var mount := AttackCycle.create()
			mount.group_index=group_index
			if group.has("muzzle_offsets"):
				var offset: Array = group.muzzle_offsets[i]
				mount.muzzle_offset = Vector2(offset[0], offset[1])
			state.mounts.append(mount)

func can_damage_layer(layer: String) -> bool:
	for mount in state.mounts:
		var weapon: Dictionary = config.weapons[mount.group_index].weapon
		if float(weapon.damage) > 0 and weapon.target_layers.has(layer):
			return true
	return false

func valid_target(sim, target, weapon: Dictionary) -> bool:
	return target!=null and target.hp>0 and target.team!=owner.team and owner.pos.distance_to(target.pos)<=float(weapon.range) and sim._can_hit_unit(owner,target,weapon)

func pick_target(sim, weapon: Dictionary, assigned: Dictionary, candidates: Dictionary = {}) -> Dictionary:
	# 同一组炮位只做一次空间搜索，各炮位再按已有分配数、距离和稳定 ID 选敌。
	if not candidates.has(weapon.id):
		var pool := []
		for enemy in sim.nearby_team(owner.pos, float(weapon.range), 1-int(owner.team)):
			if valid_target(sim,enemy,weapon):pool.append(enemy)
		candidates[weapon.id] = pool
	var best: Dictionary = {}
	var best_load := 2147483647
	var best_distance := INF
	for enemy in candidates[weapon.id]:
		var target_load: int = int(assigned.get(enemy.id,0))
		# 全部炮位同时指向普通目标时，其优先级仍高于未分配的低威胁目标。
		if sim.low_threat(enemy):target_load += state.mounts.size()+1
		var distance: float = owner.pos.distance_squared_to(enemy.pos)
		if target_load<best_load or (target_load==best_load and (distance<best_distance or (is_equal_approx(distance,best_distance) and int(enemy.id)<int(best.get("id",2147483647))))):
			best=enemy
			best_load=target_load
			best_distance=distance
	return best

func before_target(ctx: Dictionary) -> bool:
	if config.get("mobile", false):return false
	_fire_mounts(ctx)
	ctx.sim._tick_attack_clock(owner,float(ctx.dt))
	return true

func before_action(ctx: Dictionary) -> void:
	if not config.get("mobile", false):return
	var direction: Vector2 = ctx.get("battery_aim", ctx.goal) - owner.pos
	if not direction.is_zero_approx():
		var turn := deg_to_rad(float(config.get("turn_degrees_per_second", 90))) * float(ctx.dt)
		state.battery_heading = rotate_toward(state.battery_heading, direction.angle(), turn)
	if ctx.can_act and ctx.armed:
		_fire_mounts(ctx)
	# 行军和保持间距仍走正常流程，不能让载体再发射一次同名主武器。
	ctx.armed = false

func on_interrupted(_sim) -> void:
	for mount in state.mounts:
		AttackCycle.cancel_attack(mount)
		mount.locked_target_id = 0

func on_attack(ctx: Dictionary) -> bool:
	var index := int(ctx.get("mount",-1))
	if index >= 0 and state.mounts[index].has("muzzle_offset"):
		# 按出膛当步的位置和舰首方向计算真实弹道起点，拦截也沿同一条路径判定。
		var mount: Dictionary = state.mounts[index]
		var offset: Vector2 = mount.muzzle_offset
		ctx.source_position += offset.rotated(float(state.get("battery_heading",0.0)))
		# 双联炮每对弹体同刻发射，分别从指向目标的左右两管出膛。
		var spacing := float(config.weapons[mount.group_index].get("barrel_spacing",0.0))
		if spacing > 0.0:
			var aim: Vector2 = ctx.source_position.direction_to(ctx.goal)
			if aim.is_zero_approx():aim = Vector2.from_angle(state.battery_heading)
			ctx.source_position += aim.orthogonal() * spacing * (-0.5 if int(ctx.strike) % 2 == 0 else 0.5)
	return false

func _fire_mounts(ctx: Dictionary) -> void:
	var sim = ctx.sim
	var mobile := not _mobile_search.is_empty()
	var carrier_rate: float = sim.skill_system.attack_rate(sim, owner)
	var assigned: Dictionary = {}
	var candidates: Dictionary = {}
	var weapons: Array[Dictionary] = []
	var enemy := 1 - int(owner.team)
	var base: Vector2 = sim.base_pos(enemy) if mobile else Vector2.ZERO
	var base_distance: float = owner.pos.distance_to(base) - float(sim.rules.layout.base_radius) if mobile else INF
	# 各组只计算一次射程减益。联合索敌没有发现敌人时无需逐组重扫。
	for group in config.weapons:
		var weapon: Dictionary = group.weapon
		if mobile:
			weapon = ctx.weapon if weapon.id == ctx.weapon.id else SupportEffects.weapon(sim, owner, weapon)
			if ctx.target.is_empty():candidates[weapon.id] = []
		weapons.append(weapon)
	# 先统计仍有效的锁定。低威胁锁定仅在出现普通目标时让位。
	for mount in state.mounts:
		var weapon: Dictionary = weapons[mount.group_index]
		var locked = sim.by_id.get(int(mount.locked_target_id))
		if valid_target(sim,locked,weapon):assigned[locked.id]=int(assigned.get(locked.id,0))+1
		else:mount.locked_target_id=0
	for index in range(state.mounts.size()):
		var mount: Dictionary = state.mounts[index]
		var group: Dictionary = config.weapons[int(mount.group_index)]
		var weapon: Dictionary = weapons[mount.group_index]
		var rate := carrier_rate * float(group.get("attack_speed_multiplier", 1.0))
		AttackCycle.tick_attack(mount, float(ctx.dt), rate)
		# 已开火的炮位由发射序列持续使用同一个目标，本轮不会重分配剩余弹药。
		if mobile and (mount.attack_phase == "firing" or mount.cooldown > 0.00001):continue
		var target = sim.by_id.get(int(mount.locked_target_id))
		if target==null or sim.low_threat(target):
			var next := pick_target(sim,weapon,assigned,candidates)
			if target==null or (not next.is_empty() and not sim.low_threat(next)):
				if target!=null:
					assigned[target.id]-=1
					mount.locked_target_id=0
				target=next
				if not target.is_empty():assigned[target.id]=int(assigned.get(target.id,0))+1
		# 载体可能正在瞄准飞机，对地炮组仍能在射程内攻击基地。
		if target.is_empty() and weapon.attacks_base and base_distance <= float(weapon.range):
			target = {"id":-1 - enemy, "pos":base}
		var eligible: bool = not target.is_empty() and float(weapon.damage)>0
		var target_id: int = int(target.id) if eligible else 0
		var attack_behavior := AttackTypes.for_weapon(weapon)
		if attack_behavior.is_continuous():
			if eligible:
				var beam: Dictionary = ctx.duplicate()
				beam.weapon=weapon
				beam.target=target
				beam.damage_multiplier=sim.skill_system.damage_multiplier(beam)
				attack_behavior.tick(beam,mount,weapon,target,target_id)
			continue
		if not AttackCycle.ready_to_fire(mount,weapon,target_id,eligible):continue
		mount.locked_target_id=target_id
		var shot: Dictionary = ctx.duplicate()
		shot.target=target
		shot.weapon=weapon
		shot.goal=target.pos
		shot.damage_multiplier=sim.skill_system.damage_multiplier(shot)
		Sequences.launch(shot,mount,index)

func contributes_damage() -> bool:return true
