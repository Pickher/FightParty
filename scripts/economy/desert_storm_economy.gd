extends RefCounted
## 主对抗经济。数值来自 rules.economy；资源、占领与支付时钟独立于战斗武器。
var config: Dictionary
var gas: Array = []
var cores: Array = [0, 0]
var gasworks: Array = []
var center_owner: int = -1
var tide_site := 0
var last_income_tick: int = 0
var last_scan_tick: int = -1
var last_tier: int = 0

func _init(settings: Dictionary) -> void:
	config = settings.duplicate(true)
	# 只有旧版原型定义了气厂。潮汐枢纽不创建这项资源的余额或生产设施。
	if config.has("gasworks_fraction"):
		gas = [0, 0]
		gasworks = [0, 0]

func uses_gas() -> bool:
	return not gas.is_empty()

## 招募、进化、退款与整套阵容报价始终使用同一组资源键。
func price(stats: Dictionary = {}) -> Dictionary:
	var result := {"minerals":int(stats.get("cost",0)), "cores":int(stats.get("core_cost",0))}
	if uses_gas():
		result.gas = int(stats.get("gas_cost", 0))
	return result

func wallet(team: int, minerals: int) -> Dictionary:
	var result := {"minerals":minerals, "cores":int(cores[team])}
	if uses_gas():
		result.gas = int(gas[team])
	return result

func base_income(wave: int) -> int:
	var amount := 0
	for tier in config.income_tiers:
		if wave >= int(tier.wave): amount = int(tier.minerals)
	return amount

func gasworks_limit(wave: int) -> int:
	if not uses_gas():return 0
	return int(config.gasworks_expanded_limit) if wave >= int(config.gasworks_unlock_wave) else int(config.gasworks_initial_limit)

func rates(team: int, wave: int) -> Dictionary:
	var paying := wave < int(config.income_stop_wave)
	var base := base_income(wave) if paying else 0
	var income := {"minerals":base + (int(config.center_bonus) if paying and center_owner == team else 0)}
	if uses_gas():
		income.gas = roundi(base * float(config.gasworks_fraction) * int(gasworks[team]))
		income.minerals -= income.gas
	return income

## 按波次统计最后一次出兵前还能收到的基础收入。同一 tick 先出兵后发薪，不能预算最后一笔。
## 只统计有保证的基础收入，不预支占井奖励。
func recruitment_income(wave: int, next_wave_tick: int, wave_ticks: int, tick_rate: int, wave_limit: int) -> Dictionary:
	var interval := maxi(1, int(float(config.income_seconds) * tick_rate))
	var payday := last_income_tick + interval
	var budget := {"minerals":0}
	if uses_gas():budget.gas = 0
	for stage in range(wave, mini(wave_limit, int(config.income_stop_wave))):
		var payments := maxi(0, ceili(float(next_wave_tick - payday) / interval))
		var income := base_income(stage)
		budget.minerals += payments * income
		if uses_gas():
			var plants := mini(2, gasworks_limit(stage))
			budget.gas += payments * roundi(income * float(config.gasworks_fraction) * plants)
		payday += payments * interval
		next_wave_tick += wave_ticks
	return budget

func set_gasworks(sim, team: int, count: int) -> String:
	if not uses_gas():return "未知操作"
	if team < 0 or team > 1: return "无效阵营"
	if sim.finished or stopped(sim): return "经济已停止"
	if count < 0 or count > gasworks_limit(sim.wave): return "超出当前气厂上限"
	gasworks[team] = count
	sim._log(team,{"type":"gasworks", "count":count})
	return ""

## 当前没有指挥官阵营，采用参考图无阵营的 1:1、无限次兑换。
func exchange_gas(sim, team: int) -> String:
	if not uses_gas():return "未知操作"
	if team < 0 or team > 1: return "无效阵营"
	if sim.finished: return "对局已结束"
	var amount: int = int(gas[team])
	if amount <= 0: return "没有可兑换的瓦斯"
	gas[team] = 0
	sim.minerals[team] += amount
	sim._log(team,{"type":"exchange_gas", "amount":amount})
	return ""

