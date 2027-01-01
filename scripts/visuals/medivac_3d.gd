extends Node
const MudbeastLayer := preload("res://scripts/visuals/mudbeast_layer.gd")
const InfectorLayer := preload("res://scripts/visuals/infector_layer.gd")
const CaptureMotion := preload("res://scripts/visuals/capture_motion.gd")
const BlastratLayer := preload("res://scripts/visuals/blastrat_layer.gd")
const CoronerLayer := preload("res://scripts/visuals/coroner_layer.gd")
const DemolisherLayer := preload("res://scripts/visuals/assault/demolisher_layer.gd")
const MedicLayer := preload("res://scripts/visuals/assault/medic_layer.gd")
const SiegeLayer := preload("res://scripts/visuals/assault/siege_layer.gd")
const BreakerLayer := preload("res://scripts/visuals/assault/breaker_layer.gd")
const TransportLayer := preload("res://scripts/visuals/assault/transport_layer.gd")
const RigBounds = preload("res://scripts/visuals/rig_bounds.gd")
## Presentation only. One shared transparent world; no physics or simulation writes.
const BattlecruiserLayer = preload("res://scripts/visuals/battlecruiser_layer.gd")
const VikingAssaultLayer = preload("res://scripts/visuals/viking_assault_layer.gd")
const ThorLayer = preload("res://scripts/visuals/thor_layer.gd")
const HellbatMechLayer = preload("res://scripts/visuals/hellbat_mech_layer.gd")
const CycloneBansheeLayer = preload("res://scripts/visuals/cyclone_banshee_layer.gd")
const AdeptTempestLayer = preload("res://scripts/visuals/adept_tempest_layer.gd")
const GhostLayer = preload("res://scripts/visuals/ghost_layer.gd")
const LiberatorLayer = preload("res://scripts/visuals/liberator_layer.gd")
const VikingLayer = preload("res://scripts/visuals/viking_layer.gd")
const TankLayer = preload("res://scripts/visuals/tank_layer.gd")
const MarauderLayer = preload("res://scripts/visuals/marauder_layer.gd")
const DarkTemplarLayer = preload("res://scripts/visuals/dark_templar_layer.gd")
const WalkerLayer = preload("res://scripts/visuals/protoss_walker_layer.gd")
const TerranBunkerLayer = preload("res://scripts/visuals/terran_bunker_layer.gd")
const ZergTowerLayer = preload("res://scripts/visuals/zerg_tower_layer.gd")
const BroodLordLayer = preload("res://scripts/visuals/brood_lord_layer.gd")
const PiercerLayer = preload("res://scripts/visuals/piercer_layer.gd")
const SwarmLayer = preload("res://scripts/visuals/swarm_layer.gd")
const HeavyGroundLayer = preload("res://scripts/visuals/heavy_ground_layer.gd")
const InfestedEggs = preload("res://scripts/visuals/infested_eggs.gd")
const SummonModels = preload("res://scripts/visuals/summon_models.gd")
const FleetSpawnLayer = preload("res://scripts/visuals/fleet_spawn_layer.gd")
const PhotonCannonLayer = preload("res://scripts/visuals/photon_cannon_layer.gd")
const ProtossLayer = preload("res://scripts/visuals/protoss_support_layer.gd")
const ENABLED := true # Source-level fallback/performance comparison switch.
const MODEL_PATH := "res://assets/models/medivac/medivac.glb"
const MAX_LIVE := 32
const MAX_WRECKS := 12
const MAX_TARGET_EDGE := 1024
var game
var breakers := BreakerLayer.new()
var demolishers := DemolisherLayer.new()
var medics := MedicLayer.new()
var siege_squads := SiegeLayer.new()
var mudbeasts := MudbeastLayer.new()
var infectors := InfectorLayer.new()
var blastrats := BlastratLayer.new()
var coroners := CoronerLayer.new()
var _airborne := {}
var transports := TransportLayer.new()
var battlecruisers = BattlecruiserLayer.new()
var assault_vikings = VikingAssaultLayer.new()
var thors = ThorLayer.new()
var hellbat_mechs = HellbatMechLayer.new()
var vikings = VikingLayer.new()
var liberators = LiberatorLayer.new()
var cyclones = CycloneBansheeLayer.new("cyclone")
var banshees = CycloneBansheeLayer.new("banshee")
var adepts = AdeptTempestLayer.new("adept")
var tempests = AdeptTempestLayer.new("tempest")
var ghosts = GhostLayer.new()
var tanks = TankLayer.new()
var marauders = MarauderLayer.new()
var protoss = ProtossLayer.new()
var terran_bunkers := TerranBunkerLayer.new()
var zerg_towers := ZergTowerLayer.new()
var brood_lords := BroodLordLayer.new()
var piercers := PiercerLayer.new()
var swarm_units := SwarmLayer.new()
var heavy_ground := HeavyGroundLayer.new()
var summons := SummonModels.new()
var eggs := InfestedEggs.new()
var fleet_spawn := FleetSpawnLayer.new()
var photon_cannons := PhotonCannonLayer.new()
var dark_templars = DarkTemplarLayer.new()
var vanguards = WalkerLayer.new("vanguard")
var stalkers = WalkerLayer.new("stalker")
var viewport: SubViewport
var camera: Camera3D
var scene: Node3D
var packed: PackedScene
var entries: Dictionary = {}
var bursts: Array = []
var clock := 0.0
var view_size := Vector2.ONE
var bounds := AABB()
var ready_model := false

