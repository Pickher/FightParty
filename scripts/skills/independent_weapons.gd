extends "res://scripts/skills/skill.gd"
const AttackCycle = preload("res://scripts/units/attack_cycle.gd")
const Sequences = preload("res://scripts/skills/services/attack_sequence_service.gd")
const AttackTypes = preload("res://scripts/attacks/attack_registry.gd")

## 一组可复用的驻军炮位：count 决定独立炮位数量，weapon 决定每套武器。
## 不生成可走出建筑的友军实体；建筑被摧毁时全部炮位随组件回收。
func _init() -> void:
	priority=20

func on_spawn(_sim) -> void:
	state.mounts=[]
	_add_mounts(1)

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
			var mount := AttackCycle.create()
			mount.group_index=group_index
			state.mounts.append(mount)

func can_damage_layer(layer: String) -> bool:
	for mount in state.mounts:
		var weapon: Dictionary = config.weapons[mount.group_index].weapon
		if float(weapon.damage) > 0 and weapon.target_layers.has(layer):
			return true
	return false

func valid_target(sim, target, weapon: Dictionary) -> bool:
	return target!=null and target.hp>0 and target.team!=owner.team and owner.pos.distance_to(target.pos)<=float(weapon.range) and sim._can_hit_unit(owner,target,weapon)

func pick_target(sim, weapon: Dictionary, assigned: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_load := 2147483647
	var best_distance := INF
	for enemy in sim.nearby_team(owner.pos,float(weapon.range),1-int(owner.team)):
		if not valid_target(sim,enemy,weapon):continue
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
	var sim = ctx.sim
	var structure_rate: float = sim.skill_system.attack_rate(sim, owner)
	var assigned: Dictionary = {}
	# 先统计仍有效的锁定。低威胁锁定仅在出现普通目标时让位。
	for mount in state.mounts:
		var weapon: Dictionary = config.weapons[int(mount.group_index)].weapon
		var locked = sim.by_id.get(int(mount.locked_target_id))
		if valid_target(sim,locked,weapon):assigned[locked.id]=int(assigned.get(locked.id,0))+1
		else:mount.locked_target_id=0
	for index in range(state.mounts.size()):
		var mount: Dictionary = state.mounts[index]
		var group: Dictionary = config.weapons[int(mount.group_index)]
		var weapon: Dictionary = group.weapon
		var target = sim.by_id.get(int(mount.locked_target_id))
		if target==null or sim.low_threat(target):
			var next := pick_target(sim,weapon,assigned)
			if target==null or (not next.is_empty() and not sim.low_threat(next)):
				if target!=null:
					assigned[target.id]-=1
					mount.locked_target_id=0
				target=next
				if not target.is_empty():assigned[target.id]=int(assigned.get(target.id,0))+1
		var eligible: bool = target!=null and not target.is_empty() and float(weapon.damage)>0
		var rate := structure_rate * float(group.get("attack_speed_multiplier", 1.0))
		AttackCycle.tick_attack(mount, float(ctx.dt), rate)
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
	sim._tick_attack_clock(owner,float(ctx.dt))
	return true

func contributes_damage() -> bool:return true
