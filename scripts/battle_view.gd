extends Node2D
const Yamato = preload("res://scripts/skills/yamato.gd")
const UnitArt = preload("res://scripts/unit_art.gd")
const DryBasinGround = preload("res://scripts/visuals/dry_basin_ground.gd")
const AdeptTempestLayer = preload("res://scripts/visuals/adept_tempest_layer.gd")
const CycloneBansheeSprites = preload("res://scripts/visuals/cyclone_banshee_sprites.gd")
const LiberatorLayer = preload("res://scripts/visuals/liberator_layer.gd")
const DarkTemplarLayer = preload("res://scripts/visuals/dark_templar_layer.gd")
const WalkerLayer = preload("res://scripts/visuals/protoss_walker_layer.gd")
const TankLayer = preload("res://scripts/visuals/tank_layer.gd")
# 只隐藏普通攻击连线和弹丸尾线，保留命中效果与动作。
const NO_ATTACK_TRACER_KINDS := ["rifle","mortar","ghost","marauder","terran_bunker","viking_assault","infested_terran"]
const DEFAULT_BODY := [1.0, 1.0]
## 独立的战场画布由 SubViewport 裁剪；缩放只影响显示，不改模拟单位。
var game
# 只在一次绘制内复用投影，帧外的模型同步和点选仍读取当前镜头。
var _draw_view := Rect2()
var _draw_size := Vector2.ZERO
var _draw_scale := 0.0
@onready var liberators: LiberatorLayer = game.medivac_visual.liberators if game != null and game.medivac_visual != null else LiberatorLayer.new()
@onready var tanks: TankLayer = game.medivac_visual.tanks if game != null and game.medivac_visual != null else TankLayer.new()

@onready var adepts: AdeptTempestLayer = game.medivac_visual.adepts if game != null and game.medivac_visual != null else AdeptTempestLayer.new("adept")
@onready var tempests: AdeptTempestLayer = game.medivac_visual.tempests if game != null and game.medivac_visual != null else AdeptTempestLayer.new("tempest")
@onready var dark_templars: DarkTemplarLayer = game.medivac_visual.dark_templars if game != null and game.medivac_visual != null else DarkTemplarLayer.new()
@onready var stalkers: WalkerLayer = game.medivac_visual.stalkers if game != null and game.medivac_visual != null else WalkerLayer.new("stalker")
@onready var vanguards: WalkerLayer = game.medivac_visual.vanguards if game != null and game.medivac_visual != null else WalkerLayer.new("vanguard")

func _unit_position(unit: Dictionary, alpha: float, tick: int) -> Vector2:
	if unit.kind == "herc" and game.medivac_visual != null:
		return game.medivac_visual.heavy_ground.display_position(unit, alpha)
	if unit.kind == "locust" and game.medivac_visual != null:
		return game.medivac_visual.fleet_spawn.display_position(unit, alpha)
	if unit.kind == "adept":
		return adepts.display_position(unit, alpha, tick)
	if unit.kind == "dark_templar":
		return dark_templars.display_position(unit, alpha, tick)
	if unit.kind == "stalker":
		return stalkers.display_position(unit, alpha, tick)
	return unit.prev.lerp(unit.pos, alpha)

func viewport_size() -> Vector2:
	return _draw_size if _draw_scale > 0.0 else game._battle_rect().size

func _process(delta: float) -> void:
	if game!=null and game.medivac_visual!=null:game.medivac_visual.sync(self,delta)
	if game != null:
		game.hellion_visual.sync_shared(self, game.medivac_visual, delta)
	queue_redraw()

func point(pos: Vector2) -> Vector2:
	if _draw_scale > 0.0:
		return (pos - _draw_view.position) * _draw_size / _draw_view.size
	var view: Rect2 = game._camera_rect()
	return (pos-view.position)*viewport_size()/view.size

func pixels(value: float) -> float:
	if _draw_scale > 0.0:
		return value * _draw_scale
	return value*viewport_size().x/game._camera_rect().size.x

## 两端都在镜头外时，光束仍可能穿过画面。bounds 已按线宽留边。
static func line_in_view(bounds: Rect2, start: Vector2, end: Vector2) -> bool:
	if bounds.has_point(start) or bounds.has_point(end):
		return true
	if not Rect2(start, Vector2.ZERO).expand(end).intersects(bounds, true):
		return false
	# 已排除横、纵两个分离轴，再检查线段法向上的投影是否相交。
	var normal := (end - start).orthogonal()
	return absf((bounds.get_center() - start).dot(normal)) <= 0.5 * bounds.size.dot(normal.abs())

func label(pos: Vector2, content: String, color: Color, font_size: int = 12) -> void:
	draw_string_outline(game.FONT,pos,content,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,2,Color("15222a", 0.88))
	draw_string(game.FONT,pos,content,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,color)

func bar(pos: Vector2, width: float, value: float, color: Color) -> void:
	draw_rect(Rect2(pos-Vector2.ONE,Vector2(width+2,5)),Color("263245"))
	draw_rect(Rect2(pos,Vector2(width*clampf(value,0,1),3)),color)

## 同一跟随点可以有多架医疗机。每架的生命和能量条占 9 像素，组间留 2 像素。
static func _medivac_bar_origin(origin: Vector2, rows: Dictionary) -> Vector2:
	origin.y = maxf(10.0, origin.y)
	var pixel := Vector2i(origin.round())
	var row := int(rows.get(pixel, 0))
	rows[pixel] = row + 1
	# 靠近画面上沿时，放不下的行向下排。
	var room_above := floori((pixel.y - 10.0) / 11.0)
	var offset := -row if row <= room_above else row - room_above
	return origin + Vector2.DOWN * (offset * 11.0)

func ring(center: Vector2, reach: float, color: Color) -> void:
	draw_arc(point(center),pixels(reach),0,TAU,48,color,1)

