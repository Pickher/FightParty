extends RefCounted
## 配置键 → 独立组件类。新增技能只注册一次，兵种只需挂参数。
const TYPES := {
	"assimilation_factory":preload("res://scripts/skills/assimilation_factory.gd"),
	"corpse_carrier":preload("res://scripts/skills/corpse_carrier.gd"),
	"capture_tongue":preload("res://scripts/skills/capture_tongue.gd"),
	"defensive_fog":preload("res://scripts/skills/defensive_fog.gd"),
	"assimilated":preload("res://scripts/skills/assimilated.gd"),
	"living_artillery":preload("res://scripts/skills/living_artillery.gd"),
	"brood_ammo":preload("res://scripts/skills/brood_ammo.gd"),
	"brood_supply":preload("res://scripts/skills/brood_supply.gd"),
	"sludge_ambush":preload("res://scripts/skills/sludge_ambush.gd"),
	"sludge_jet":preload("res://scripts/skills/sludge_jet.gd"),
	"sludge_positioning":preload("res://scripts/skills/sludge_positioning.gd"),
	"corrosive_acid":preload("res://scripts/skills/acid_spray.gd"),
	"sludge_march":preload("res://scripts/skills/sludge_march.gd"),
	"sludge_trail":preload("res://scripts/skills/sludge_trail.gd"),
	"evasive_fire":preload("res://scripts/skills/evasive_fire.gd"),
	"airlift":preload("res://scripts/skills/airlift.gd"),
	"arc_drive":preload("res://scripts/skills/arc_drive.gd"),
	"fungal_growth":preload("res://scripts/skills/fungal_growth.gd"),
	"neural_parasite":preload("res://scripts/skills/neural_parasite.gd"),
	"infested_hatch":preload("res://scripts/skills/infested_hatch.gd"),
	"burrow_movement":preload("res://scripts/skills/burrow_movement.gd"),
	"radar_scan":preload("res://scripts/skills/radar_scan.gd"),
	"anti_armor_missile":preload("res://scripts/skills/anti_armor_missile.gd"),
	"interference_matrix":preload("res://scripts/skills/interference_matrix.gd"),
	"deploy_point_defense":preload("res://scripts/skills/deploy_point_defense.gd"),
	"point_defense":preload("res://scripts/skills/point_defense.gd"),
	"abduct":preload("res://scripts/skills/abduct.gd"),
	"air_followup":preload("res://scripts/skills/air_followup.gd"),
	"blinding_cloud":preload("res://scripts/skills/blinding_cloud.gd"),
	"cloaking_field":preload("res://scripts/skills/cloaking_field.gd"),
	"consume":preload("res://scripts/skills/consume.gd"),
	"contact_self_destruct":preload("res://scripts/skills/contact_self_destruct.gd"),
	"corruption":preload("res://scripts/skills/corruption.gd"),
	"creep_source":preload("res://scripts/skills/creep_source.gd"),
	"damage_retreat":preload("res://scripts/skills/damage_retreat.gd"),
	"fatal_guard":preload("res://scripts/skills/fatal_guard.gd"),
	"grapple":preload("res://scripts/skills/grapple.gd"),
	"independent_salvo":preload("res://scripts/skills/independent_salvo.gd"),
	"multi_target_beam":preload("res://scripts/skills/multi_target_beam.gd"),
	"offensive_blink":preload("res://scripts/skills/offensive_blink.gd"),
	"parasitic_bomb":preload("res://scripts/skills/parasitic_bomb.gd"),
	"reactive_cloak":preload("res://scripts/skills/reactive_cloak.gd"),
	"revelation":preload("res://scripts/skills/revelation.gd"),
	"spore_volley":preload("res://scripts/skills/spore_volley.gd"),
	"fleet_standoff":preload("res://scripts/skills/fleet_standoff.gd"),
	"support_escort":preload("res://scripts/skills/support_escort.gd"),
	"void_ray":preload("res://scripts/skills/void_ray.gd"),
	"transfusion":preload("res://scripts/skills/transfusion.gd"),
	"proximity_morph":preload("res://scripts/skills/proximity_morph.gd"),
	"injury":preload("res://scripts/skills/injury.gd"),
	"squad_march":preload("res://scripts/skills/squad_march.gd"),
	"formation_pace":preload("res://scripts/skills/formation_pace.gd"),
	"combat_mobility":preload("res://scripts/skills/combat_mobility.gd"),
	"mobility_burst":preload("res://scripts/skills/mobility_burst.gd"),
	"shield_armor_buff":preload("res://scripts/skills/shield_armor_buff.gd"),
	"weapon_buff":preload("res://scripts/skills/weapon_buff.gd"),
	"hit_and_run":preload("res://scripts/skills/hit_and_run.gd"),
	"mobile_attack":preload("res://scripts/skills/mobile_attack.gd"),
	"strafe_attack":preload("res://scripts/skills/strafe_attack.gd"),
	"independent_weapons":preload("res://scripts/skills/independent_weapons.gd"),
	"gamma_wave":preload("res://scripts/skills/gamma_wave.gd"),
	"tower_upgrades":preload("res://scripts/skills/tower_upgrades.gd"),
	"deployment":preload("res://scripts/skills/deployment.gd"),
	"defender_zone":preload("res://scripts/skills/defender_zone.gd"),
	"healing":preload("res://scripts/skills/healing.gd"),
	"painkiller":preload("res://scripts/skills/painkiller.gd"),
	"medivac_healing":preload("res://scripts/skills/medivac_healing.gd"),
	"shield_restore":preload("res://scripts/skills/shield_restore.gd"),
	"stimulant":preload("res://scripts/skills/stimulant.gd"),
	"multi_attack":preload("res://scripts/skills/multi_attack.gd"),
	"line_attack":preload("res://scripts/skills/line_attack.gd"),
	"weapon_switch":preload("res://scripts/skills/weapon_switch.gd"),
	"yamato":preload("res://scripts/skills/yamato.gd"),
	"emp":preload("res://scripts/skills/emp.gd"),
	"snipe":preload("res://scripts/skills/snipe.gd"),
	"permanent_cloak":preload("res://scripts/skills/permanent_cloak.gd"),
	"detector":preload("res://scripts/skills/detector.gd"),
	"regen":preload("res://scripts/skills/regen.gd"),
	"on_hit_slow":preload("res://scripts/skills/on_hit_slow.gd"),
	"delayed_area":preload("res://scripts/skills/delayed_area.gd"),
	"blink":preload("res://scripts/skills/blink.gd"),
	"psionic_transfer":preload("res://scripts/skills/psionic_transfer.gd"),
	"charge":preload("res://scripts/skills/charge.gd"),
	"dive":preload("res://scripts/skills/dive.gd"),
	"aura":preload("res://scripts/skills/aura.gd"),
	"barrier":preload("res://scripts/skills/barrier.gd"),
	"dot":preload("res://scripts/skills/dot.gd"),
	"ramp_damage":preload("res://scripts/skills/ramp_damage.gd"),
	"chain_attack":preload("res://scripts/skills/chain_attack.gd"),
	"suicide":preload("res://scripts/skills/suicide.gd"),
	"alternating_pods":preload("res://scripts/skills/alternating_pods.gd"),
	"ammo_reserve":preload("res://scripts/skills/ammo_reserve.gd"),
	"summon":preload("res://scripts/skills/summon.gd"),
	"on_death":preload("res://scripts/skills/on_death.gd"),
	"corpse_raise":preload("res://scripts/skills/corpse_raise.gd")
}
var instances: Dictionary = {}
var incoming_slows: Dictionary = {}