func _ready() -> void:
	if not ENABLED:return
	packed = load(MODEL_PATH) as PackedScene if ResourceLoader.exists(MODEL_PATH) else null
	bounds = _model_bounds(packed)
	if maxf(bounds.size.x, bounds.size.z) < 0.0001:
		packed = null
	var path := BattlecruiserLayer.MODEL_PATH
	var flagship: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path) else null
	var flagship_bounds := _model_bounds(flagship)
	if maxf(flagship_bounds.size.x, flagship_bounds.size.z) < 0.0001:
		flagship = null
	var walker: PackedScene = load(ThorLayer.MODEL_PATH) as PackedScene if ResourceLoader.exists(ThorLayer.MODEL_PATH) else null
	var walker_bounds := _model_bounds(walker)
	if maxf(walker_bounds.size.x, walker_bounds.size.z) < 0.0001:
		walker = null
	var infantry: PackedScene = load(MarauderLayer.MODEL_PATH) as PackedScene if ResourceLoader.exists(MarauderLayer.MODEL_PATH) else null
	var infantry_bounds := _model_bounds(infantry)
	if maxf(infantry_bounds.size.x, infantry_bounds.size.z) < 0.0001:
		infantry = null
	var mech: PackedScene = load(HellbatMechLayer.MODEL_PATH) as PackedScene if ResourceLoader.exists(HellbatMechLayer.MODEL_PATH) else null
	var mech_bounds := _model_bounds(mech)
	if maxf(mech_bounds.size.x, mech_bounds.size.z) < 0.0001:
		mech = null
	var tank: PackedScene = load(TankLayer.MODEL_PATH) as PackedScene if ResourceLoader.exists(TankLayer.MODEL_PATH) else null
	var tank_bounds := _model_bounds(tank)
	if maxf(tank_bounds.size.x, tank_bounds.size.z) < 0.0001:
		tank = null
	var fighter: PackedScene = load(VikingLayer.MODEL_PATH) as PackedScene if ResourceLoader.exists(VikingLayer.MODEL_PATH) else null
	var fighter_bounds := _model_bounds(fighter)
	if maxf(fighter_bounds.size.x, fighter_bounds.size.z) < 0.0001:
		fighter = null
	var gunship: PackedScene = load(LiberatorLayer.MODEL_PATH) as PackedScene if ResourceLoader.exists(LiberatorLayer.MODEL_PATH) else null
	var gunship_bounds := _model_bounds(gunship)
	if maxf(gunship_bounds.size.x, gunship_bounds.size.z) < 0.0001:
		gunship = null
	adepts.load_model()
	tempests.load_model()
	ghosts.load_model()
	cyclones.load_model()
	banshees.load_model()
	dark_templars.load_model()
	vanguards.load_model()
	stalkers.load_model()
	protoss.load_models()
	photon_cannons.load_model()
	terran_bunkers.load_model()
	zerg_towers.load_model()
	brood_lords.load_model()
	if brood_lords.model == null and adepts.model == null and tempests.model == null and ghosts.model == null and dark_templars.model == null and vanguards.model == null and stalkers.model == null and cyclones.model == null and banshees.model == null and protoss.models.is_empty() and photon_cannons.model == null and terran_bunkers.model == null and zerg_towers.model == null and packed == null and flagship == null and walker == null and infantry == null and mech == null and tank == null and fighter == null and gunship == null and not ResourceLoader.exists(TransportLayer.BOARDING) and not ResourceLoader.exists(MudbeastLayer.MODEL) and not ResourceLoader.exists(InfectorLayer.MODEL) and not ResourceLoader.exists(BlastratLayer.MODEL) and not ResourceLoader.exists(CoronerLayer.MODEL) and not ResourceLoader.exists(SiegeLayer.MODEL) and not ResourceLoader.exists(DemolisherLayer.MODEL) and not ResourceLoader.exists(MedicLayer.MODEL):return
	viewport=SubViewport.new()
	viewport.transparent_bg=true
	viewport.own_world_3d=true
	viewport.size=Vector2i(2,2)
	viewport.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d=Viewport.MSAA_DISABLED
	add_child(viewport)
	scene=Node3D.new()
	viewport.add_child(scene)
	camera=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect=Camera3D.KEEP_HEIGHT
	camera.rotation_degrees=Vector3(-90,0,0)
	camera.near=0.1
	camera.far=4000
	scene.add_child(camera)
	camera.current=true
	var environment=WorldEnvironment.new()
	environment.environment=Environment.new()
	environment.environment.background_mode=Environment.BG_CLEAR_COLOR
	environment.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color=Color("c9dcf5")
	environment.environment.ambient_light_energy=0.75
	scene.add_child(environment)
	var light=DirectionalLight3D.new()
	light.rotation_degrees=Vector3(-55,-30,0)
	light.light_energy=1.4
	light.shadow_enabled=false
	scene.add_child(light)
	battlecruisers.configure(scene, flagship, flagship_bounds)
	assault_vikings.configure(scene, fighter, fighter_bounds)
	thors.configure(scene, walker, walker_bounds)
	marauders.configure(scene, infantry, infantry_bounds)
	hellbat_mechs.configure(scene, mech, mech_bounds)
	tanks.configure(scene, tank, tank_bounds)
	vikings.configure(scene, fighter, fighter_bounds)
	liberators.configure(scene, gunship, gunship_bounds)
	adepts.scene = scene
	tempests.scene = scene
	ghosts.scene = scene
	dark_templars.scene = scene
	photon_cannons.scene = scene
	terran_bunkers.scene = scene
	zerg_towers.scene = scene
	brood_lords.scene = scene
	piercers.scene = scene
	swarm_units.scene = scene
	heavy_ground.scene = scene
	fleet_spawn.scene = scene
	summons.scene = scene
	vanguards.scene = scene
	stalkers.scene = scene
	cyclones.configure(scene, cyclones.model, cyclones.bounds)
	banshees.configure(scene, banshees.model, banshees.bounds)
	ready_model=true

