extends "res://scripts/skills/skill.gd"
## 活体和遗体共用一条舌头。出舌即预约活体，命中才开始眩晕及跨验尸官的保护期。
const Fog = preload("res://scripts/skills/defensive_fog.gd")
const Sprayer = preload("res://scripts/skills/sludge_positioning.gd")

func _init() -> void:
	priority = 40
	view_fields = ["tongue_busy", "tongue_phase", "tongue_target_id", "tongue_land",
		"tongue_hit_tick", "tongue_release_tick", "tongue_ready_tick"]

func on_spawn(_sim) -> void:
	state.tongue_busy = false
	state.tongue_phase = "idle"
	state.tongue_target_id = 0
	state.tongue_land = Vector2.ZERO
	state.tongue_hit_tick = 0
	state.tongue_release_tick = 0
	state.tongue_ready_tick = 0

func _eligible(sim, victim: Dictionary) -> bool:
	if victim.is_empty() or victim.hp <= 0 or victim.team == owner.team or sim.is_structure(victim):return false
	if sim.tick < victim.get("tongue_immune_until_tick",0) or sim.tick < victim.get("invulnerable_until_tick",0):return false
	var stats = sim.definitions[victim.kind]
	# 重甲是护甲类型。只有 massive 表示无法拖动的重型单位。
	if stats.has_tag("massive") or stats.has_tag("hallucination") or stats.has_tag("impact"):return false
	for skill in ["brood_supply","suicide","contact_self_destruct"]:
		if stats.skills.has(skill):return false
	return sim.is_visible_to(owner.team,victim)

func _priority(stats: Dictionary, value: float) -> int:
	var skills: Dictionary = stats.skills
	if skills.has("healing") or skills.has("medivac_healing") or stats.tags.has("caster"):return 5
	if skills.has("deployment") or stats.range >= config.range:return 4
	if stats.tags.has("support") or skills.has("corpse_carrier") or stats.armor_type == "heavy":return 3
	if value >= config.min_target_value or int(stats.get("food",0)) >= 2:return 2
	return 0

## 锚点由友军实际射界限定。落点要留在前线，也不能让目标直接攻击母体和后排。
func _front(sim) -> Dictionary:
	var direction := Vector2.RIGHT if owner.team == 0 else Vector2.LEFT
	var guns := []
	var rear := []
	var depth := -INF
	for ally in sim.nearby_team(owner.pos,config.range+config.front_margin,owner.team):
		if ally.id == owner.id or ally.hp <= 0 or sim.is_structure(ally):continue
		var stats: Dictionary = sim.catalog[ally.kind]
		if stats.skills.has("assimilation_factory") or stats.skills.has("healing") or stats.tags.has("caster"):
			rear.append(ally)
			continue
		if stats.damage <= 0 or sim.is_interfered(ally) or stats.skills.has("brood_supply"):continue
		# 缺泥或正被近战逼退的管虫无法提供掩护。
		if stats.skills.has("sludge_jet") and (not sim.sludge.contains(owner.team,ally.pos) or Sprayer.threatened(sim,ally)):continue
		guns.append(ally)
		depth = maxf(depth, direction.dot(ally.pos))
	var anchors := []
	for ally in guns:
		var behind := depth - direction.dot(ally.pos)
		if behind > config.backline_margin:rear.append(ally)
		if behind <= config.front_margin:
			anchors.append({"ally":ally,"weapon":sim._weapon_stats(ally),"behind":behind})
	return {"direction":direction,"anchors":anchors,"rear":rear}

func _safe(sim, victim: Dictionary, point: Vector2, rear: Array, jet_cover := false) -> bool:
	if point != sim.clamp_to_field(point) or point.distance_to(victim.pos) < config.min_pull_distance:return false
	if owner.pos.distance_squared_to(point) >= owner.pos.distance_squared_to(victim.pos):return false
	for protected_unit in rear:
		var layer: String = sim.definitions[protected_unit.kind].layer
		var distance := point.distance_to(protected_unit.pos)
		if distance < config.backline_margin:return false
		# 跟在前排身后的管虫也能接敌。只豁免实际能以近档集火的管虫。
		if jet_cover:
			var jet: Dictionary = sim.definitions[protected_unit.kind].skills.get("sludge_jet",{})
			if not jet.is_empty() and distance <= jet.near_range:continue
		for weapon in sim.definitions[victim.kind].weapons.values():
			if weapon.damage <= 0 or not weapon.target_layers.has(layer):continue
			var reach: float = weapon.range
			if weapon.range_from_edge:reach += sim.body_radius(victim) + sim.body_radius(protected_unit)
			if distance >= weapon.min_range and distance <= reach:return false
	return true