func reward_outpost(sim, team: int) -> void:
	if config.has("outpost_minerals"):
		sim.minerals[team] += int(config.outpost_minerals)
		sim.events.append({"type":"outpost_reward","team":team,"amount":int(config.outpost_minerals)})
		return
	cores[team] += int(config.outpost_core_reward)
	sim.events.append({"type":"core_reward", "team":team, "amount":int(config.outpost_core_reward)})

func center_active(wave: int) -> bool:
	return wave >= int(config.center_unlock_wave)

## 第一波走北井，每个周期换边并清空旧归属。手动增援不改变潮汐。
func begin_wave(sim) -> void:
	if not config.has("tide_sites") or stopped(sim):return
	var index: int = floori(float(sim.wave - 1) / int(config.tide_period)) % config.tide_sites.size()
	if tide_site == index:return
	tide_site = index
	center_owner = -1
	last_scan_tick = -1
	sim.events.append({"type":"tide_shift","site":tide_site})
	sim.journal.economy_events.append({"tick":sim.tick,"type":"tide_shift","site":tide_site})

func center_pos() -> Vector2:
	if config.has("tide_sites"):
		var site: Array = config.tide_sites[tide_site]
		return Vector2(site[0], site[1])
	return Vector2(float(config.center_x),float(config.center_y))

func _capture(sim) -> void:
	# 原图为自动施法选取附近单位。双方等距时保留原归属，避免遍历顺序偏袒某方。
	var nearest: Array = [INF, INF]
	var radius_squared := pow(float(config.center_capture_radius),2)
	for unit in sim.units:
		if float(unit.hp)<=0 or sim.is_structure(unit) or bool(unit.get("summoned",false)) or sim.has_tag(unit,"worker"): continue
		# 势力兵可以掩护占领，但不会独自争得额外收入。
		if unit.has("force_id"):continue
		var distance: float = unit.pos.distance_squared_to(center_pos())
		if distance <= radius_squared:
			nearest[int(unit.team)] = minf(float(nearest[int(unit.team)]),distance)
	if is_equal_approx(float(nearest[0]),float(nearest[1])): return
	var owner := 0 if float(nearest[0])<float(nearest[1]) else 1
	if owner != center_owner:
		center_owner = owner
		sim.events.append({"type":"center_captured", "team":owner})
		sim.journal.economy_events.append({"tick":sim.tick,"type":"center_captured","team":owner})

func step(sim) -> void:
	var rate: int = int(sim.rules.tick_rate)
	if sim.finished or float(sim.bases[0])<=0 or float(sim.bases[1])<=0: return
	var tier := base_income(sim.wave)
	if last_tier != tier:
		last_tier = tier
		sim.events.append({"type":"income_tier", "amount":tier})
	if stopped(sim): return
	if center_active(sim.wave) and (last_scan_tick<0 or sim.tick-last_scan_tick>=int(float(config.center_scan_seconds)*rate)):
		last_scan_tick = sim.tick
		_capture(sim)
	if sim.tick-last_income_tick < int(float(config.income_seconds)*rate): return
	last_income_tick = sim.tick
	for team in range(2):
		var income := rates(team,sim.wave)
		sim.minerals[team] += int(income.minerals)
		if uses_gas():gas[team] += int(income.gas)
	sim.events.append({"type":"income"})

## 收入在 income_stop_wave 或最后一波（wave_limit）出场后停止，取先到者。
func stopped(sim) -> bool:
	return sim.wave >= mini(int(config.income_stop_wave), int(sim.rules.wave_limit))

func snapshot(team: int, wave: int) -> Dictionary:
	var result := {"cores":cores[team],"tide_site":tide_site,"income":rates(team,wave),
		"center_owner":center_owner,"center_active":center_active(wave)}
	if uses_gas():
		result.merge({"gas":gas[team],"gasworks":gasworks[team],"gasworks_limit":gasworks_limit(wave)})
	return result

func ledger() -> Dictionary:
	var result := {"cores":cores.duplicate(),"center_owner":center_owner}
	if uses_gas():
		result.merge({"gas":gas.duplicate(),"gasworks":gasworks.duplicate()})
	return result