func _draw_structure(center: Vector2, dimensions: Vector2, kind: String, race: String, team_color: Color, opacity: float = 1.0, level: int = 1) -> void:
	var footprint := Rect2(center - dimensions * 0.5, dimensions)
	draw_rect(footprint, Color(team_color, 0.3 * opacity))
	draw_rect(footprint, Color(team_color, opacity), false, 1)
	var art_radius := minf(dimensions.x, dimensions.y) / 3.0
	var batteries := UnitArt.tower_batteries(game.sim.catalog[kind], level) if kind == "zerg_tower_cluster" and race == "zerg" else Vector2i.ZERO
	UnitArt.structure(self, center, kind, race, art_radius, Color(game._race_color(race), opacity), batteries)


## 仅在 3D 模型不可用时，用二维土纹标记可见的埋地蟑螂。
func _draw_roach_burrow_marker(p: Vector2, dimensions: Vector2, color: Color, opacity: float) -> void:
	var radius := maxf(2.5, minf(dimensions.x,dimensions.y)*0.48)
	draw_circle(p,radius,Color(0.14,0.08,0.06,0.85*opacity),true,-1.0,true)
	draw_arc(p,radius,0.12,2.25,8,Color(0.85,0.55,0.34,0.9*opacity),1.2,true)
	draw_arc(p,radius,3.05,5.23,8,Color(0.85,0.55,0.34,0.9*opacity),1.2,true)
	draw_line(p+Vector2(-0.56,0.24)*radius,p+Vector2(-0.08,-0.25)*radius,Color(color,opacity),1.0,true)
	draw_line(p+Vector2(-0.08,-0.25)*radius,p+Vector2(0.50,0.14)*radius,Color(color,opacity),1.0,true)

## 卵没有单位实体。以落卵点画生长进度，不能通过卵反推出隐形施法者的位置。
func _draw_infestor_eggs(sim, view: Rect2, alpha: float) -> void:
	if sim.spawn_queue.is_empty() or pixels(1.0) < 12.0:
		return
	var egg_view := view.grow(0.6)
	for egg in sim.spawn_queue:
		if not egg.has("hatch_tick") or not egg_view.has_point(egg.pos) or game._hidden_team(egg.team):
			continue
		var caster: Dictionary = sim.by_id.get(egg.owner_id, {})
		if egg.team != 0 and (caster.is_empty() or not game._unit_visible(caster)):
			continue
		var fraction := clampf((float(sim.tick - egg.laid_tick) + alpha) / maxf(1.0, float(egg.hatch_tick - egg.laid_tick)), 0.0, 1.0)
		var r := maxf(2.5, pixels(0.19)) * (0.78 + 0.22 * fraction + 0.06 * sin(3.0 * TAU * fraction))
		var p := point(egg.pos) + Vector2.DOWN * pixels(0.27)
		draw_circle(p, r, Color("3b2544"), true, -1, true)
		draw_circle(p, r * 0.74, Color("8eb74a"), true, -1, true)
		draw_circle(p + Vector2(-0.24,-0.24) * r, r * 0.24, Color("e7faa5"))
		draw_arc(p, r, -PI/2, -PI/2 + TAU * fraction, 16, game.MINT if egg.team == 0 else game.CORAL, 1.25, true)

## 近景且双方都通过侦测时才画孢子。发射者在屏幕外时跳过自身标记。
func _draw_neural_link(sim, unit: Dictionary, p: Vector2, radius: float, alpha: float) -> void:
	var end := Vector2.ZERO
	var bounds := Rect2(Vector2.ZERO, _draw_size).grow(3.0)
	var draw_motes := false
	if unit.has("neural_target_id") and _draw_scale >= 22.0:
		var target: Dictionary = sim.by_id.get(unit.neural_target_id, {})
		if not target.is_empty() and game._unit_visible(target):
			end = point(_unit_position(target, alpha, sim.tick))
			draw_motes = line_in_view(bounds.grow(pixels(0.38)), p, end)
	if radius <= 0.0 and not draw_motes:
		return
	var phase := fposmod((float(sim.tick) + alpha) / float(sim.rules.tick_rate), 1.0)
	var pulse := 0.5 + 0.5 * sin(phase * TAU)
	var tint := Color(Color("e59dff"), 0.62 + 0.35 * pulse)
	if radius > 0.0:
		for angle in [0.0, PI]:
			draw_arc(p, radius + pulse, angle - 0.85, angle + 0.85, 10, tint, 1.75, true)
	if not draw_motes:
		return
	var side := (end - p).normalized().orthogonal() * minf(pixels(0.38), p.distance_to(end) * 0.17)
	for i in range(5):
		var t := fposmod(phase - float(i) * 0.045, 1.0)
		var mote := p.lerp(end,t) + side * sin(t * TAU)
		if not bounds.has_point(mote):
			continue
		draw_circle(mote, 2.4 - 0.35 * i, Color(tint, sin(PI * t) * (1.0 - 0.18 * i)), true, -1, true)

## 步枪图集按体型三倍绘制，锚点距最远边 114.5/192 帧高，向上取 0.6。
static func rifle_reach(body: Array) -> float:
	return maxf(float(body[0]), float(body[1])) * 3.0 * 0.6

static func _body_in_view(view: Rect2, pos: Vector2, body: Array, kind: String) -> bool:
	var reach := rifle_reach(body) if kind == "rifle" else maxf(float(body[0]), float(body[1]))
	return view.grow(reach).has_point(pos)

## 镜头内单位的状态按原有的单位顺序叠加。这里只补画来自镜头外的范围和连线。
func _draw_remote_links(sim, sources: Array, view: Rect2, alpha: float) -> void:
	for unit in sources:
		var aura: bool = sim.tick < int(unit.get("aura_until_tick", 0))
		var neural: bool = unit.has("neural_target_id") and _draw_scale >= 22.0
		if not aura and not neural and not unit.has("yamato_target"):
			continue
		var stats: Dictionary = sim.catalog[unit.kind]
		var pos := _unit_position(unit, alpha, sim.tick)
		if _body_in_view(view, pos, stats.get("size", DEFAULT_BODY), unit.kind) or not game._unit_visible(unit):
			continue
		if aura and stats.skills.has("aura"):
			var radius := float(stats.skills.aura.radius)
			if view.grow(radius + 1.0 / _draw_scale).has_point(pos):
				ring(pos, radius, Color(game.SHIELD, 0.25))
		if neural:
			_draw_neural_link(sim, unit, point(pos), 0.0, alpha)
		if unit.has("yamato_target"):
			var locked = sim.by_id.get(int(unit.yamato_target))
			if locked != null and line_in_view(view.grow(1.0 / _draw_scale), pos, locked.pos) and sim.is_visible_to(0, locked):
				draw_line(point(pos), point(locked.pos), Color(Color("ffb347"), 0.35), 1)