func _landing(sim, victim: Dictionary, line: Dictionary) -> Dictionary:
	var layer: String = sim.definitions[victim.kind].layer
	var best := {}
	var best_rank := []
	for anchor in line.anchors:
		var ally: Dictionary = anchor.ally
		var stats = sim.definitions[ally.kind]
		var ambush: bool = layer == "ground" and stats.skills.has("sludge_ambush") and sim.is_cloaked(ally)
		var gap: float = sim.body_radius(ally) + sim.body_radius(victim)
		var point: Vector2 = ally.pos
		var jet_cover := false
		if not ambush:
			# 近战单位贴身接敌，远程单位留出安全距离。
			var weapon: Dictionary = anchor.weapon
			if weapon.damage <= 0 or not weapon.target_layers.has(layer):continue
			var reach: float = sim.attack_reach(ally,victim,weapon)
			var offset := maxf(gap,maxf(weapon.get("min_range",0.0),minf(config.backline_margin,reach)))
			if stats.skills.has("sludge_jet"):
				# 落点至少与前排齐平，优先让重甲空军进入近档射界。
				offset = maxf(offset,anchor.behind)
				jet_cover = sim.definitions[victim.kind].armor_type == "heavy" and offset <= stats.skills.sludge_jet.near_range
			if offset > reach:continue
			point += line.direction * offset
		if not _safe(sim,victim,point,line.rear,jet_cover):continue
		var rank := [int(jet_cover),int(ambush),int(stats.skills.has("sludge_trail")),
			int(sim.sludge.contains(owner.team,point)), -point.distance_squared_to(owner.pos), -int(ally.id)]
		if best_rank.is_empty() or rank > best_rank:
			best_rank = rank
			best = {"point":point}
	return best

func _fog_landing(sim, victim: Dictionary, line: Dictionary, clouds: Array) -> Dictionary:
	var stats = sim.definitions[victim.kind]
	if stats.layer != "air" or stats.skills.has("defensive_fog"):return {}
	var best := {}
	var best_rank := []
	var rate := float(sim.rules.tick_rate)
	var reach_tick: int = sim.tick + _flight_ticks(sim,victim) + ceili(config.pull_duration * rate)
	for cloud in clouds:
		var remaining := float(cloud.expires_tick - reach_tick) / rate
		# 只按落地后仍然眩晕的时间估算。机械空军仅在足以收尾时单靠毒雾勾取。
		var held: float = config.stun_seconds - config.pull_duration
		var damage: float = sim.raw_damage(cloud.config,victim.kind) / cloud.config.duration
		var lethal: bool = minf(remaining,held) * damage >= victim.hp + victim.shield
		if not lethal and (not stats.has_tag("biological") or remaining < held):continue
		if not _safe(sim,victim,cloud.pos,line.rear):continue
		var rank := [int(lethal),remaining,-owner.pos.distance_squared_to(cloud.pos)]
		if best_rank.is_empty() or rank > best_rank:
			best_rank = rank
			best = {"point":cloud.pos,"priority":7 if lethal else 6}
	return best

func _flight_ticks(sim, victim: Dictionary) -> int:
	return maxi(1,ceili(owner.pos.distance_to(victim.pos)*float(sim.rules.tick_rate)/float(config.tongue_speed)))

func _choose(sim) -> Dictionary:
	var best := {}
	var best_rank := []
	var line := {}
	var clouds := []
	for victim in sim.nearby_team(owner.pos,config.range,1-owner.team):
		if victim.has("tongue_reserved_by") or not _eligible(sim,victim):continue
		var stats: Dictionary = sim.catalog[victim.kind]
		var value := float(stats.get("cost",0))/maxi(1,int(stats.get("spawn_count",1)))
		var tier := _priority(stats,value)
		if tier == 0:continue
		if line.is_empty():
			line = _front(sim)
			clouds = Fog.allied_clouds(sim,owner.team)
			if line.anchors.is_empty() and clouds.is_empty():return {}
		var landing := _fog_landing(sim,victim,line,clouds)
		if landing.is_empty():landing = _landing(sim,victim,line)
		if landing.is_empty():continue
		var rank := [landing.get("priority",tier),tier,value,-owner.pos.distance_squared_to(victim.pos),-int(victim.id)]
		if best_rank.is_empty() or rank > best_rank:
			best_rank = rank
			best = {"victim":victim,"point":landing.point}
	return best