func _model_bounds(resource: PackedScene) -> AABB:
	return RigBounds.from_scene(resource)

func _collect_bounds(node: Node, parent: Transform3D, boxes: Array) -> void:
	RigBounds.collect(node, parent, boxes)

func reset() -> void:
	_restore_ground()
	for entry in entries.values():
		entry.root.hide()
		entry.root.queue_free()
	entries.clear()
	bursts.clear()
	transports.reset()
	breakers.reset()
	demolishers.reset()
	medics.reset()
	siege_squads.reset()
	mudbeasts.reset()
	infectors.reset()
	blastrats.reset()
	coroners.reset()
	battlecruisers.reset()
	assault_vikings.reset()
	thors.reset()
	marauders.reset()
	protoss.reset()
	photon_cannons.reset()
	terran_bunkers.reset()
	zerg_towers.reset()
	brood_lords.reset()
	piercers.reset()
	swarm_units.reset()
	heavy_ground.reset()
	fleet_spawn.reset()
	summons.reset()
	eggs.reset()
	adepts.reset()
	tempests.reset()
	ghosts.reset()
	dark_templars.reset()
	vanguards.reset()
	stalkers.reset()
	hellbat_mechs.reset()
	tanks.reset()
	vikings.reset()
	liberators.reset()
	cyclones.reset()
	banshees.reset()
	clock=0

func _glow(color: Color) -> MeshInstance3D:
	var node=MeshInstance3D.new()
	var sphere=SphereMesh.new()
	sphere.radius=0.06
	sphere.height=0.12
	sphere.radial_segments=8
	sphere.rings=4
	node.mesh=sphere
	var material=StandardMaterial3D.new()
	material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color=color
	node.material_override=material
	return node

func _create(unit: Dictionary) -> Dictionary:
	var root=Node3D.new()
	scene.add_child(root)
	var pose=Node3D.new()
	root.add_child(pose)
	var model=packed.instantiate()
	pose.add_child(model)
	model.position-=bounds.get_center()
	var exhausts: Array = []
	# Original interpretation: model nose is +X, twin engine tails toward -X.
	for side in [-1,1]:
		var exhaust=_glow(Color("7bcbff"))
		exhaust.position=Vector3(-bounds.size.x*0.48,0,side*bounds.size.z*0.29)
		pose.add_child(exhaust)
		exhausts.append(exhaust)
	var lamp=_glow(Color("83ffbd"))
	lamp.position=Vector3(bounds.size.x*0.13,bounds.size.y*0.6,0)
	pose.add_child(lamp)
	var motion: Vector2 = unit.pos-unit.prev
	var heading: float = motion.angle() if motion.length_squared()>0.000001 else (0.0 if int(unit.team)==0 else PI)
	return {"root":root,"pose":pose,"exhausts":exhausts,"lamp":lamp,"heading":heading,"pos":unit.pos,"team":unit.team,"dead":false,"born":clock,"size":1.6}

