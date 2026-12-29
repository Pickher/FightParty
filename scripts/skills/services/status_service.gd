extends RefCounted
const Acid = preload("res://scripts/skills/services/corrosive_acid.gd")

## 只处理附着在单位上的普通减益。地面火区、直接伤害、强制位移等不属于可清除状态。
const DEBUFF_TIMERS := ["slow_until_tick", "root_until_tick", "armor_reduction_until_tick",
	"corruption_until_tick", "interference_until_tick"]

static func is_protected(unit: Dictionary, tick_id: int) -> bool:
	return tick_id < int(unit.get("painkiller_until_tick", 0))

static func has_debuff(unit: Dictionary, tick_id: int) -> bool:
	if unit.get("injured", false):
		return true
	for key in DEBUFF_TIMERS:
		if tick_id < int(unit.get(key, 0)):
			return true
	for dot in unit.get("dots", []):
		if tick_id < int(dot.until_tick):
			return true
	return false

static func cleanse(sim, unit: Dictionary) -> void:
	for key in DEBUFF_TIMERS:
		unit.erase(key)
	unit.erase("slow_multiplier")
	unit.erase("fungal_until_tick")
	unit.dots = []
	var injury = sim.skill_system.get_component(unit, "injury")
	if injury != null:
		injury.suppress()

## 选人时先结清刚过期的药效，未被选中的伤员在统一结算时处理。
static func expire_painkiller(sim, unit: Dictionary) -> void:
	if not unit.has("painkiller_until_tick") or is_protected(unit, sim.tick):
		return
	unit.erase("painkiller_until_tick")
	unit.erase("painkiller_source_id")
	unit.erase("painkiller_heal_rate")
	var injury = sim.skill_system.get_component(unit, "injury")
	if injury != null:
		injury.resume(sim)

static func can_treat(sim, source: Dictionary, ally: Dictionary, weapon: Dictionary, biological_only: bool) -> bool:
	if ally.team != source.team or ally.id == source.id or ally.hp <= 0 or sim.is_structure(ally):
		return false
	if not weapon.target_layers.has(sim.catalog[ally.kind].layer) or sim.has_tag(ally, "unhealable"):
		return false
	return not biological_only or (sim.has_tag(ally, "biological") and not sim.has_tag(ally, "mechanical"))

static func tick(sim, dt: float, hits: Dictionary, heals: Dictionary = {}) -> void:
	for unit in sim.units:
		# 药效跟随伤员，离开射程或施药者阵亡都不取消。与普通治疗一起按缺血量封顶。
		if unit.has("painkiller_until_tick"):
			if is_protected(unit, sim.tick):
				heals[unit.id] = float(heals.get(unit.id, 0.0)) + float(unit.painkiller_heal_rate) * dt
			else:
				expire_painkiller(sim, unit)
		var active: Array = []
		for dot in unit.get("dots",[]):
			if sim.tick>=int(dot.until_tick):continue
			if dot.get("kind") == Acid.KIND and not Acid.catch_up(dot, sim.tick):
				continue
			active.append(dot)
			sim.queue_hit(hits,unit,float(dot.rate)*dt,false,true,0.0,1.0,0,dot)
			sim.damage_done[int(dot.team)]+=float(dot.rate)*dt
		unit.dots=active

## 腐蚀酸只在喷酸或爆炸的实际伤害结算时叠加。持续伤害没有叠层标记。
static func on_damage(sim, unit: Dictionary, hit: Dictionary) -> void:
	var stacks := int(hit.on_damage.get(Acid.KIND, 0))
	if stacks > 0:
		add_acid(sim, hit.source, unit, sim.catalog[hit.source.kind].skills[Acid.KIND], stacks)

static func add_acid(sim, source: Dictionary, target: Dictionary, config: Dictionary, stacks: int) -> void:
	if stacks <= 0 or target.hp <= 0 or target.team == source.team or sim.is_structure(target):
		return
	if sim.definitions[target.kind].layer != "ground" or is_protected(target, sim.tick) or sim.tick < int(target.get("invulnerable_until_tick", 0)):
		return
	Acid.add(sim, source, target, config, stacks)

static func acid_stacks(unit: Dictionary, team: int) -> int:
	return int(Acid.find_group(unit, team).get("stacks", 0))

## 本步伤害用步初层数。等所有命中处理完再减层，恰逢衰减的命中可保留全部层数。
static func after_hits(sim, unit: Dictionary) -> void:
	if unit.has("dots") and not unit.dots.is_empty():
		Acid.decay(sim, unit)

static func queue_dot(sim, victim: Dictionary, config: Dictionary, source: Dictionary) -> void:
	if config.is_empty():return
	sim.pending_effects.append({"id":victim.id,"type":"dot","rate":config.per_second,"until_tick":sim.tick+ceili(float(config.duration)*float(sim.rules.tick_rate))+1,"team":source.team,"kind":source.kind,"cloaked":sim.is_cloaked(source),"max_stacks":int(config.get("max_stacks",1))})
static func queue_root(sim, victim: Dictionary, seconds: float) -> void:
	if seconds>0 and not sim.is_structure(victim):
		sim.pending_effects.append({"id":victim.id,"type":"root","until_tick":sim.tick+ceili(seconds*float(sim.rules.tick_rate))+1})
static func apply(sim) -> void:
	for effect in sim.pending_effects:
		var unit = sim.by_id.get(int(effect.id))
		if unit == null or is_protected(unit, sim.tick):continue
		if effect.type=="root":
			unit.root_until_tick=maxi(int(unit.get("root_until_tick",0)),int(effect.until_tick))
		else:
			var dots: Array = unit.get("dots",[])
			var matches: Array = []
			for dot in dots:
				if dot.kind==effect.kind and dot.team==effect.team:matches.append(dot)
			if matches.size()>=int(effect.max_stacks):
				matches.sort_custom(func(a,b):return int(a.until_tick)<int(b.until_tick))
				dots.erase(matches[0])
			dots.append(effect.duplicate(true))
			unit.dots=dots
