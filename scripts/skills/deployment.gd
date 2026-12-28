extends "res://scripts/skills/skill.gd"
const Deployment = preload("res://scripts/skills/services/deployment_service.gd")

func _init() -> void:
	priority=30
	view_fields=["siege_state","siege_until_tick","siege_scan_tick","siege_scan_ids"]

func on_spawn(_sim) -> void:
	Deployment.initialize(state)
	if config.get("mode","") == "burrow" and config.get("cloak_when_ready",false):
		state.cloak_when_ready = true
		view_fields.append("cloak_when_ready")

## 仅在已部署时查询。发射器先保存弹体的隐形快照，再置 attack_emitted。
## 因此瞄准和取消出手不破隐，发射后用实际攻击时钟等待下一轮就绪。
static func cloaked_when_ready(unit: Dictionary) -> bool:
	if not unit.get("cloak_when_ready", false):
		return false
	return not unit.attack_emitted or (unit.attack_phase == "idle" and float(unit.cooldown) <= 0.00001)

## 配有架设武器的单位在选定本步武器前推进变形，避免刚架好仍用移动炮开火。
func before_target(ctx: Dictionary) -> bool:
	if not config.has("weapon") or not ctx.can_act:return false
	var sim = ctx.sim
	var weapon: Dictionary = config.weapon
	var target: Dictionary = sim._target(owner)
	var goal: Vector2 = sim.base_pos(1-int(owner.team)) if target.is_empty() else target.pos
	var reach: float = float(weapon.range)
	var base_in_range: bool = target.is_empty() and bool(weapon.attacks_base) and owner.pos.distance_to(goal)<=reach+float(sim.rules.layout.base_radius)
	var in_range: bool = owner.pos.distance_to(goal)<=reach or base_in_range
	ctx.can_act=Deployment.can_act(sim,owner,state,in_range,base_in_range,ctx.motion,
		{"config":config, "range":reach, "min_range":weapon.get("min_range",0),
		"target_layers":weapon.target_layers, "attacks_structures":weapon.attacks_structures})
	return false

func before_action(ctx: Dictionary) -> void:
	if config.has("weapon") or not ctx.can_act:return
	# 无目标时 goal 还可能是中央井或宝库路点。复用开火判定，不能凭路点距离埋地。
	var in_range: bool = ctx.weapon_engaged
	if state.siege_state == "mobile" and not in_range:
		state.siege_scan_ids.clear()
		state.siege_scan_tick = 0
		return
	# 埋地中和已埋地时仍扫描外围。使用本步有效射程，排除基地半径。
	var reach: float = ctx.weapon.range if ctx.target.is_empty() else ctx.reach
	ctx.can_act = Deployment.can_act(ctx.sim, owner, state, in_range, in_range and ctx.target.is_empty(), ctx.motion,
		{"config":config, "range":reach, "min_range":ctx.weapon.get("min_range",0),
		"target_layers":ctx.weapon.target_layers, "attacks_structures":ctx.weapon.attacks_structures})

func modify_weapon(_sim, weapon: Dictionary) -> Dictionary:
	if config.has("weapon") and state.get("siege_state","mobile")=="deployed":return config.weapon
	return weapon

func modify_search(_sim, weapon: Dictionary) -> Dictionary:
	# 移动模式也能发现架设炮射程附近的敌人；能否开火仍由当前武器判定。
	return config.weapon if config.has("weapon") else weapon

func movement_multiplier(_sim) -> float:
	return 1.0 if state.get("siege_state","mobile")=="mobile" else 0.0

func armor_bonus(sim) -> float:
	if not config.has("armor_override") or state.get("siege_state","mobile")!="deployed": return 0.0
	return float(config.armor_override)-float(sim.catalog[owner.kind].armor)