func attach(sim, unit: Dictionary) -> void:
	var configured: Dictionary = sim.catalog[unit.kind].get("skills",{})
	for previous in components(unit):
		previous.on_removed(sim)
		for key in previous.published_keys:
			unit.erase(key)
	assert(not (configured.has("deployment") and configured.has("defender_zone")),"不能同时挂载两套部署技能")
	var attached: Array = []
	for key in configured:
		assert(TYPES.has(key),"未注册技能："+str(key))
		assert(configured[key] is Dictionary,"技能参数必须是字典："+str(key))
		var component = TYPES[key].new()
		component.configure(str(key),unit,configured[key])
		component.on_spawn(sim)
		attached.append(component)
	attached.sort_custom(func(a,b):return a.priority<b.priority or (a.priority==b.priority and a.id<b.id))
	instances[unit.id]=attached
	publish(unit)

func components(unit: Dictionary) -> Array: return instances.get(int(unit.get("id",0)),[])
## 对外的完整快照：出生、死亡、步末与显式调用时生成，容器不引用组件内部状态。
func publish(unit: Dictionary) -> void:
	var snapshots: Dictionary = {}
	for component in components(unit):
		component.publish()
		snapshots[component.id]=component.snapshot()
	unit.skill_states=snapshots

## 步内只同步逻辑/画面读取的平面字段，避免每个阶段重复深拷贝完整技能状态。
## 光环、架设等字段会被同一步的后续逻辑读取，仍须在原调用位置立即发布。
func _publish_view(unit: Dictionary) -> void:
	for component in components(unit):component.publish()