func before_target(ctx: Dictionary) -> bool:
	var sim = ctx.sim
	if state.tongue_busy:
		ctx.moves[owner.id] = owner.pos
		return true
	if sim.tick < state.tongue_ready_tick or sim.is_interfered(owner) or not can_pay_energy(sim):return false
	var carrier = sim.assimilation.carriers[owner.id]
	if carrier.busy_for_hook(sim):return false
	var choice := _choose(sim)
	if choice.is_empty() or not pay_energy(sim):return false
	sim.assimilation.release(sim,carrier)
	var victim: Dictionary = choice.victim
	victim.tongue_reserved_by = owner.id
	state.tongue_busy = true
	state.tongue_phase = "cast"
	state.tongue_target_id = victim.id
	state.tongue_land = choice.point
	state.tongue_hit_tick = sim.tick + _flight_ticks(sim,victim)
	state.tongue_release_tick = state.tongue_hit_tick + ceili(config.pull_duration * sim.rules.tick_rate)
	state.tongue_ready_tick = sim.tick + ceili(config.cooldown * sim.rules.tick_rate)
	ctx.moves[owner.id] = owner.pos
	sim.events.append({"type":"skill_used","skill":id,"id":owner.id,"target":victim.id,"team":owner.team,
		"from":owner.pos,"to":victim.pos,"land":choice.point,"hit_tick":state.tongue_hit_tick})
	return true

func _reset(sim) -> void:
	if state.tongue_phase == "cast":
		var instance = sim.unit_instances.get(state.tongue_target_id)
		if instance != null and instance.state.get("tongue_reserved_by") == owner.id:
			instance.state.erase("tongue_reserved_by")
	state.tongue_busy = false
	state.tongue_phase = "idle"
	state.tongue_target_id = 0

func on_removed(sim) -> void:
	_reset(sim)

func on_interrupted(sim) -> void:
	_reset(sim)

## 步初先结算命中，避免目标因在行动列表中的先后顺序多出手一次。
static func advance(sim) -> void:
	for carrier in sim.assimilation.carriers.values():
		if not carrier.owner.get("tongue_busy",false):continue
		var tongue = sim.skill_system.get_component(carrier.owner,"capture_tongue")
		tongue._advance(sim)

func _advance(sim) -> void:
	var victim: Dictionary = sim.by_id.get(state.tongue_target_id,{})
	if sim.is_interfered(owner) or victim.is_empty() or sim.tick >= state.tongue_release_tick:
		_reset(sim)
		publish()
		return
	if state.tongue_phase != "cast" or sim.tick < state.tongue_hit_tick:return
	if not _eligible(sim,victim) or victim.get("tongue_reserved_by") != owner.id:
		_reset(sim)
		publish()
		return
	victim.erase("tongue_reserved_by")
	state.tongue_phase = "pull"
	victim.tongue_immune_until_tick = sim.tick + ceili(config.immunity_seconds * sim.rules.tick_rate)
	victim.stun_until_tick = maxi(int(victim.get("stun_until_tick",0)),sim.tick+ceili(config.stun_seconds * sim.rules.tick_rate))
	sim.skill_system.interrupt(sim,victim)
	sim.unit_model(victim).cancel_attack()
	victim.locked_target_id = 0
	victim.attack_target_id = 0
	sim.support_fields.append({"type":"pull","target_id":victim.id,"pos":state.tongue_land,"delay":0.0,"remaining":config.pull_duration})
	sim.events.append({"type":"tongue_hit","id":owner.id,"team":owner.team,"target":victim.id,
		"from":victim.pos,"to":state.tongue_land,"release_tick":state.tongue_release_tick,
		"stun_until_tick":victim.stun_until_tick,"immune_until_tick":victim.tongue_immune_until_tick})
	publish()