func before_tick() -> Dictionary:
	var result: Dictionary = {}
	for unit in game.sim.units:
		if unit.kind == BlastratLayer.KIND:
			if ready_model and game._unit_visible(unit):
				result[unit.id] = {"kind":unit.kind,"id":unit.id,"team":unit.team,
						"pos":unit.pos,"prev":unit.prev,"rat_phase":unit.rat_phase}
			continue
		if ((unit.kind == BreakerLayer.KIND or unit.kind == DemolisherLayer.KIND or unit.kind == MedicLayer.KIND or unit.kind == SiegeLayer.KIND or unit.kind == MudbeastLayer.KIND or unit.kind == InfectorLayer.KIND or unit.kind == PiercerLayer.KIND or unit.kind == CoronerLayer.KIND or unit.kind in SwarmLayer.KINDS
				or unit.kind in HeavyGroundLayer.KINDS or unit.kind in FleetSpawnLayer.KINDS
				or unit.kind == "interceptor") and ready_model) or (
				unit.kind == "brood_lord" and brood_lords.model != null) or (
				unit.kind == TerranBunkerLayer.KIND and terran_bunkers.model != null) or (
				unit.kind == ZergTowerLayer.KIND and zerg_towers.model != null):
			if game._unit_visible(unit):
				result[unit.id] = unit.duplicate()
			continue
		if unit.kind == "ghost":
			if game._unit_visible(unit):
				result[unit.id] = ghosts.snapshot(unit, game)
			continue
		# The tank and Liberator sprite fallbacks also need interrupted deployment samples.
		if not ready_model and unit.kind not in ["adept", "tempest", "mortar", "liberator", "stalker", "vanguard", "dark_templar", "cyclone", "banshee"]:continue
		if unit.kind not in ["adept", "tempest", "medivac", TransportLayer.KIND, "battlecruiser", "thor", "marauder", "mortar", "viking", "viking_assault", "liberator", "stalker", "vanguard", "dark_templar", "cyclone", "banshee"]:continue
		if not game._unit_visible(unit, unit.kind in ["medivac", "liberator", "stalker", "vanguard", "dark_templar"]):continue
		if unit.kind == "viking" and vikings.model == null:continue
		if unit.kind == "viking_assault" and assault_vikings.model == null:continue
		var snapshot := {"kind": unit.kind, "pos": unit.pos, "team": unit.team}
		if unit.kind in ["adept", "tempest", "marauder", "mortar", "viking", "viking_assault", "liberator", "stalker", "vanguard", "dark_templar", "cyclone", "banshee"]:
			snapshot.prev = unit.prev
			snapshot.attack_target_id = unit.get("attack_target_id", 0)
			snapshot.locked_target_id = unit.get("locked_target_id", 0)
			if unit.kind in ["adept", "tempest", "stalker", "vanguard", "dark_templar", "cyclone", "banshee"]:
				snapshot.id = unit.id
				snapshot.cloaked = unit.get("cloaked", false)
				snapshot.cloak_field_until_tick = unit.get("cloak_field_until_tick", 0)
				snapshot.revealed_until_tick = unit.get("revealed_until_tick", 0)
				snapshot.scan_revealed_until_tick = unit.get("scan_revealed_until_tick", 0)
			if unit.kind == "adept":
				if unit.has("shade_position"):
					snapshot.shade_position = unit.shade_position
				var transfer: Dictionary = unit.get("skill_states", {}).get("psionic_transfer", {})
				for field in ["launch_tick", "ready_tick"]:
					if transfer.has(field):
						snapshot[field] = transfer[field]
			if unit.kind in ["stalker", "vanguard"]:
				snapshot.charge_until_tick = unit.get("charge_until_tick", 0)
			if unit.kind in ["cyclone", "banshee"]:
				snapshot.weapon_index = unit.get("weapon_index", 0)
			if unit.kind == "viking" and unit.has("born"):
				snapshot.born = unit.born
			if unit.kind in ["mortar", "liberator"]:
				snapshot.id = unit.id
				snapshot.siege_state = unit.get("siege_state", "mobile")
				snapshot.siege_until_tick = unit.get("siege_until_tick", 0)
			if unit.has("defender_direction"):
				snapshot.defender_direction = unit.defender_direction
		elif unit.kind == "thor":
			snapshot.prev = unit.prev
			snapshot.air_weapon_index = unit.get("air_weapon_index", 0)
			snapshot.switch_until_tick = unit.get("switch_until_tick", 0)
		elif unit.kind == "battlecruiser":
			snapshot.fire_tick = int(unit.get("yamato_fire_tick", -1))
			snapshot.target = int(unit.get("yamato_target", -1))
			var target = game.sim.by_id.get(snapshot.target)
			snapshot.target_pos = target.pos if target != null else unit.pos
		result[unit.id] = snapshot
	return result

