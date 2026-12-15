extends "res://scripts/skills/skill.gd"
## 满库存按武器的多段时间表连发。单发与补充共用一个计时器，脱战也继续补充。
const EPSILON := 0.000001
var capacity: int
var refill_seconds: float

func _init() -> void:
	view_fields = ["ammo_count"]

func on_spawn(sim) -> void:
	var mode = sim.definitions[owner.kind].weapons[config.mode_id]
	capacity = mode.hit_count
	refill_seconds = mode.interval
	state.ammo_count = capacity
	state.next_ammo_at = -1.0

func _refill(now: float) -> void:
	while state.ammo_count < capacity and state.next_ammo_at <= now + EPSILON:
		state.ammo_count += 1
		state.next_ammo_at = -1.0 if state.ammo_count == capacity else state.next_ammo_at + refill_seconds

func on_survived(ctx: Dictionary) -> void:
	_refill(float(ctx.sim.tick) * ctx.dt)

func before_action(ctx: Dictionary) -> void:
	if not ctx.weapon_engaged or not ctx.armed or ctx.weapon.id != config.mode_id:
		return
	# 本步末尾可能还有上一轮的尾弹等待发射。
	if owner.attack_phase != "idle":
		ctx.armed = false
		return
	var start: float = float(ctx.sim.tick - 1) * ctx.dt
	_refill(start)
	var delay := 0.0
	if state.ammo_count == 0:
		delay = float(state.next_ammo_at) - start
		if delay > ctx.dt + EPSILON:
			ctx.armed = false
			return
	# 只修改这一轮的副本。补充间隔由库存管理，不能再叠加普通武器冷却。
	var weapon: Dictionary = ctx.weapon.duplicate()
	weapon.interval = 0.0
	if state.ammo_count <= 1:
		weapon.hit_count = 1
		weapon.windup = 0.0
		weapon.strike_offsets = []
		# 序列按攻速倍率推进，抵消该倍率可在本步内精确到补充时刻。
		weapon.attack_duration = delay * ctx.sim.skill_system.attack_rate(ctx.sim, owner)
	elif state.ammo_count < capacity:
		weapon.hit_count = state.ammo_count
		weapon.attack_duration *= float(state.ammo_count) / capacity
	ctx.weapon = weapon

func on_attack(ctx: Dictionary) -> bool:
	if ctx.weapon.id != config.mode_id:
		return false
	var now: float = float(ctx.sim.tick - 1) * ctx.dt + ctx.fire_offset
	_refill(now)
	if state.ammo_count == 0:
		return true
	state.ammo_count -= 1
	# 只扣实际发出的弹。连发中断时从最后一发起计，单发保留已开始的补充进度。
	if state.next_ammo_at < 0.0 or ctx.strike > 0:
		state.next_ammo_at = now + refill_seconds
	return false