func _draw() -> void:
	if game==null:return
	var sim = game.sim
	var view: Rect2 = game._camera_rect()
	_draw_view = view
	_draw_size = game._battle_rect().size
	_draw_scale = _draw_size.x / view.size.x
	var pixel := 1.0 / _draw_scale
	var alpha: float = clampf(float(game.accumulator)*float(sim.rules.tick_rate),0,1)
	var show_overlays := _draw_scale >= 12.0
	var world_size := Vector2(sim.rules.world_width, sim.rules.world_height)
	DryBasinGround.draw(self, view, viewport_size(), world_size, game.placing_tower)
	# 原图中央战区40×40、环半径18；实际占领范围仅2.5格。
	var center: Vector2 = sim.economy.center_pos()
	var center_color: Color = game.MUTED if sim.economy.center_owner<0 else (game.MINT if sim.economy.center_owner==0 else game.CORAL)
	if view.grow(20.0).has_point(center):
		draw_rect(Rect2(point(center-Vector2(20,20)),Vector2(pixels(40),pixels(40))),Color(center_color,0.035))
	if view.grow(float(sim.rules.map_reference.central_circle_radius) + pixel).has_point(center):
		ring(center,float(sim.rules.map_reference.central_circle_radius),Color(center_color,0.18))
	if view.grow(float(sim.rules.economy.center_capture_radius) + pixel).has_point(center):
		ring(center,float(sim.rules.economy.center_capture_radius),Color(center_color,0.8))
	if view.grow(56.0 * pixel).has_point(center):
		var cp := point(center)
		var crystal := PackedVector2Array([cp+Vector2(0,-6),cp+Vector2(5,0),cp+Vector2(0,6),cp+Vector2(-5,0)])
		draw_colored_polygon(crystal,center_color)
		label(cp+Vector2(-35,-12),"中央资源井" if sim.economy.center_active(sim.wave) else "第10波开放",center_color,12)
	for scan in sim.radar_scans:
		if game._hidden_team(scan.team) or not view.grow(scan.radius).has_point(scan.pos):
			continue
		var center_screen := point(scan.pos)
		var radius := pixels(scan.radius)
		var tint: Color = game.MINT if scan.team == 0 else game.CORAL
		var progress := float(sim.tick - int(scan.start_tick)) / maxf(1.0, float(scan.until_tick - scan.start_tick))
		draw_circle(center_screen, radius, Color(tint, 0.055))
		draw_arc(center_screen, radius, 0, TAU, 64, Color(tint, 0.55), 1.5, true)
		var sweep := Vector2.from_angle(-PI * 0.5 + TAU * 2.0 * progress)
		draw_line(center_screen, center_screen + sweep * radius, Color(tint, 0.42), 1.5, true)
	for team in range(2):
		var base: Vector2 = sim.base_pos(team)
		var p := point(base)
		var color: Color = game.MINT if team==0 else game.CORAL
		var r := pixels(float(sim.rules.layout.base_radius))
		if view.grow(float(sim.rules.layout.base_radius)).has_point(base):
			draw_circle(p,r,Color(color,0.15))
			draw_arc(p,r,0,TAU,32,color,2)
			# 核心与炮台共用基地中心，防御层失效后只留下核心。
			var core := Rect2(p-Vector2(r*0.5,r*0.45),Vector2(r,r*0.9))
			draw_rect(core,Color(color,0.3))
			draw_rect(core,color,false,1.5)
			draw_line(p+Vector2(-r*0.32,0),p+Vector2(r*0.32,0),color,2)
			if sim.base_has_defense(team):
				var defense_color := Color("ffcd70")
				var fraction: float = sim.base_extra_hp(team)/float(sim.catalog.gate_tower.hp)
				draw_arc(p,r*1.12,-PI*0.5,-PI*0.5+TAU*fraction,40,defense_color,2.5)
				draw_circle(p,r*0.23,defense_color)
				draw_line(p,p+Vector2(r*0.9*(1 if team==0 else -1),0),defense_color,maxf(2.0,r*0.18))
			label(p+Vector2(-14,-r-4),"基地",color)
		var spawn_point: Vector2 = sim.layout_pos(team,"spawn")
		if view.grow(1.0).has_point(spawn_point):
			var spawn_screen := point(spawn_point)
			draw_arc(spawn_screen,pixels(0.4),0,TAU,16,Color(color,0.55),1)
			label(spawn_screen+Vector2(-14,pixels(0.4)+12),"出兵",Color(color,0.7),10)
	for area in sim.skill_areas:
		var config: Dictionary = area.config
		var pending: bool = sim.tick<int(area.ready_tick)
		var show_area := view.grow(float(config.radius) + pixel).has_point(area.pos)
		var show_projectile := pending and bool(config.get("projectile", false))
		var shot := Vector2.ZERO
		if show_projectile:
			var progress := clampf(float(sim.tick-int(area.born))/maxf(1.0,float(int(area.ready_tick)-int(area.born))),0,1)
			shot = area.origin.lerp(area.pos, progress)
			show_projectile = view.grow(maxf(2.0 * pixel, 0.35)).has_point(shot)
		if not show_area and not show_projectile:
			continue
		var tint: Color = game.CORAL if game._hidden_team(int(area.team)) else Color(sim.catalog[area.kind].color)
		if show_area:
			ring(area.pos,float(config.radius),Color(tint,0.4 if pending else 0.9))
			if not pending:draw_circle(point(area.pos),pixels(float(config.radius)),Color(tint,0.12))
		if show_projectile:
			if area.kind == "ghost" and game.medivac_visual != null and game.medivac_visual.ghosts.owns_emp_area(area, game):continue
			var caster = sim.by_id.get(int(area.source_id))
			if caster != null and not sim.is_visible_to(0, caster):continue
			if caster == null and int(area.team) != 0 and sim.catalog[area.kind].skills.has("permanent_cloak"):continue
			draw_circle(point(shot),maxf(2,pixels(0.35)),tint)
	# 射程可能大于镜头外的预热区，按覆盖范围筛选，不能只检查施法者位置。
	var area_sources: Array = game.view_area_sources()
	for unit in area_sources:
		if unit.has("defender_direction"):
			var config: Dictionary = sim.catalog[unit.kind].skills.defender_zone
			if not view.grow(float(config.weapon.range) + pixel).has_point(unit.pos) or not game._unit_visible(unit):
				continue
			var sector := PackedVector2Array([point(unit.pos)])
			var axis: float = unit.defender_direction.angle()
			var half_angle: float = deg_to_rad(float(config.angle_degrees)*0.5)
			for i in range(25):
				var a: float = axis-half_angle+2.0*half_angle*i/24.0
				sector.append(point(unit.pos+Vector2(cos(a),sin(a))*float(config.weapon.range)))
			var color: Color = game.MINT if unit.team==0 else game.CORAL
			draw_colored_polygon(sector,Color(color,0.08))
			sector.append(sector[0])
			draw_polyline(sector,Color(color,0.6),1.5)
	var beam_view := view.grow(maxf(2.5 * pixel, 0.15) + pixel)
	var oracle_beams: Array = []
	for beam in sim.active_beams:
		if beam.mode == "pulsar_beam":
			oracle_beams.append(beam)
			continue
		if game.medivac_visual!=null and game.medivac_visual.owns_heal(beam):continue
		var from: Vector2 = beam.from
		var to: Vector2 = beam.to
		var source = sim.by_id.get(int(beam.source_id))
		var target = sim.by_id.get(int(beam.target_id))
		if source!=null:from=source.pos
		if target!=null:to=target.pos
		if not line_in_view(beam_view, from, to):continue
		if not sim.beam_endpoint_visible(0, beam.source_id) or not sim.beam_endpoint_visible(0, beam.target_id):continue
		var tint: Color = game.MINT if int(beam.team)==0 else game.CORAL
		if bool(beam.get("shield_restore",false)):tint=game.SHIELD
		elif bool(beam.healing):tint=Color("85efd9") if int(beam.team)==0 else game.CORAL
		var a := point(from)
		var b := point(to)
		draw_line(a,b,Color(tint,0.25),maxf(3,pixels(0.16)))
		draw_line(a,b,tint,maxf(1.5,pixels(0.06)))
	var projectile_view := view.grow(0.35 + 1.5 * pixel)
	for projectile in sim.projectiles:
		var shot: Vector2 = projectile.pos
		if projectile.kind == "thor" and game.medivac_visual != null and not game._hidden_team(int(projectile.team)):
			if game.medivac_visual.thors.owns_javelin(projectile):
				continue
			shot += game.medivac_visual.thors.projectile_offset(projectile, float(sim.tick) / float(sim.rules.tick_rate))
		if not projectile_view.has_point(shot):continue
		if game.medivac_visual != null and game.medivac_visual.battlecruisers.owns_projectile(projectile):continue
		if game.medivac_visual != null and projectile.kind in ["adept", "tempest"]:
			var layer := adepts if projectile.kind == "adept" else tempests
			if not layer.show_native_projectile(projectile):continue
		if projectile.kind == "stalker" and not stalkers.show_native_projectile(projectile, game):continue
		if game.medivac_visual != null and projectile.kind in ["cyclone", "banshee"]:
			var fleet = game.medivac_visual.cyclones if projectile.kind == "cyclone" else game.medivac_visual.banshees
			if not fleet.show_native_projectile(projectile, game):continue
		if projectile.kind == "liberator" and not liberators.show_native_projectile(projectile, game):continue
		if projectile.kind == "viking" and game.medivac_visual != null and not game._hidden_team(int(projectile.team)) and game.medivac_visual.vikings.owns_projectile(projectile):continue
		if game.medivac_visual != null and game.medivac_visual.terran_bunkers.owns_projectile(projectile):continue
		if game.medivac_visual != null and game.medivac_visual.zerg_towers.owns_projectile(projectile):continue
		if game.medivac_visual != null and game.medivac_visual.swarm_units.owns_projectile(projectile):continue
		if projectile.kind == "widow_mine" and game.medivac_visual != null and game.medivac_visual.heavy_ground.owns_projectile(projectile):continue
		if game.medivac_visual != null and game.medivac_visual.fleet_spawn.owns_projectile(projectile):continue
		if projectile.kind == "brood_lord" and game.medivac_visual != null and game.medivac_visual.brood_lords.owns_projectile(projectile):continue
		if projectile.kind == "marauder" and game.medivac_visual != null and not game._hidden_team(int(projectile.team)) and game.medivac_visual.marauders.owns_projectile(projectile):continue
		var tint: Color = game.MINT if int(projectile.team)==0 else game.CORAL
		var p := point(shot)
		draw_circle(p,maxf(1.5,pixels(0.09)),tint)
		var visible_storm_ball: bool = projectile.kind == "tempest" and not game._hidden_team(int(projectile.team))
		if str(projectile.kind) not in NO_ATTACK_TRACER_KINDS and not visible_storm_ball:
			var tail: Vector2 = (projectile.goal-projectile.origin).normalized()*0.35
			draw_line(point(shot - tail),p,Color(tint,0.6),1.5)
	var flame_cones: Array = []
	var melee_cones: Array = []
	var effect_view := view.grow(maxf(4.0 * pixel, 0.5))
	for effect in game.effects:
		if effect.type == "cone_attack":
			if game._hidden_team(int(effect.team)) or not game.effect_in_view(effect, view):
				continue
			if effect.kind == "hellbat_mech":
				flame_cones.append(effect)
			elif effect.kind == "ultralisk":
				melee_cones.append(effect)
			continue
		if bool(effect.get("projectile",false)):
			continue
		var color: Color = game.MINT if effect.team==0 else game.CORAL
		if effect.type == "area_impact":
			if view.grow(float(effect.radius) + pixel).has_point(effect.to):
				ring(effect.to,float(effect.radius),Color(color,clampf(float(effect.ttl)/0.16,0,1)))
			continue
		if effect.type == "snipe_impact":
			if effect_view.has_point(effect.to):
				var flash := Color(color, clampf(float(effect.ttl) / 0.16, 0.0, 1.0))
				var hit := point(effect.to)
				draw_arc(hit, maxf(3.0, pixels(0.4)), 0.0, TAU, 16, flash, 1.5)
				draw_circle(hit, 1.4, flash)
			continue
		var splash := float(effect.get("splash", 0.0))
		var show_splash := splash > 0.0 and view.grow(splash + pixel).has_point(effect.to)
		var tracer: bool = effect.type != "attack" or str(effect.get("kind", "")) not in NO_ATTACK_TRACER_KINDS
		if not show_splash and (not tracer or not game.effect_in_view(effect, effect_view)):
			continue
		var a := point(effect.from)
		var b := point(effect.to)
		if effect.type == "point_defense_intercept":
			if game._hidden_team(int(effect.team)):continue
			var drone: Dictionary = sim.by_id.get(effect.source_id, {})
			if not drone.is_empty() and not sim.is_visible_to(0,drone):continue
			var spark := Color(color, clampf(float(effect.ttl) / 0.16, 0, 1))
			draw_line(a,b,spark,1)
			if effect_view.has_point(effect.to):
				draw_arc(b,maxf(2,pixels(0.22)),0,TAU,12,spark,1.5)
			continue
		if effect.type=="yamato":
			var fade: float = clampf(float(effect.ttl)/0.5,0,1)
			draw_line(a,b,Color(Color("ffb347"),fade),maxf(2,pixels(0.35)))
			draw_line(a,b,Color(game.INK,fade),1)
			if effect_view.has_point(effect.to):
				draw_circle(b,maxf(2,pixels(0.5))*fade,Color(Color("ffb347"),fade*0.4))
			continue
		if effect.type=="line_attack":
			if effect.kind == "piercer" and game.medivac_visual != null and game.medivac_visual.piercers.owns_segment(effect):
				continue
			if effect.has("colossus_source") and game.medivac_visual != null and game.medivac_visual.protoss.entries.has(effect.colossus_source) and not game._hidden_team(int(effect.team)):
				continue
			if effect.has("hellion_source") and game.hellion_visual.has_model(int(effect.hellion_source)):
				continue
			color=Color(game.sim.catalog[effect.kind].color) if not game._hidden_team(int(effect.team)) else game.CORAL
			color.a=clampf(float(effect.ttl)/0.24,0,1)
			var width: float = float(effect.get("half_width",0.3))*2.0 if str(effect.get("effect",""))=="flame" else 0.15
			draw_line(a,b,color,maxf(1,pixels(width)))
		else:
			color.a=clampf(float(effect.ttl)/0.16,0,1)
			if effect.has("muzzle"):color=Color(Color("ffb347"),color.a)
			if tracer:
				draw_line(a,b,color,1.5)
			if show_splash:
				draw_arc(b,pixels(splash),0,TAU,48,Color(color,color.a*0.5),1)
	var rifle_body: Array = sim.catalog["rifle"].get("size",[0.8,0.8])
	# 图集含透明留白，整帧约为主体三倍；跟随世界尺寸和相机缩放。
	var rifle_frame_world: float = maxf(float(rifle_body[0]),float(rifle_body[1]))*3.0
	var corpse_view := view.grow(rifle_frame_world * 2.0)
	for corpse in game.rifle_visual.corpses:
		if corpse_view.has_point(corpse.pos):
			game.rifle_visual.draw_corpse(self,point(corpse.pos),corpse,pixels(rifle_frame_world))
	# 模型合成后还要画状态条，复用这次裁剪、侦测和投影结果。
	var overlay_units: Array = []
	var overlay_frames: Array[Rect2] = []
	for unit in game.view_units():
		if unit.kind == "locust" and game.medivac_visual != null and game.medivac_visual.fleet_spawn.inside_egg(unit.id):
			continue
		var position: Vector2 = _unit_position(unit, alpha, sim.tick)
		if not sim.is_visible_to(0, unit):continue
		var stats: Dictionary = sim.catalog[unit.kind]
		var body: Array = stats.get("size",DEFAULT_BODY)
		if unit.kind == "adept" and unit.has("shade_position") and not game._hidden_team(int(unit.team)):
			var shade: Vector2 = unit.shade_previous.lerp(unit.shade_position,alpha)
			if view.grow(float(body[0])).has_point(shade):
				adepts.projection.draw_shade(self, self, unit, maxf(float(body[0]), float(body[1])), alpha, adepts.render_time(sim, alpha))
		if not _body_in_view(view, position, body, unit.kind):continue
		var p := point(position)
		var dimensions := Vector2(pixels(float(body[0])),pixels(float(body[1])))
		if show_overlays:
			overlay_units.append(unit)
			overlay_frames.append(Rect2(p, dimensions))
		var color: Color = game.MINT if unit.team==0 else game.CORAL
		var hidden: bool = game._hidden_team(int(unit.team))
		var tint: Color = Color("4a5a6c") if hidden else Color(stats.color)
		if sim.is_cloaked(unit) and sim.tick >= int(unit.get("revealed_until_tick", 0)):
			tint.a = 0.55
		if (not hidden and unit.kind == "roach" and bool(unit.get("burrowed", false))
				and (game.medivac_visual == null or not game.medivac_visual.has_model(int(unit.id)))):
			_draw_roach_burrow_marker(p,dimensions,color,tint.a)
			continue
		# 模型的边界与配置的宽高一致；全图不额外放大，近景下才显示细节。
		if sim.is_structure(unit):
			var level := int(unit.get("tower_level", 1))
			if game.medivac_visual != null and (
					(unit.kind == "protoss_photon_cannon" and game.medivac_visual.photon_cannons.has_model(int(unit.id))) or
					(unit.kind == "terran_bunker" and game.medivac_visual.terran_bunkers.has_model(int(unit.id))) or
					(unit.kind == "zerg_tower_cluster" and game.medivac_visual.zerg_towers.has_model(int(unit.id)))):
				draw_arc(p,maxf(dimensions.x,dimensions.y)*0.55,0,TAU,20,Color(color,0.8),1)
			else:
				_draw_structure(p, dimensions, unit.kind, sim.visible_race(0, int(unit.team)), color, 1.0, level)
			if pixels(1.0) >= 8.0:
				var name_label := str(stats.name)
				if unit.kind == "zerg_tower_cluster":
					name_label += " %d级" % level
				label(p+Vector2(-16,-dimensions.y*0.5-5),"?" if hidden else name_label,color)
		else:
			draw_rect(Rect2(p-dimensions*.5,dimensions),Color(tint,0.14))
			if hidden:draw_rect(Rect2(p-dimensions*.5,dimensions),tint)
			elif unit.kind == "hellbat" and game.hellion_visual.has_model(int(unit.id)):
				draw_arc(p, maxf(dimensions.x, dimensions.y) * 0.55, 0, TAU, 16, Color(color, 0.8), 1)
			elif unit.kind == "rifle":
				draw_arc(p,maxf(dimensions.x,dimensions.y)*0.55,0,TAU,16,Color(color,0.8),1)
				game.rifle_visual.draw_unit(self,p,unit,pixels(rifle_frame_world))
			elif unit.kind == "mortar":
				var diameter := maxf(dimensions.x, dimensions.y)
				draw_arc(p, diameter * 0.55, 0, TAU, 20, Color(color, 0.8), 1)
				if not tanks.has_model(unit.id):
					tanks.draw_fallback(self, p, diameter, unit, game, alpha)
			elif game.medivac_visual != null and game.medivac_visual.has_model(int(unit.id)):
				# Shared 3D layer is composited below, before all tactical overlays.
				draw_arc(p,maxf(dimensions.x,dimensions.y)*0.55,0,TAU,20,Color(color,0.8),1)
			elif unit.kind in ["adept", "tempest"]:
				var fleet := adepts if unit.kind == "adept" else tempests
				var diameter := maxf(dimensions.x, dimensions.y)
				draw_arc(p, diameter * 0.55, 0, TAU, 16, Color(color, 0.8), 1)
				fleet.draw_fallback(self, p, diameter, unit, game, alpha)
			elif unit.kind == "ghost" and game.medivac_visual != null:
				var diameter := maxf(dimensions.x, dimensions.y)
				draw_arc(p, diameter * 0.55, 0, TAU, 20, Color(color, 0.8), 1)
				game.medivac_visual.ghosts.draw_fallback(self, p, diameter, unit, game, alpha)
			elif unit.kind in ["cyclone", "banshee"]:
				var diameter := maxf(dimensions.x, dimensions.y)
				draw_arc(p, diameter*0.55, 0, TAU, 20, Color(color,0.8), 1)
				if game.medivac_visual != null:
					var fleet = game.medivac_visual.cyclones if unit.kind == "cyclone" else game.medivac_visual.banshees
					fleet.draw_fallback(self, p, diameter, unit, game, alpha)
				else:
					var motion: Vector2 = unit.pos - unit.prev
					var heading := motion.angle() if not motion.is_zero_approx() else (0.0 if unit.team == 0 else PI)
					CycloneBansheeSprites.draw_unit(self, unit.kind, p, diameter, heading, heading, 0.0, INF, 0, tint.a)
			elif unit.kind == "infested_terran":
				var facing: Vector2 = unit.pos - unit.prev
				var victim: Dictionary = sim.by_id.get(unit.get("attack_target_id", 0), {})
				if not victim.is_empty() and game._unit_visible(victim):
					facing = victim.pos - position
				if facing.is_zero_approx():
					facing = Vector2.RIGHT if unit.team == 0 else Vector2.LEFT
				draw_set_transform(p, facing.angle(), Vector2.ONE)
				UnitArt.draw(self, Vector2.ZERO, unit.kind, tint, dimensions.x / 3.0)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			elif unit.kind == "interceptor":
				UnitArt.draw_interceptor(self,p,tint,dimensions,unit.get("strafe_heading",Vector2.RIGHT if int(unit.team)==0 else Vector2.LEFT))
			elif unit.kind == "dark_templar":
				var diameter := maxf(dimensions.x, dimensions.y)
				draw_arc(p, diameter * 0.55, 0, TAU, 20, Color(color, 0.8), 1)
				dark_templars.draw_fallback(self, p, diameter, tint.a, unit, game, alpha)
			elif unit.kind in ["stalker", "vanguard"]:
				var walkers := stalkers if unit.kind == "stalker" else vanguards
				walkers.draw_fallback(self, p, minf(dimensions.x,dimensions.y)/3.0, tint.a, unit, game, alpha)
			elif unit.kind == "liberator":
				var heading: Vector2 = unit.get("defender_direction", unit.pos - unit.prev)
				if heading.is_zero_approx():
					heading = Vector2.RIGHT if unit.team == 0 else Vector2.LEFT
				var tick := liberators.render_time(sim, alpha) * float(sim.rules.tick_rate)
				var progress := liberators.deployment_progress(unit, sim, tick)
				# The portrait's bow points up. HUD marks remain in screen coordinates.
				draw_set_transform(p, Vector2.UP.angle_to(heading), Vector2.ONE)
				UnitArt.draw_liberator(self, Vector2.ZERO, minf(dimensions.x,dimensions.y)/3.0, tint.a, progress)
				draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)
			else:UnitArt.draw(self,p,unit.kind,tint,minf(dimensions.x,dimensions.y)/3.0,str(stats.get("symbol","?")))

	if game.medivac_visual!=null:
		game.hellion_visual.draw_if_ground_only(self, game.medivac_visual, self)
		game.medivac_visual.draw_layer(self,self)
		game.medivac_visual.battlecruisers.draw_traces(self, self, game.medivac_visual.clock)
		game.medivac_visual.thors.draw_ordnance(self, self, game, game.medivac_visual.thors.render_time(sim, alpha))
		game.medivac_visual.terran_bunkers.draw_ordnance(self, self, game, alpha)
		game.medivac_visual.marauders.draw_ordnance(self, self, game, game.medivac_visual.marauders.render_time(sim, alpha))
		game.medivac_visual.tanks.draw_ordnance(self, self, game, game.medivac_visual.clock)
		game.medivac_visual.assault_vikings.draw_ordnance(self, self, game, game.medivac_visual.assault_vikings.render_time(sim, alpha))
		adepts.draw_effects(self, self, game, alpha)
		tempests.draw_effects(self, self, game, alpha)
		game.medivac_visual.ghosts.draw_effects(self, self, game, alpha)
		dark_templars.draw_effects(self, self, game, dark_templars.render_time(sim, alpha))
		vanguards.draw_effects(self, self, game, vanguards.render_time(sim, alpha))
		stalkers.draw_effects(self, self, game, stalkers.render_time(sim, alpha))
		game.medivac_visual.cyclones.draw_ordnance(self, self, game, game.medivac_visual.cyclones.render_time(sim, alpha))
		game.medivac_visual.banshees.draw_ordnance(self, self, game, game.medivac_visual.banshees.render_time(sim, alpha))
		liberators.draw_ordnance(self, self, game, liberators.render_time(sim, alpha))
		game.medivac_visual.vikings.draw_ordnance(self, self, game, game.medivac_visual.vikings.render_time(sim, alpha))
		game.medivac_visual.protoss.lances.draw(self, self, game, game.medivac_visual.protoss.entries)
		game.medivac_visual.draw_healing(self,self)
		for effect in flame_cones:
			game.medivac_visual.hellbat_mechs.draw_fallback_flame(self, self, effect)
	_draw_oracle_beams(sim, oracle_beams, beam_view, alpha)
	_draw_infestor_eggs(sim, view, alpha)
	# 雷兽与恶蝠共用命中几何，不共用喷火画法。
	for effect in melee_cones:
		var origin := point(effect.from)
		var heading := point(effect.to) - origin
		var half_angle := deg_to_rad(float(effect.angle_degrees) * 0.5)
		var sweep := PackedVector2Array([origin])
		for i in range(13):
			sweep.append(origin + heading.rotated(lerpf(-half_angle, half_angle, float(i) / 12.0)))
		draw_colored_polygon(sweep, Color("e7ccaf", 0.22 * clampf(float(effect.ttl) / 0.16, 0.0, 1.0)))
	# Overlay pass after the transparent aircraft layer; no bars/status information hidden by models.
	if show_overlays:
		_draw_remote_links(sim, area_sources, view, alpha)
	var medivac_rows := {}
	for index in overlay_units.size():
		var unit: Dictionary = overlay_units[index]
		var stats: Dictionary = sim.catalog[unit.kind]
		var p := overlay_frames[index].position
		var dimensions := overlay_frames[index].size
		var color: Color = game.MINT if unit.team==0 else game.CORAL
		var hidden: bool = game._hidden_team(int(unit.team))

		if hidden:
			label(p+Vector2(-3,4),"?",color)
			continue
		if unit.get("watch_state","") == "deployed":
			draw_arc(p,maxf(4,dimensions.x*0.65),0,TAU,24,Color(color,0.7),1)
		if sim.tick < int(unit.get("interference_until_tick",0)):
			var half := maxf(4,dimensions.x*0.46)
			draw_rect(Rect2(p-Vector2(half,half),Vector2(half,half)*2),Color("a7c9ff"),false,1.5)
		if sim.tick < int(unit.get("armor_reduction_until_tick",0)):
			var marker := maxf(3,dimensions.x*0.3)
			draw_polyline(PackedVector2Array([p+Vector2(-marker,0),p+Vector2(0,marker),p+Vector2(marker,0)]),Color("ffb963"),2)
		if unit.get("channeling_skill", "") == "snipe":
			var aim_radius := maxf(4.0, dimensions.x * 0.62)
			draw_arc(p, aim_radius, -PI * 0.3, PI * 0.3, 10, Color("ffcd70"), 1.5)
			draw_arc(p, aim_radius, PI * 0.7, PI * 1.3, 10, Color("ffcd70"), 1.5)
		if sim.tick<int(unit.get("barrier_until_tick",0)) and float(unit.get("barrier_hp",0))>0:
			draw_arc(p,maxf(4,dimensions.x*.7),0,TAU,20,Color("b9a2ff"),2)
		if unit.has("neural_target_id") or unit.has("neural_controller_id"):
			_draw_neural_link(sim, unit, p, dimensions.x * 0.57, alpha)
		if sim.tick < int(unit.get("fungal_until_tick", 0)):
			var root_radius := dimensions.x * 0.51
			draw_arc(p, root_radius, 0.38, PI - 0.38, 12, Color("acda43"), 1.7, true)
			for angle in [0.58, PI / 2, PI - 0.58]:
				draw_circle(p + Vector2.from_angle(angle) * root_radius, maxf(1.6, root_radius * 0.16), Color("d5fa64"))
		elif sim.tick<int(unit.get("root_until_tick",0)):
			draw_line(p-Vector2(dimensions.x*.5,0),p+Vector2(dimensions.x*.5,0),Color("9cba51"),2)
		if sim.tick<int(unit.get("aura_until_tick",0)) and stats.skills.has("aura"):
			draw_arc(p,pixels(float(stats.skills.aura.radius)),0,TAU,48,Color(game.SHIELD,0.25),1)
		if unit.has("yamato_target"):
			var charge: float = Yamato.charge(sim,unit)
			if charge>=0:
				draw_arc(p,maxf(4,dimensions.x*.6),-PI*.5,-PI*.5+TAU*charge,24,Color("ffb347"),2)
				var locked = sim.by_id.get(int(unit.yamato_target))
				if locked!=null and sim.is_visible_to(0, locked):draw_line(p,point(locked.pos),Color(Color("ffb347"),0.35),1)
		var clearance := dimensions.y * 0.5
		if game.medivac_visual != null and unit.kind in ["viking", "viking_assault"]:
			var fleet = game.medivac_visual.vikings if unit.kind == "viking" else game.medivac_visual.assault_vikings
			if fleet.has_model(unit.id):
				var flight: float = fleet.entries[unit.id].actor.flight_progress
				# The upper wing is fully extended before the aircraft finishes rising.
				clearance = maxf(dimensions.x, dimensions.y) * lerpf(0.72, 1.16, smoothstep(0.0, 0.85, flight))
		elif unit.kind == "dark_templar":
			clearance = maxf(dimensions.x, dimensions.y) * dark_templars.blade_bar_clearance(unit.id, dark_templars.render_time(sim, alpha))
		elif unit.kind == "vanguard":
			clearance = maxf(dimensions.x, dimensions.y) * vanguards.blade_bar_clearance(unit.id, vanguards.render_time(sim, alpha))
		elif unit.kind == "stalker":
			clearance = maxf(dimensions.x, dimensions.y) * 0.90
		elif unit.kind == "liberator":
			var tick := liberators.render_time(sim, alpha) * float(sim.rules.tick_rate)
			var fold := liberators.deployment_progress(unit, sim, tick)
			clearance = maxf(dimensions.x, dimensions.y) * liberators.hud_clearance(fold)
		elif unit.kind == "cyclone":
			# An oblique track corner extends beyond half the square footprint.
			clearance = maxf(dimensions.x, dimensions.y) * 0.59
		elif game.medivac_visual != null and unit.kind in ["sentry", "disruptor", "colossus"]:
			clearance = game.medivac_visual.protoss.bar_clearance(unit.id, dimensions)
		var bar_origin := p + Vector2(-dimensions.x * 0.5, -clearance)
		if unit.kind == "medivac" and p.y >= 0.0:
			bar_origin = _medivac_bar_origin(bar_origin, medivac_rows)
		bar(bar_origin + Vector2.UP * 5, dimensions.x, float(unit.hp) / float(stats.hp), color)
		if float(stats.get("shield",0))>0:
			bar(bar_origin + Vector2.UP * 9, dimensions.x, float(unit.shield) / float(stats.shield), game.SHIELD)
		if float(stats.get("energy",0))>0:
			var energy_y: float = -13.0 if float(stats.shield)>0 else -9.0
			bar(bar_origin + Vector2(0, energy_y), dimensions.x, float(unit.energy) / float(stats.energy), Color("ad86ef"))
		if sim.tick<int(unit.get("stim_until_tick",0)):
			draw_rect(Rect2(p-dimensions*.5,dimensions),Color("ffbe65"),false,1.5)
		if sim.tick<int(unit.get("slow_until_tick",0)):
			draw_line(p+Vector2(-dimensions.x*.5,dimensions.y*.5+2),p+Vector2(dimensions.x*.5,dimensions.y*.5+2),Color("77cfff"),2)
		if unit.has("siege_state") and unit.siege_state!="mobile":
			var skills: Dictionary = stats.skills
			var config: Dictionary = skills.defender_zone if skills.has("defender_zone") else skills.deployment
			var state: String = unit.siege_state
			if state=="deploying" or state=="packing":
				var duration: float = float(config.deploy_seconds) if state=="deploying" else float(config.pack_seconds)
				var progress: float = 1.0-float(unit.siege_until_tick-sim.tick)/(duration*float(sim.rules.tick_rate))
				bar(p+Vector2(-dimensions.x*.5,dimensions.y*.5+5),dimensions.x,progress,Color("f5b66e"))
			elif state=="deployed":
				draw_rect(Rect2(p-dimensions*.5-Vector2.ONE,dimensions+Vector2.ONE*2),color,false,1)
		if unit.has("weapon_index") and pixels(1.0)>=24.0:
			var config: Dictionary = stats.skills.weapon_switch
			label(p+Vector2(-15,dimensions.y*.5+16),str(config.weapons[int(unit.weapon_index)].label),color,10)

	_draw_tower_placement()
	_draw_scale = 0.0