func events(tick_events: Array, before: Dictionary) -> Dictionary:
	adepts.observe_transfers(game, before)
	tanks.observe_step(game, before)
	liberators.observe_step(game, before)
	if not ready_model:return {}
	breakers.observe(tick_events, before, game)
	demolishers.observe(tick_events, before, game)
	medics.observe(tick_events, before, game)
	siege_squads.observe(tick_events, before, game)
	mudbeasts.observe(tick_events, before, game)
	infectors.observe(tick_events, before, game)
	blastrats.observe(tick_events, before, game)
	coroners.observe(tick_events, before, game)
	terran_bunkers.observe(tick_events, before, game)
	zerg_towers.observe(tick_events, before, game)
	brood_lords.observe(tick_events, before, game, clock)
	piercers.observe(tick_events, before, game)
	swarm_units.observe(tick_events, before, game)
	heavy_ground.observe(tick_events, before, game)
	fleet_spawn.observe(tick_events, before, game)
	summons.observe(tick_events, game, before)
	for event in tick_events:
		photon_cannons.event(event, game)
		if event.type == "attack" and event.kind == TransportLayer.KIND and not game._hidden_team(int(event.team)):
			transports.fire(event)
		if event.type == "cone_attack" and event.kind == "hellbat_mech":
			var source = game.sim.by_id.get(event.source_id)
			if source != null and game._unit_visible(source):
				hellbat_mechs.fire(event)
		elif event.type == "death":
			var fallen = game.sim.by_id.get(event.id)
			if fallen != null and not game._unit_visible(fallen):
				continue
			hellbat_mechs.destroy(event, clock)
		if str(event.type)!="death" or not before.has(event.id):continue
		var old: Dictionary = before[event.id]
		if old.kind not in ["medivac",TransportLayer.KIND] or game._hidden_team(int(old.team)):continue
		if bursts.size()>=MAX_WRECKS:bursts.pop_front()
		bursts.append({"pos":event.pos,"team":old.team,"at":clock,"id":event.id})
		if entries.has(event.id):
			entries[event.id].dead=true
			entries[event.id].at=clock
			entries[event.id].pos=event.pos
	return protoss.lances.observe(game.sim, tick_events) if protoss.models.has("colossus") else {}

# 还原上次的局部变换。静止帧、暂停重采样及带缩放的分层场景都不能累加高度。
func _restore_ground() -> void:
	for node in _airborne:
		if is_instance_valid(node):node.transform = _airborne[node]
	_airborne.clear()

func _ground_actor(id: int) -> Node3D:
	for layer in [demolishers,siege_squads,breakers]:
		if layer.entries.has(id):return layer.entries[id]
	for layer in [mudbeasts,infectors,swarm_units,heavy_ground,piercers,assault_vikings,
			hellbat_mechs,tanks,ghosts,cyclones,marauders,adepts,dark_templars,vanguards,stalkers]:
		if layer.entries.has(id):return layer.entries[id].actor
	return protoss.entries.get(id,{}).get("root")

# 只移动这一帧已经可见的原模型。医疗兵由独立的骨骼动作提供胸甲点。
func _lift_ground(unit: Dictionary, u: float, view, plates: Dictionary) -> void:
	var actor = _ground_actor(unit.id)
	if not actor:return
	var offset: Vector3 = CaptureMotion.offset(u)*view.pixels(1.)
	var ground: Node3D
	if unit.kind==MudbeastLayer.KIND:ground = actor.patch
	elif unit.kind==InfectorLayer.KIND:ground = actor.shadow
	elif heavy_ground.entries.has(unit.id):ground = heavy_ground.entries[unit.id].shadow
	_airborne[actor] = actor.transform
	if ground:_airborne[ground] = ground.transform
	actor.global_position += offset
	if ground:ground.global_position -= offset
	# 借用已有空投的悬空及着地缓冲姿势，避免牵引位移驱动奔跑步态。
	var landing: float = (u-1.)*game.sim.catalog[CoronerLayer.KIND].skills.capture_tongue.pull_duration
	if unit.kind==DemolisherLayer.KIND or (unit.kind==SiegeLayer.KIND and actor.spread<.05):
		actor.pose_drop(landing)
	if unit.kind in [DemolisherLayer.KIND,SiegeLayer.KIND,BreakerLayer.KIND]:
		var side := 1. if unit.team==0 else -1.
		var lean := CaptureMotion.lift(u)*.21-.085*sin(PI*clampf((u-1.)/.3,0.,1.))
		actor.basis = Basis(Vector3.BACK,side*lean)*actor.basis
	if unit.kind==DemolisherLayer.KIND:
		var bones: Skeleton3D = actor.skeleton
		plates[unit.id] = bones.to_global(bones.get_bone_global_pose(bones.find_bone("Chest")).origin)