func prune(sim, units: Array) -> void:
	var alive: Dictionary = {}
	for unit in units:alive[unit.id]=true
	for id in instances.keys():
		if not alive.has(id) and not sim.airlift.off_map.has(id):
			for component in instances[id]:component.on_removed(sim)
			instances.erase(id)

func frame(ctx: Dictionary) -> void:
	ctx.sim.aura_modifiers.clear()
	ctx.aura_damage={}
	for unit in ctx.sim.units:
		if ctx.sim.is_interfered(unit):continue
		for component in components(unit):component.on_frame(ctx)
		_publish_view(unit)
	for value in ctx.aura_damage.values():
		ctx.sim.queue_hit(ctx.hits,value.victim,float(value.rate)*float(ctx.dt),false,true,0.0,1.0,0,value.source)
		ctx.sim.damage_done[int(value.team)]+=float(value.rate)*float(ctx.dt)

func before_target(ctx: Dictionary) -> bool:
	for component in components(ctx.unit):
		if component.before_target(ctx):
			_publish_view(ctx.unit)
			return true
	_publish_view(ctx.unit)
	return false

## 在武器选择前修正目标，空地武器会依据最终目标切换。
func select_target(sim, unit: Dictionary, target: Dictionary) -> Dictionary:
	for component in components(unit):target=component.select_target(sim,target)
	_publish_view(unit)
	return target
func after_action(ctx: Dictionary) -> void:
	for component in components(ctx.unit):component.after_action(ctx)
	_publish_view(ctx.unit)
## 干扰期间仍需遵守车辆的转弯和通行限制，跳过普通行动技能。
func drive_interfered(ctx: Dictionary, destination: Vector2, stop: float) -> void:
	for component in components(ctx.unit):component.drive_interfered(ctx,destination,stop)
	_publish_view(ctx.unit)
func moves_while_attacking(unit: Dictionary) -> bool:
	for component in components(unit):
		if component.moves_while_attacking():return true
	return false

func on_target(ctx: Dictionary) -> void:
	for component in components(ctx.unit):component.on_target(ctx)
	_publish_view(ctx.unit)
func before_action(ctx: Dictionary) -> void:
	for component in components(ctx.unit):
		component.before_action(ctx)
		if ctx.handled:break
	_publish_view(ctx.unit)
func attack(ctx: Dictionary) -> bool:
	for component in components(ctx.unit):
		if component.on_attack(ctx):
			_publish_view(ctx.unit)
			return true
	return false
func after_attack(ctx: Dictionary) -> void:
	for component in components(ctx.unit):component.after_attack(ctx)
	_publish_view(ctx.unit)

func hit(sim, unit: Dictionary, victim: Dictionary, hits: Dictionary, slows = null, weapon: Dictionary = {}) -> void:
	var ctx := {"sim":sim,"unit":unit,"victim":victim,"hits":hits,"pending_slows":incoming_slows if slows==null else slows,"weapon":weapon}
	for component in components(unit):component.on_hit(ctx)
	_publish_view(unit)