## 飞机与靶点按战场插值定位。看不见发射者时只在可见受击处绘制电光。
func _draw_oracle_beams(sim, beams: Array, bounds: Rect2, alpha: float) -> void:
	for beam in beams:
		var target = sim.by_id.get(beam.target_id)
		var source = sim.by_id.get(beam.source_id)
		var end: Vector2 = target.prev.lerp(target.pos, alpha) if target != null else beam.to
		var start: Vector2 = source.prev.lerp(source.pos, alpha) if source != null else beam.from
		if not line_in_view(bounds, start, end) or not sim.beam_endpoint_visible(0, beam.target_id):
			continue
		var hit := point(end)
		var tint: Color = game.MINT if beam.team == 0 else game.CORAL
		if sim.beam_endpoint_visible(0, beam.source_id):
			var origin := point(start)
			draw_line(origin, hit, Color(tint, 0.35), maxf(3.0, pixels(0.18)), true)
			draw_line(origin, hit, tint.lightened(0.42), maxf(1.2, pixels(0.065)), true)
		if bounds.has_point(end):
			draw_circle(hit, maxf(2.5, pixels(0.15)), Color(tint, 0.75))
			draw_circle(hit, maxf(1.0, pixels(0.07)), tint.lightened(0.7))

## 与鼠标和触摸共用的选址覆盖层，判定完全由模拟器负责。
func _draw_tower_placement() -> void:
	if not game.placing_tower:return
	var sim = game.sim
	var bounds: Dictionary = sim.rules.layout.bounds
	var middle: float = float(sim.rules.world_width)*0.5
	var own_origin := Vector2(float(bounds.left),float(bounds.top))
	var own_size := Vector2(middle-float(bounds.left),float(bounds.bottom)-float(bounds.top))
	draw_rect(Rect2(point(own_origin),Vector2(pixels(own_size.x),pixels(own_size.y))),Color(game.MINT,0.09))
	var enemy_origin := Vector2(middle,float(bounds.top))
	var enemy_size := Vector2(float(bounds.right)-middle,own_size.y)
	draw_rect(Rect2(point(enemy_origin),Vector2(pixels(enemy_size.x),pixels(enemy_size.y))),Color(game.CORAL,0.07))
	if not game.tower_preview_visible:return
	var location: Vector2 = game.tower_preview
	var kind: String = sim.tower_kind(0)
	var stats: Dictionary = sim.catalog[kind]
	var reach := 0.0
	for mode in stats.attack_modes:reach=maxf(reach,float(mode.range))
	ring(location, reach, Color(game.MINT, 0.45))
	ring(location, sim.tower_placement_radius(0), Color(game.MINT, 0.85))
	var body: Array = stats["size"]
	var dimensions := Vector2(pixels(float(body[0])), pixels(float(body[1])))
	_draw_structure(point(location), dimensions, kind, sim.visible_race(0, 0), game.MINT, 0.62)