func sync(view, delta: float) -> void:
	_restore_ground()
	if game.sim==null:return
	var running: bool = not (not game.started or game.paused or game.backgrounded or game.help_open or game.economy_open or game.get("debug_open") == true or game.setup_open)
	var dt: float = minf(delta,0.1) if running else 0.0
	var alpha: float = clampf(float(game.accumulator)*float(game.sim.rules.tick_rate),0,1)
	clock+=dt
	adepts.sync(game, view, dt, clock, alpha)
	tempests.sync(game, view, dt, clock, alpha)
	ghosts.sync(game, view, dt, clock, alpha)
	dark_templars.sync(game, view, dt, clock, alpha)
	cyclones.sync(game, view, dt, clock, alpha)
	banshees.sync(game, view, dt, clock, alpha)
	if not ready_model:
		vanguards.sync(game, view, dt, clock, alpha)
		stalkers.sync(game, view, dt, clock, alpha)
		return
	view_size=view.viewport_size()
	var factor: float = minf(1.0,float(MAX_TARGET_EDGE)/maxf(view_size.x,view_size.y))
	var target_size:=Vector2i(maxi(2,roundi(view_size.x*factor)),maxi(2,roundi(view_size.y*factor)))
	if viewport.size!=target_size:viewport.size=target_size
	camera.size=maxf(1,view_size.y)
	camera.position=Vector3(view_size.x*0.5,1500,view_size.y*0.5)
	var healing: Dictionary = {}
	for beam in game.sim.active_beams:
		if bool(beam.get("healing",false)):healing[beam.source_id]=beam.target_id
	var retained: Dictionary = {}
	var count := 0
	var transport_units: Array = []
	var breaker_units: Array = []
	var demolisher_units: Array = []
	var medic_units: Array = []
	var siege_units: Array = []
	var mudbeast_units: Array = []
	var infector_units: Array = []
	var blastrat_units: Array = []
	var coroner_units: Array = []
	var hooked: Array = []
	var cannon_units: Array = []
	var bunker_units: Array = []
	var zerg_tower_units: Array = []
	var piercer_units: Array = []
	var insects: Array = []
	var heavy_units: Array = []
	var fleet_units: Array = []
	var summoned_units: Array = []
	for unit in game.sim.units:
		if unit.has("tongue_immune_until_tick") and unit.kind != MedicLayer.KIND:
			var progress := CaptureMotion.progress(unit,game.sim,alpha)
			if progress>=0. and progress<1.55 and game._unit_visible(unit):hooked.append([unit,progress])
		if unit.kind == TransportLayer.KIND:
			transport_units.append(unit)
		elif unit.kind == BreakerLayer.KIND:
			breaker_units.append(unit)
		elif unit.kind == DemolisherLayer.KIND:
			demolisher_units.append(unit)
		elif unit.kind == MedicLayer.KIND:
			medic_units.append(unit)
		elif unit.kind == SiegeLayer.KIND:
			siege_units.append(unit)
		elif unit.kind == MudbeastLayer.KIND:
			mudbeast_units.append(unit)
		elif unit.kind == InfectorLayer.KIND:
			infector_units.append(unit)
		elif unit.kind == BlastratLayer.KIND:
			blastrat_units.append(unit)
		elif unit.kind == CoronerLayer.KIND:
			coroner_units.append(unit)
		elif unit.kind == PhotonCannonLayer.KIND:
			cannon_units.append(unit)
		elif unit.kind == TerranBunkerLayer.KIND:
			bunker_units.append(unit)
		elif unit.kind == ZergTowerLayer.KIND:
			zerg_tower_units.append(unit)
		elif unit.kind == PiercerLayer.KIND:
			piercer_units.append(unit)
		elif unit.kind in SwarmLayer.KINDS:
			insects.append(unit)
		elif unit.kind in HeavyGroundLayer.KINDS:
			heavy_units.append(unit)
		elif unit.kind in FleetSpawnLayer.KINDS:
			fleet_units.append(unit)
		elif unit.kind in SummonModels.MODELS:
			summoned_units.append(unit)
		if packed == null or unit.kind!="medivac" or not game._unit_visible(unit):continue
		var position: Vector2 = unit.prev.lerp(unit.pos,alpha)
		if not game._camera_rect().grow(2).has_point(position) or count>=MAX_LIVE:continue
		count+=1
		retained[unit.id]=true
		if not entries.has(unit.id):entries[unit.id]=_create(unit)
		var entry: Dictionary = entries[unit.id]
		entry.pos=position
		var body: Array = game.sim.catalog.medivac.size
		entry.size=maxf(float(body[0]),float(body[1]))
		var motion: Vector2 = unit.pos-unit.prev
		var moving: bool = motion.length_squared()>0.000001
		var desired: float = motion.angle() if moving else float(entry.heading)
		var turn: float = angle_difference(float(entry.heading),desired)
		entry.heading=lerp_angle(float(entry.heading),desired,1.0-exp(-dt*8.0))
		entry.root.rotation.y=-float(entry.heading)
		entry.pose.rotation.z=lerpf(entry.pose.rotation.z,0.17+(-0.06 if moving else 0.02),1.0-exp(-dt*5))
		entry.pose.rotation.x=lerpf(entry.pose.rotation.x,clampf(turn*0.20,-0.18,0.18),1.0-exp(-dt*6))
		var screen: Vector2 = view.point(position)
		var diameter: float = view.pixels(float(entry.size))
		entry.root.position=Vector3(screen.x,0,screen.y+sin(clock*2.7+float(unit.id))*diameter*0.025)
		entry.root.scale=Vector3.ONE*diameter/maxf(bounds.size.x,bounds.size.z)
		for exhaust in entry.exhausts:
			exhaust.visible=moving
			exhaust.scale=Vector3(1.6+0.15*sin(clock*22+float(unit.id)),0.6,0.6)
		entry.lamp.visible=healing.has(unit.id)
	for id in entries.keys():
		var entry: Dictionary = entries[id]
		if game._hidden_team(int(entry.team)):
			entry.root.hide()
			entry.root.queue_free()
			entries.erase(id)
		elif bool(entry.dead):
			var age: float = clock-float(entry.at)
			if age>0.65 or not bursts.any(func(b):return int(b.id)==int(id)):
				entry.root.hide()
				entry.root.queue_free()
				entries.erase(id)
			else:
				var p: Vector2 = view.point(entry.pos)
				entry.root.position=Vector3(p.x+view.pixels(age*0.2),-age*3,p.y+view.pixels(age*0.25))
				entry.pose.rotation.x+=dt*1.8
				entry.pose.rotation.z+=dt*1.1
				entry.root.scale=Vector3.ONE*view.pixels(float(entry.size))/maxf(bounds.size.x,bounds.size.z)*(1.0-age*0.7)
				entry.lamp.visible=false
				for exhaust in entry.exhausts:exhaust.visible=false
		elif not retained.has(id):
			entry.root.hide()
			entry.root.queue_free()
			entries.erase(id)
	bursts=bursts.filter(func(b):return clock-float(b.at)<1.0 and not game._hidden_team(int(b.team)))
	transports.sync(scene,transport_units,game,view,alpha)
	breakers.sync(scene,breaker_units,game,view,alpha)
	demolishers.sync(scene,demolisher_units,game,view,alpha)
	medics.sync(scene,medic_units,game,view,alpha,healing)
	siege_squads.sync(scene,siege_units,game,view,alpha)
	mudbeasts.sync(scene,mudbeast_units,game,view,alpha)
	infectors.sync(scene,infector_units,game,view,alpha)
	battlecruisers.sync(game, view, dt, clock, alpha)
	assault_vikings.sync(game, view, dt, clock, alpha)
	thors.sync(game, view, dt, clock, alpha)
	marauders.sync(game, view, dt, clock, alpha)
	vanguards.sync(game, view, dt, clock, alpha)
	stalkers.sync(game, view, dt, clock, alpha)
	protoss.sync(scene, game, view, dt, clock, alpha)
	photon_cannons.sync(cannon_units, game, view, dt, alpha)
	terran_bunkers.sync(bunker_units, game, view, dt, alpha)
	zerg_towers.sync(zerg_tower_units, game, view, dt, alpha)
	brood_lords.sync(game, view, dt, clock, alpha)
	piercers.sync(piercer_units, game, view, dt, alpha)
	swarm_units.sync(insects, game, view, dt, alpha)
	heavy_ground.sync(heavy_units, game, view, dt, alpha)
	fleet_spawn.sync(fleet_units, game, view, dt, alpha)
	summons.sync(summoned_units, game, view, dt, alpha)
	eggs.sync(scene, game, view, alpha)
	hellbat_mechs.sync(game, view, dt, alpha)
	tanks.sync(game, view, dt, clock, alpha)
	vikings.sync(game, view, dt, clock, alpha)
	liberators.sync(game, view, dt, clock, alpha)
	var plates: Dictionary = medics.captured if hooked.is_empty() else medics.captured.duplicate()
	for hit in hooked:_lift_ground(hit[0],hit[1],view,plates)
	blastrats.sync(scene,blastrat_units,game,view,alpha)
	coroners.sync(scene,coroner_units,game,view,alpha,plates)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if _has_actors() else SubViewport.UPDATE_DISABLED