## 传播攻击带配置快照；不把组件对象塞进世界快照或投射物。
func impact_configs(unit: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for component in components(unit):
		if component.hit_effect:result[component.id]=component.config.duplicate(true)
	return result
func wave_hit(sim, wave: Dictionary, victim: Dictionary, hits: Dictionary, slows: Dictionary) -> void:
	var source := {"id":int(wave.source_id),"kind":wave.kind,"team":wave.team,"pos":wave.source,"cloaked":wave.get("cloaked",false)}
	var ctx := {"sim":sim,"unit":source,"victim":victim,"hits":hits,"pending_slows":slows,"weapon":wave.get("weapon",wave),"impact_skills":wave.impact_skills,"damage_multiplier":float(wave.get("damage_multiplier",1))}
	for key in wave.impact_skills:
		var component=TYPES[key].new()
		component.configure(str(key),source,wave.impact_skills[key])
		component.on_hit(ctx)

func death(ctx: Dictionary) -> void:
	for component in components(ctx.dead):component.on_death(ctx)
	for unit in ctx.sim.units:
		for component in components(unit):component.on_unit_death(ctx)
	publish(ctx.dead)
func interrupt(sim, unit: Dictionary) -> void:
	for component in components(unit):component.on_interrupted(sim)
	_publish_view(unit)

func survived(ctx: Dictionary) -> void:
	if ctx.sim.is_interfered(ctx.unit):return
	for component in components(ctx.unit):component.on_survived(ctx)
	_publish_view(ctx.unit)
func absorb(sim, unit: Dictionary, value: float, hit = null) -> float:
	var ctx := {"sim":sim,"unit":unit,"hit":hit}
	for component in components(unit):value=component.absorb(ctx,value)
	_publish_view(unit)
	return value

func weapon(sim, unit: Dictionary) -> Dictionary:
	var value: Dictionary = sim.definitions[unit.kind].primary_weapon_data
	for component in components(unit):value=component.modify_weapon(sim,value)
	return value
func search(sim, unit: Dictionary) -> Dictionary:
	var value: Dictionary = weapon(sim,unit)
	for component in components(unit):value=component.modify_search(sim,value)
	return value
func can_target(sim, unit: Dictionary, victim: Dictionary) -> bool:
	for component in components(unit):
		if not component.can_target(sim,victim):return false
	return true
func discovery_radius(sim, unit: Dictionary, value: float) -> float:
	for component in components(unit):value=component.discovery_radius(sim,value)
	return value
func has_priority(unit: Dictionary, while_locked: bool = false) -> bool:
	for component in components(unit):
		if component.has_target_priority() and (not while_locked or bool(component.config.get("retarget_on_higher_priority",false))):return true
	return false
func target_priority(sim, unit: Dictionary, victim: Dictionary) -> int:
	var value := 0
	for component in components(unit):value+=component.target_priority(sim,victim)
	return value
func movement_multiplier(sim, unit: Dictionary) -> float:
	var value := 1.0
	for component in components(unit):value*=component.movement_multiplier(sim)
	return value
func march_multiplier(sim, unit: Dictionary) -> float:
	var value := 1.0
	for component in components(unit):value*=component.march_multiplier(sim)
	return clampf(value,0.0,1.0)
func attack_rate(sim, unit: Dictionary) -> float:
	var value: float = float(sim.aura_modifiers.get(unit.id,{}).get("attack_rate",1))
	for component in components(unit):value*=component.attack_rate(sim)
	return value
## 武器按模式配置段数；旧 multi_attack 组件仍可额外乘算。
func attack_count(sim, unit: Dictionary, active_weapon: Dictionary = {}) -> int:
	var stats: Dictionary = weapon(sim,unit) if active_weapon.is_empty() else active_weapon
	var value := maxi(1,int(stats.get("hit_count",1)))
	for component in components(unit):value=component.attack_count(sim,value)
	return value
func damage_multiplier(ctx: Dictionary) -> float:
	var value := 1.0
	for component in components(ctx.unit):value*=component.damage_multiplier(ctx)
	_publish_view(ctx.unit)
	return value

func contributes_damage(unit: Dictionary) -> bool:
	for component in components(unit):
		if component.contributes_damage():return true
	return false

func end_frame(units: Array) -> void:
	for unit in units:publish(unit)

func get_component(unit: Dictionary, key: String):
	for component in components(unit):
		if component.id==key:return component
	return null

func _armor_penalty(sim, unit: Dictionary) -> float:
	return float(unit.armor_reduction) if sim.tick < int(unit.get("armor_reduction_until_tick", 0)) else 0.0

func armor_bonus(sim, unit: Dictionary) -> float:
	var value := -_armor_penalty(sim, unit)
	for component in components(unit): value+=component.armor_bonus(sim)
	return value

func shield_armor_bonus(sim, unit: Dictionary) -> float:
	var value := -_armor_penalty(sim, unit)
	for component in components(unit): value+=component.shield_armor_bonus(sim)
	return value