func _has_actors() -> bool:
	if breakers.active() or demolishers.active() or medics.active() or siege_squads.active() or not mudbeasts.entries.is_empty() or not infectors.entries.is_empty() or not blastrats.entries.is_empty() or coroners.active():return true
	return not transports.entries.is_empty() or not entries.is_empty() or not battlecruisers.entries.is_empty() or not thors.entries.is_empty() or not marauders.entries.is_empty() or not hellbat_mechs.entries.is_empty() or not tanks.entries.is_empty() or not liberators.entries.is_empty() or not vikings.entries.is_empty() or not assault_vikings.entries.is_empty() or not protoss.entries.is_empty() or not photon_cannons.entries.is_empty() or not terran_bunkers.entries.is_empty() or not zerg_towers.entries.is_empty() or brood_lords.active() or piercers.active() or swarm_units.active() or heavy_ground.active() or fleet_spawn.active() or summons.active() or eggs.active() or not adepts.entries.is_empty() or not adepts.projection.entries.is_empty() or not tempests.entries.is_empty() or not ghosts.entries.is_empty() or not cyclones.entries.is_empty() or not banshees.entries.is_empty() or not dark_templars.entries.is_empty() or not vanguards.entries.is_empty() or not stalkers.entries.is_empty()

func has_model(id: int) -> bool:
	if ready_model and (breakers.has_model(id) or demolishers.has_model(id) or medics.has_model(id) or siege_squads.has_model(id) or mudbeasts.entries.has(id) or infectors.entries.has(id) or blastrats.entries.has(id) or coroners.entries.has(id)):return true
	return ready_model and (transports.entries.has(id) or (entries.has(id) and not bool(entries[id].dead)) or battlecruisers.has_model(id) or thors.has_model(id) or marauders.has_model(id) or hellbat_mechs.has_model(id) or tanks.has_model(id) or liberators.has_model(id) or vikings.has_model(id) or assault_vikings.has_model(id) or protoss.entries.has(id) or adepts.has_model(id) or tempests.has_model(id) or brood_lords.has_model(id) or piercers.has_model(id) or swarm_units.has_model(id) or heavy_ground.has_model(id) or fleet_spawn.has_model(id) or summons.has_model(id) or ghosts.has_model(id) or cyclones.has_model(id) or banshees.has_model(id) or dark_templars.has_model(id) or vanguards.has_model(id) or stalkers.has_model(id))

func draw_layer(canvas: CanvasItem, view) -> void:
	if not ready_model:return
	if _has_actors():canvas.draw_texture_rect(viewport.get_texture(),Rect2(Vector2.ZERO,view_size),false)
	for burst in bursts:
		var age: float = clock-float(burst.at)
		var p: Vector2 = view.point(burst.pos)
		var fade: float = 1.0-age
		canvas.draw_circle(p,maxf(2,view.pixels(0.25+age*0.5)),Color(1,0.48,0.12,fade*0.45))
		for i in range(4):
			var angle: float = float(i)*TAU/4.0+float(int(burst.id)%7)*0.3
			var at: Vector2 = p+Vector2(cos(angle),sin(angle))*view.pixels(age*0.8)
			canvas.draw_circle(at,maxf(1,view.pixels(0.09*(1-age))),Color(0.7,0.72,0.75,fade))

## Suppress the generic stroke only while an actor owns this beam. The medic
## draws it inside the shared 3D viewport, the aircraft on the overlay below.
func owns_heal(beam: Dictionary) -> bool:
	if not beam.get("healing",false): return false
	return medics.owns_heal(beam.source_id) or (entries.has(beam.source_id) and not entries[beam.source_id].dead)

func draw_healing(canvas: CanvasItem, view) -> void:
	var alpha: float = clampf(float(game.accumulator)*float(game.sim.rules.tick_rate),0,1)
	for beam in game.sim.active_beams:
		if not entries.has(beam.source_id) or not owns_heal(beam):continue
		var entry: Dictionary = entries[int(beam.source_id)]
		var target = game.sim.by_id.get(int(beam.target_id))
		if target != null and not game.sim.is_visible_to(0, target):continue
		var end: Vector2 = target.prev.lerp(target.pos,alpha) if target!=null else beam.to
		# Screen anchor uses the same interpolated root and hover as the actual model.
		var from := Vector2(float(entry.root.position.x),float(entry.root.position.z))
		var to: Vector2 = view.point(end)
		var tint: Color = Color("85efd9") if int(beam.team)==0 else game.CORAL
		canvas.draw_line(from,to,Color(tint,0.25),maxf(3,view.pixels(0.16)))
		canvas.draw_line(from,to,tint,maxf(1.5,view.pixels(0.06)))
		canvas.draw_circle(from,maxf(1.5,view.pixels(0.08)),Color(tint,0.7))
