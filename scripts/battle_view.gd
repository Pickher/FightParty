extends Node2D
const CaptureMotion = preload("res://scripts/visuals/capture_motion.gd")
const Yamato = preload("res://scripts/skills/yamato.gd")
const Status = preload("res://scripts/skills/services/status_service.gd")
const InfestedEggs = preload("res://scripts/visuals/infested_eggs.gd")
const RifleVisual = preload("res://scripts/rifle_visual.gd")
const MudbeastLayer = preload("res://scripts/visuals/mudbeast_layer.gd")
const BlastratLayer = preload("res://scripts/visuals/blastrat_layer.gd")
const InfectorLayer = preload("res://scripts/visuals/infector_layer.gd")
const DemolisherLayer = preload("res://scripts/visuals/assault/demolisher_layer.gd")
const MedicLayer = preload("res://scripts/visuals/assault/medic_layer.gd")
const TransportLayer = preload("res://scripts/visuals/assault/transport_layer.gd")
const StarVisual = preload("res://scripts/visuals/expedition_star.gd")
const FirebikeVisual = preload("res://scripts/visuals/firebike_visual.gd")
const UnitArt = preload("res://scripts/unit_art.gd")
const FrontArt = preload("res://scripts/visuals/front_art.gd")
const Flight = preload("res://scripts/skills/services/projectile_service.gd")
const TideGround = preload("res://scripts/visuals/tide_ground.gd")
const DryBasinGround = preload("res://scripts/visuals/dry_basin_ground.gd")
const AdeptTempestLayer = preload("res://scripts/visuals/adept_tempest_layer.gd")
const CycloneBansheeSprites = preload("res://scripts/visuals/cyclone_banshee_sprites.gd")
const LiberatorLayer = preload("res://scripts/visuals/liberator_layer.gd")
const DarkTemplarLayer = preload("res://scripts/visuals/dark_templar_layer.gd")
const WalkerLayer = preload("res://scripts/visuals/protoss_walker_layer.gd")
const TankLayer = preload("res://scripts/visuals/tank_layer.gd")
# 只隐藏普通攻击连线和弹丸尾线，保留命中效果与动作。
const NO_ATTACK_TRACER_KINDS := ["rifle","expedition_assault",FirebikeVisual.KIND,MudbeastLayer.KIND,BlastratLayer.KIND,TransportLayer.KIND,StarVisual.KIND,FrontArt.BREAKER,FrontArt.FLAK,"mortar","ghost","marauder","terran_bunker","viking_assault","infested_terran"]
## 独立的战场画布由 SubViewport 裁剪；缩放只影响显示，不改模拟单位。
var game
@onready var liberators: LiberatorLayer = game.medivac_visual.liberators if game != null and game.medivac_visual != null else LiberatorLayer.new()
@onready var tanks: TankLayer = game.medivac_visual.tanks if game != null and game.medivac_visual != null else TankLayer.new()

@onready var adepts: AdeptTempestLayer = game.medivac_visual.adepts if game != null and game.medivac_visual != null else AdeptTempestLayer.new("adept")
@onready var tempests: AdeptTempestLayer = game.medivac_visual.tempests if game != null and game.medivac_visual != null else AdeptTempestLayer.new("tempest")
@onready var dark_templars: DarkTemplarLayer = game.medivac_visual.dark_templars if game != null and game.medivac_visual != null else DarkTemplarLayer.new()
@onready var stalkers: WalkerLayer = game.medivac_visual.stalkers if game != null and game.medivac_visual != null else WalkerLayer.new("stalker")
@onready var vanguards: WalkerLayer = game.medivac_visual.vanguards if game != null and game.medivac_visual != null else WalkerLayer.new("vanguard")

func _unit_position(unit: Dictionary, alpha: float, tick: int) -> Vector2:
	if unit.kind == TransportLayer.KIND:
		return TransportLayer.display_position(unit,alpha,float(game.sim.rules.tick_rate),game._camera_rect())
	if unit.kind == BlastratLayer.KIND and game.medivac_visual != null:
		var rat: Dictionary = game.medivac_visual.blastrats.entries.get(unit.id,{})
		if not rat.is_empty():return rat.pos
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
	return game._battle_rect().size

func _process(delta: float) -> void:
	if game!=null and game.medivac_visual!=null:game.medivac_visual.sync(self,delta)
	if game != null:
		game.hellion_visual.sync_shared(self, game.medivac_visual, delta)
	queue_redraw()

func point(pos: Vector2) -> Vector2:
	var view: Rect2 = game._camera_rect()
	return (pos-view.position)*viewport_size()/view.size

func pixels(value: float) -> float:
	return value*viewport_size().x/game._camera_rect().size.x

# 3D 实例已满时，备用图形的双镰也面朝当前目标。
func _draw_ultralisk_fallback(unit: Dictionary, pos: Vector2, radius: float, tint: Color) -> void:
	var direction: Vector2 = unit.pos - unit.prev
	var target_id: int = unit.attack_target_id if unit.attack_phase == "firing" else unit.locked_target_id
	var target: Dictionary = game.sim.by_id.get(target_id, {})
	if not target.is_empty() and game.sim.is_visible_to(0, target):
		direction = target.pos - unit.pos
	elif target_id < 0:
		direction = game.sim.base_pos(1 - unit.team) - unit.pos
	if direction.is_zero_approx():
		direction = Vector2.RIGHT if unit.team == 0 else Vector2.LEFT
	draw_set_transform(pos, direction.angle(), Vector2.ONE)
	UnitArt.draw(self, Vector2.ZERO, unit.kind, tint, radius * .8)
	draw_set_transform(Vector2.ZERO, 0., Vector2.ONE)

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

## 基地装甲共用切角、侧壁和左上方入射光。坐标以近景下 42 像素半径为基准。
func _base_plate(center: Vector2, half: Vector2, cut: float, metal: Color) -> void:
	var x := half.x
	var y := half.y
	var rim := PackedVector2Array([
		Vector2(-x+cut,-y), Vector2(x-cut,-y), Vector2(x,-y+cut), Vector2(x,y-cut),
		Vector2(x-cut,y), Vector2(-x+cut,y), Vector2(-x,y-cut), Vector2(-x,-y+cut)])
	for i in rim.size():
		rim[i] += center
	var wall := PackedVector2Array([rim[3],rim[4],rim[5],rim[6]])
	for i in range(6,2,-1):
		wall.append(rim[i]+Vector2(0,4))
	draw_colored_polygon(wall,Color("101e2a"))
	var light := metal.lightened(0.32)
	var shade := metal.darkened(0.37)
	draw_polygon(rim,PackedColorArray([light,metal,metal,shade,shade,metal,metal,light]))
	draw_polyline(PackedVector2Array([rim[6],rim[7],rim[0],rim[1]]),Color("d5edf9",0.76),1.2,true)
	draw_polyline(PackedVector2Array([rim[2],rim[3],rim[4],rim[5],rim[6]]),Color("05121f"),1.6,true)

func _draw_base_hull(p: Vector2, radius: float, tint: Color, facing: float, defended: bool) -> void:
	draw_set_transform(p,0.0,Vector2.ONE*(radius/42.0))
	draw_circle(Vector2(4,6),40,Color("0b0e14",0.38),true,-1,true)
	draw_circle(Vector2.ZERO,39,Color("101a24"),true,-1,true)
	_base_plate(Vector2.ZERO,Vector2(35,32),19,Color("3b5366"))
	# 四角支撑舱的灯带标明阵营，中间留出炮管和散热器。
	for sx in [-1,1]:
		for sy in [-1,1]:
			var pod := Vector2(22*sx,19*sy-2)
			_base_plate(pod,Vector2(10,11),5,Color("66879d").lerp(tint,0.22))
			draw_rect(Rect2(pod+Vector2(-6,-6),Vector2(12,4)),Color("071522"))
			draw_rect(Rect2(pod+Vector2(-5,-5),Vector2(10,2)),tint)
			for vent in 3:
				draw_rect(Rect2(pod+Vector2(-5+vent*4,1),Vector2(2,5)),Color("172c3b"))
	_base_plate(Vector2(0,-2),Vector2(21,22),12,Color("718ca0"))
	draw_circle(Vector2(0,-2),18,Color("0b1925"),true,-1,true)
	# 基地防御层失效后移除朝向敌方的炮管，保留中心反应堆。
	if defended:
		_base_plate(Vector2(26*facing,-2),Vector2(13,5),2,Color("547084"))
		draw_line(Vector2(16*facing,-2),Vector2(38*facing,-2),Color("ffc051"),2,true)
		draw_rect(Rect2(Vector2(33*facing-2,-8),Vector2(4,12)),Color("182a39"))
	var core := Vector2(0,-3)
	_base_plate(core,Vector2(14,14),8,Color("264156"))
	draw_circle(core,15,Color(tint,0.18),true,-1,true)
	draw_arc(core,11,0,TAU,32,tint,1.8,true)
	draw_circle(core,8,Color("051929"),true,-1,true)
	draw_circle(core,6,tint,true,-1,true)
	draw_circle(core+Vector2(-1,-1),3.5,tint.lightened(0.82),true,-1,true)
	draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)

func _draw_site_label(center: Vector2, caption: String, tint: Color) -> void:
	var half := caption.length()*7+9
	var panel := PackedVector2Array([center+Vector2(-half,-12),center+Vector2(half-6,-12),
		center+Vector2(half,-6),center+Vector2(half,12),center+Vector2(-half+6,12),center+Vector2(-half,6)])
	draw_colored_polygon(panel,Color("081828",0.9))
	draw_line(panel[0],panel[1],Color(tint,0.85),1.2)
	draw_string(game.FONT,center+Vector2(-half,5),caption,HORIZONTAL_ALIGNMENT_CENTER,half*2,14,tint)

func _draw_base(p: Vector2, radius: float, team: int, tint: Color) -> void:
	var defended: bool = game.sim.base_has_defense(team)
	var facing := 1.0 if team == 0 else -1.0
	var gold := Color("ffcd70")
	if radius >= 24.0:
		_draw_base_hull(p,radius,tint,facing,defended)
		_draw_site_label(p-Vector2(0,radius*1.12+20),"我方基地" if team==0 else "敌方基地",tint)
	else:
		draw_circle(p,radius,Color("122737"),true,-1,true)
		if defended:
			draw_line(p,p+Vector2(facing*radius*0.9,0),gold,2,true)
		draw_circle(p,radius*0.42,tint,true,-1,true)
		label(p+Vector2(-12,-radius-5),"基地",tint)
	draw_arc(p,radius,0,TAU,64,tint,1.2,true)
	if defended:
		var fraction: float = game.sim.base_extra_hp(team)/float(game.sim.catalog.gate_tower.hp)
		var start := -PI*0.5
		draw_arc(p,radius*1.12,start,start+TAU*fraction,64,Color("342312",0.7),4,true)
		draw_arc(p,radius*1.12,start,start+TAU*fraction,64,gold,2.5,true)

## 首波前显示从我方出兵点到中央资源井的进军方向。只读取我方已经提交的阵型。
func _draw_staging(origin: Vector2, target: Vector2, tint: Color) -> void:
	var start := point(origin)
	var goal := point(target)
	var direction := start.direction_to(goal)
	var side := direction.orthogonal()
	var length := start.distance_to(goal)
	var radius := clampf(pixels(2.5),24.0,86.0)
	draw_circle(start,radius,Color("09273d36"),true,-1,true)
	draw_arc(start,radius,0,TAU,64,Color(tint,0.42),1.5,true)
	for i in 4:
		var a := i*PI*0.5-0.4
		draw_arc(start,radius-5,a,a+0.8,14,Color(tint,0.82),2.5,true)
	if not game.sim.rules.get("frontier",false):
		var edge := pixels(float(game.sim.rules.economy.center_capture_radius))
		draw_dashed_line(start+direction*radius,goal-direction*edge,Color(tint,0.68),2,12)
		for distance in range(ceili(radius+45),int(length-edge),144):
			var anchor := start+direction*distance
			for step in 2:
				var tip := anchor+direction*step*10
				var arrow := PackedVector2Array([tip-direction*7-side*8,tip,tip-direction*7+side*8])
				draw_polyline(arrow,Color("081b2fb0"),5,true)
				draw_polyline(arrow,Color(tint,0.7+step*0.3),2.8,true)
	var members: Array = game.sim.deployment_members(0)
	if members.is_empty():
		_draw_spawn(start,pixels(0.4),0,tint)
		return
	for member in members:
		var center := point(origin+member.position)
		var size := maxf(2.0,pixels(member.radius))
		draw_circle(center,size,Color("0d3048cd"),true,-1,true)
		draw_arc(center,size,0,TAU,20,tint,1.5,true)
		if size>=6.0:
			draw_circle(center,size*0.43,Color(tint,0.65),true,-1,true)

func _draw_spawn(p: Vector2, radius: float, team: int, tint: Color) -> void:
	if radius < 6.0:
		draw_arc(p,radius,0,TAU,16,tint,1,true)
		label(p+Vector2(-10,radius+12),"出兵",tint,10)
		return
	draw_circle(p,radius,Color("081828",0.74),true,-1,true)
	draw_arc(p,radius,0,TAU,32,tint,1.5,true)
	var tip := Vector2.RIGHT * radius * (0.45 if team==0 else -0.45)
	var side := Vector2.DOWN * radius * 0.45
	draw_polyline(PackedVector2Array([p-tip-side,p+tip,p-tip+side]),tint,2.2,true)
	_draw_site_label(p+Vector2(0,radius+18),"出兵",tint)

func _draw_structure(center: Vector2, dimensions: Vector2, kind: String, race: String, team_color: Color, opacity: float = 1.0, level: int = 1) -> void:
	var footprint := Rect2(center - dimensions * 0.5, dimensions)
	draw_rect(footprint, Color(team_color, 0.3 * opacity))
	draw_rect(footprint, Color(team_color, opacity), false, 1)
	var art_radius := minf(dimensions.x, dimensions.y) / 3.0
	var batteries := UnitArt.tower_batteries(game.sim.catalog[kind], level) if kind == "zerg_tower_cluster" and race == "zerg" else Vector2i.ZERO
	UnitArt.structure(self, center, kind, race, art_radius, Color(game._race_color(race), opacity), batteries)


## 满载时用扰动土纹表示已埋地的蟑螂；不额外占用 3D 模型。
func _draw_roach_burrow_marker(p: Vector2, dimensions: Vector2, color: Color, opacity: float) -> void:
	var radius := maxf(2.5, minf(dimensions.x,dimensions.y)*0.48)
	draw_circle(p,radius,Color(0.14,0.08,0.06,0.85*opacity),true,-1.0,true)
	draw_arc(p,radius,0.12,2.25,8,Color(0.85,0.55,0.34,0.9*opacity),1.2,true)
	draw_arc(p,radius,3.05,5.23,8,Color(0.85,0.55,0.34,0.9*opacity),1.2,true)
	draw_line(p+Vector2(-0.56,0.24)*radius,p+Vector2(-0.08,-0.25)*radius,Color(color,opacity),1.0,true)
	draw_line(p+Vector2(-0.08,-0.25)*radius,p+Vector2(0.50,0.14)*radius,Color(color,opacity),1.0,true)

## 保留阵营色孵化进度圈。资源不可用时，沿用圆形卵标记。
func _draw_infestor_eggs(alpha: float) -> void:
	var shared = game.medivac_visual
	var layer: InfestedEggs = shared.eggs if shared != null and shared.ready_model else null
	var items := layer.items if layer else InfestedEggs.project(game, self, alpha)
	for egg in items:
		var p: Vector2 = egg.pos
		var r: float = maxf(2.5, egg.size * .56)
		if not layer or not layer.active():
			draw_circle(p, r, Color("3b2544"), true, -1, true)
			draw_circle(p, r * .74, Color("8eb74a"), true, -1, true)
			draw_circle(p + Vector2(-.24,-.24) * r, r * .24, Color("e7faa5"))
		var tint: Color = game.MINT if egg.team == 0 else game.CORAL
		draw_arc(p, r + 1., -PI/2, -PI/2 + TAU * egg.fraction, 20, tint, 1.25, true)

## 寄生双方用同步脉动的紫色标记。近景且双方都可见时才显示传向受控者的孢子。
func _draw_neural_link(sim, unit: Dictionary, p: Vector2, radius: float, alpha: float, view: Rect2) -> void:
	var phase := fposmod((float(sim.tick) + alpha) / float(sim.rules.tick_rate), 1.0)
	var pulse := 0.5 + 0.5 * sin(phase * TAU)
	var tint := Color(Color("e59dff"), 0.62 + 0.35 * pulse)
	for angle in [0.0, PI]:
		draw_arc(p, radius + pulse, angle - 0.85, angle + 0.85, 10, tint, 1.75, true)
	if not unit.has("neural_target_id") or pixels(1.0) < 22.0:
		return
	var target: Dictionary = sim.by_id.get(unit.neural_target_id, {})
	if target.is_empty() or not game._unit_visible(target) or not view.has_point(target.pos):
		return
	var end := point(_unit_position(target, alpha, sim.tick))
	var side := (end - p).normalized().orthogonal() * minf(pixels(0.38), p.distance_to(end) * 0.17)
	for i in range(5):
		var t := fposmod(phase - float(i) * 0.045, 1.0)
		var mote := p.lerp(end,t) + side * sin(t * TAU)
		draw_circle(mote, 2.4 - 0.35 * i, Color(tint, sin(PI * t) * (1.0 - 0.18 * i)), true, -1, true)

## 棋子和进度条在不同绘制阶段读取同一份架设计时。
func _siege_progress(sim, unit: Dictionary, stats: Dictionary) -> float:
	var state: String = unit.siege_state
	if state == "mobile":return 0.0
	if state == "deployed":return 1.0
	var skills: Dictionary = stats.skills
	var config: Dictionary = skills.defender_zone if skills.has("defender_zone") else skills.deployment
	var duration: float = float(config.deploy_seconds) if state == "deploying" else float(config.pack_seconds)
	var ticks := maxf(1.0, ceilf(duration * float(sim.rules.tick_rate)))
	return clampf(1.0 - float(unit.siege_until_tick - sim.tick) / ticks, 0.0, 1.0)

## 已锁定时朝向交战目标，目标消失后沿行进方向。永远不借朝向泄漏隐藏目标位置。
func _front_heading(unit: Dictionary, pos: Vector2) -> float:
	if unit.kind == FrontArt.BREAKER and unit.get("salvo_side",0) != 0:
		# 齐射未结束时保持本轮方向，目标阵亡也不改朝新目标或行军方向。
		var axis: Vector2 = unit.get("salvo_heading",Vector2.ZERO)
		if not axis.is_zero_approx(): return axis.angle()
	var target_id: int = unit.attack_target_id if unit.attack_phase == "firing" else unit.locked_target_id
	var direction: Vector2 = unit.pos - unit.prev
	if target_id < 0:
		direction = game.sim.base_pos(1 - unit.team) - pos
	elif target_id > 0:
		var target: Dictionary = game.sim.by_id.get(target_id, {})
		if not target.is_empty() and game._unit_visible(target):
			direction = target.pos - pos
	if direction.is_zero_approx():
		return 0.0 if unit.team == 0 else PI
	return direction.angle()

# 投放时优先用机腹下的 3D 乘员。仍走跳板登机的爆破手暂用图标。
func _draw_transport(unit: Dictionary, p: Vector2, size: Vector2, tint: Color, alpha: float) -> void:
	var modelled: bool = game.medivac_visual != null and game.medivac_visual.has_model(int(unit.id))
	var heading := TransportLayer.display_heading(unit,alpha,float(game.sim.rules.tick_rate))
	var kind: String = unit.get("airlift_passenger","")
	var phase: String = unit.get("airlift_phase","")
	var slung: bool = kind==TransportLayer.VEHICLE or TransportLayer.VEHICLE in unit.get("cargo_kinds",[])
	if slung: kind = TransportLayer.VEHICLE
	var passenger_model := modelled and (slung or kind==TransportLayer.TROOPER
			or (phase=="dropping" and kind==DemolisherLayer.KIND))
	if modelled and kind==MedicLayer.KIND and phase in ["boarding","dropping"]:
		passenger_model = game.medivac_visual.transports.entries[unit.id].has_medic_passenger()
	if modelled and phase=="dropping" and kind==FrontArt.FLAK:
		passenger_model = game.medivac_visual.transports.entries[unit.id].releases.has(kind)
	if not kind.is_empty() and not passenger_model:
		var member: Dictionary = game.sim.catalog.get(kind,{})
		if not member.is_empty():
			var config: Dictionary = game.sim.catalog[unit.kind].skills.airlift
			var t := TransportLayer.progress(unit,alpha,float(game.sim.rules.tick_rate))
			var out := t if phase == "dropping" else (1.-t if phase == "boarding" else 0.)
			var ramp := p-heading*pixels(float(config.ramp_distance))
			var anchor := p-heading*pixels(.54)
			if slung:
				anchor = p+Vector2.DOWN*pixels(.82)
				for side in [-.48,.48]:
					var hook: Vector2 = heading*pixels(side)
					draw_line(p+hook,anchor+hook,Color("c1a169"),maxf(1.,pixels(.06)))
			var facing := heading.angle() + (PI if phase == "dropping" and not slung else 0.)
			var diameter := pixels(minf(float(member.size[0]),float(member.size[1])))
			if slung or out > 0.:
				UnitArt.draw_front(self,anchor.lerp(ramp,out),kind,Color(member.color),diameter/3.,facing)
	if not modelled:
		UnitArt.draw_front(self,p,unit.kind,tint,size.x/3.,heading.angle())

# 只插值已经发射的实弹，使用模拟给出的炮口、落点和加速曲线。
func _draw_storm_missiles(shots: Array, now: float) -> void:
	var px := pixels(1.)
	var width := maxf(1.,px*.055)
	for shot in shots:
		var age := now-float(shot.launch_time)
		if age < 0. or now >= float(shot.impact_time): continue
		var progress := age/maxf(.000001,float(shot.impact_time)-float(shot.launch_time))
		if shot.has("flight_distance"):
			progress = Flight.flight_distance(shot.weapon.delivery,age)/float(shot.flight_distance)
		var center: Vector2 = shot.origin.lerp(shot.goal,clampf(progress,0.,1.))
		var travelled: Vector2 = (center-shot.origin)*px
		var direction := travelled.normalized()
		var distance := travelled.length()
		var tip := point(center)
		var base := tip-direction*minf(distance,maxf(1.6,px*.16))
		var trail := tip-direction*minf(distance,maxf(2.6,px*.40))
		var tint: Color = game.MINT if int(shot.team)==0 else game.CORAL
		draw_line(trail,base,Color(tint,.7),width)
		draw_line(base,tip,Color("ff923f"),width+1.)
		draw_circle(tip,width*.68,Color("fff4c6"))

## 爆鼠按发射和命中时间投影到抛物线上，影子标出地面位置，不参与命中判断。
func _draw_living_shell(shot: Dictionary, now: float) -> void:
	if now < shot.launch_time or now >= shot.impact_time:return
	var t := (now - float(shot.launch_time)) / (float(shot.impact_time) - float(shot.launch_time))
	var ground := point(shot.origin.lerp(shot.goal, t))
	var height := pixels(minf(2.0, shot.origin.distance_to(shot.goal) * 0.18) * 4.0 * t * (1.0 - t))
	var radius := maxf(2.0, pixels(0.24))
	var tint: Color = game.MINT if shot.team == 0 else game.CORAL
	draw_circle(ground, radius, Color("15222a", 0.42))
	draw_circle(ground + Vector2.UP * height, radius, tint)

## 淤泥随格子生灭。只从场地状态取色，冲击波清除后当帧就能看见原地表。
func _draw_sludge(cells: Dictionary, view: Rect2) -> void:
	var size := pixels(1.0)
	var origin := point(Vector2.ZERO)
	var visible_area := view.grow(0.5)
	for cell in cells:
		var center := Vector2(cell)+Vector2(0.5,0.5)
		if not visible_area.has_point(center) or game._hidden_team(int(cells[cell])):continue
		var p := origin+center*size
		var tint: Color = game.MINT if cells[cell] == 0 else game.CORAL
		draw_rect(Rect2(p-Vector2.ONE*size*0.5,Vector2.ONE*size),Color("342337b8"))
		if size > 8.0:
			var offset := Vector2.from_angle(float(cell.x*7+cell.y*11))*size*0.17
			draw_circle(p+offset,size*0.29,Color("76466b90"))
			draw_circle(p-offset,size*0.12,Color(tint,0.52))

# 同一行的连续细格合并绘制。保留不同队伍的交界及清理后留下的空洞。
func _draw_sludge_pixels(cells: Dictionary, scale_factor: int, view: Rect2) -> void:
	var size := pixels(1.)/scale_factor
	var origin := point(Vector2.ZERO)
	var top := floori(view.position.y*scale_factor)
	var bottom := ceili(view.end.y*scale_factor)
	for cell in cells:
		if cell.y < top or cell.y >= bottom: continue
		var team: int = cells[cell]
		if cells.get(cell+Vector2i.LEFT) == team or game._hidden_team(team): continue
		var end: Vector2i = cell+Vector2i.RIGHT
		while cells.get(end) == team: end.x += 1
		if end.x < view.position.x*scale_factor or cell.x > view.end.x*scale_factor: continue
		var tint: Color = game.MINT if team == 0 else game.CORAL
		var row := Rect2(origin+Vector2(cell)*size,Vector2(end.x-cell.x,1.)*size)
		draw_rect(row,Color("342337b8").lerp(tint,.14))

# 足底投影留在模拟插值位置。扬尘只由落地后的时间决定，暂停和回放不产生新粒子。
func _capture_ground(p: Vector2, radius: float, u: float) -> void:
	var height := CaptureMotion.lift(u)
	if height>0.:
		draw_set_transform(p,0.,Vector2(1.,.57))
		draw_circle(Vector2.ZERO,radius*(.96-.24*height),Color(.015,.022,.034,.48-.16*height))
		draw_set_transform(Vector2.ZERO,0.,Vector2.ONE)
	var t := (u-1.)/.5
	if t<0. or t>=1.:return
	var fade := 1.-smoothstep(.05,1.,t)
	for i in 9:
		var direction := Vector2.from_angle(TAU*i/9.+.32)
		var reach := (.55+.96*(2.-t)*t)*(.9+.16*sin(i*3.7))
		var point := p+Vector2(direction.x,direction.y*.69)*radius*reach
		point.y -= radius*.26*sin(t*PI)
		draw_circle(point,maxf(1.,radius*(.12+.12*t)),Color(.85,.73,.56,.52*fade))
		draw_line(point-direction*radius*.21*fade,point,Color(.98,.87,.63,.86*fade),1.25,true)

func _draw() -> void:
	if game==null:return
	var sim = game.sim
	var view: Rect2 = game._camera_rect()
	var world_size := Vector2(sim.rules.world_width, sim.rules.world_height)
	var center: Vector2 = sim.economy.center_pos()
	var frontier := bool(sim.rules.get("frontier", false))
	if frontier:
		TideGround.draw(self, view, world_size, sim)
		if not sim.sludge_cells.is_empty():
			_draw_sludge(sim.sludge_cells,view)
		if not sim.sludge.pixels.is_empty():
			_draw_sludge_pixels(sim.sludge.pixels,sim.sludge.SCALE,view)
	else:
		DryBasinGround.draw(self, view, viewport_size(), world_size, game.placing_tower)
		# 原图中央战区40×40、环半径18；实际占领范围仅2.5格。
		var center_color: Color = game.MUTED if sim.economy.center_owner<0 else (game.MINT if sim.economy.center_owner==0 else game.CORAL)
		draw_rect(Rect2(point(center-Vector2(20,20)),Vector2(pixels(40),pixels(40))),Color(center_color,0.035))
		ring(center,float(sim.rules.map_reference.central_circle_radius),Color(center_color,0.18))
		ring(center,float(sim.rules.economy.center_capture_radius),Color(center_color,0.8))
		var cp := point(center)
		var crystal := PackedVector2Array([cp+Vector2(0,-6),cp+Vector2(5,0),cp+Vector2(0,6),cp+Vector2(-5,0)])
		draw_colored_polygon(crystal,center_color)
		if not sim.revealed or sim.wave==0 or pixels(1.0)<10.0:
			var caption := "中央资源井" if sim.economy.center_active(sim.wave) else "第%d波开放" % int(sim.rules.economy.center_unlock_wave)
			_draw_site_label(cp-Vector2(0,pixels(sim.rules.economy.center_capture_radius)+18),caption,center_color)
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
		var color: Color = game.MINT if team==0 else game.CORAL
		if view.grow(float(sim.rules.layout.base_radius)).has_point(base):
			_draw_base(point(base),pixels(float(sim.rules.layout.base_radius)),team,color)
		var spawn_point: Vector2 = sim.layout_pos(team,"spawn")
		if team==0 and sim.wave==0 and not game.placing_tower and pixels(1.0)>=12.0:
			_draw_staging(spawn_point,center,color)
		elif view.grow(1.0).has_point(spawn_point):
			_draw_spawn(point(spawn_point),pixels(0.4),team,color)
	for area in sim.skill_areas:
		var config: Dictionary = area.config
		var tint: Color = game.CORAL if game._hidden_team(int(area.team)) else Color(sim.catalog[area.kind].color)
		var pending: bool = sim.tick<int(area.ready_tick)
		ring(area.pos,float(config.radius),Color(tint,0.4 if pending else 0.9))
		if not pending:draw_circle(point(area.pos),pixels(float(config.radius)),Color(tint,0.12))
		if pending and bool(config.get("projectile",false)):
			if area.kind == "ghost" and game.medivac_visual != null and game.medivac_visual.ghosts.owns_emp_area(area, game):continue
			var caster = sim.by_id.get(int(area.source_id))
			if caster != null and not sim.is_visible_to(0, caster):continue
			if caster == null and int(area.team) != 0 and sim.catalog[area.kind].skills.has("permanent_cloak"):continue
			var progress: float = clampf(float(sim.tick-int(area.born))/maxf(1.0,float(int(area.ready_tick)-int(area.born))),0,1)
			draw_circle(point(area.origin.lerp(area.pos,progress)),maxf(2,pixels(0.35)),tint)
	for unit in sim.units:
		if not game._hidden_team(int(unit.team)) and unit.has("defender_direction") and sim.is_visible_to(0, unit):
			var config: Dictionary = sim.catalog[unit.kind].skills.defender_zone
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
	for beam in sim.active_beams:
		if game.medivac_visual!=null and game.medivac_visual.owns_heal(beam):continue
		if beam.mode == "acid_spray" and game.medivac_visual != null and game.medivac_visual.has_model(beam.source_id):continue
		if beam.mode == "pulsar_beam":continue
		if not sim.beam_endpoint_visible(0, beam.source_id) or not sim.beam_endpoint_visible(0, beam.target_id):continue
		var from: Vector2 = beam.from
		var to: Vector2 = beam.to
		var source = sim.by_id.get(int(beam.source_id))
		var target = sim.by_id.get(int(beam.target_id))
		if source!=null:from=source.pos
		if beam.has("prev_to"):
			var blend := clampf(float(game.accumulator)*float(sim.rules.tick_rate),0,1)
			if beam.has("sweep_path"):
				var path: PackedVector2Array = beam.sweep_path
				var cursor := blend * (path.size()-1)
				var index := mini(floori(cursor),path.size()-2)
				to = path[index].lerp(path[index+1],cursor-index)
			else:
				to = beam.prev_to.lerp(to,blend)
		elif target!=null:to=target.pos
		var tint: Color = game.MINT if int(beam.team)==0 else game.CORAL
		if bool(beam.get("shield_restore",false)):tint=game.SHIELD
		elif bool(beam.healing):tint=Color("85efd9") if int(beam.team)==0 else game.CORAL
		elif beam.mode in ["acid_spray","sludge_jet"] and not game._hidden_team(beam.team):tint=Color(sim.catalog[beam.kind].color)
		draw_line(point(from),point(to),Color(tint,0.25),maxf(3,pixels(0.16)))
		draw_line(point(from),point(to),tint,maxf(1.5,pixels(0.06)))
	var missiles: Array = []
	var living_shells: Array = []
	var flagships: Array = []
	var upper_shells: Array = []
	var lower_shells: Array = []
	for projectile in sim.projectiles:
		if projectile.kind == StarVisual.KIND and not game._hidden_team(int(projectile.team)):
			var source = sim.by_id.get(projectile.source_id)
			if source != null and not game._unit_visible(source,false):continue
			if source == null and projectile.get("cloaked",false) and projectile.team != 0:continue
			if view.grow(2.0).has_point(projectile.pos):
				if projectile.weapon.target_layers.has("air"):upper_shells.append(projectile)
				else:lower_shells.append(projectile)
			continue
		var breaker_missile: bool = projectile.kind == FrontArt.BREAKER and projectile.weapon.id == "storm_missiles"
		var living_shell: bool = projectile.weapon.id == "living_shell"
		if projectile.kind == FrontArt.FLAK or projectile.kind == DemolisherLayer.KIND or breaker_missile or living_shell:
			var source = sim.by_id.get(projectile.source_id)
			if source != null and not game._unit_visible(source,false):continue
			if source == null and projectile.get("cloaked",false) and projectile.team != 0:continue
		if living_shell and not game._hidden_team(int(projectile.team)):
			if view.grow(3.0).has_point(projectile.pos):living_shells.append(projectile)
			continue
		if projectile.kind == DemolisherLayer.KIND and game.medivac_visual != null:
			if game.medivac_visual.demolishers.owns_projectile(projectile):continue
		if projectile.kind == FrontArt.FLAK and game.medivac_visual != null:
			if game.medivac_visual.siege_squads.owns_projectile(projectile):continue
		if breaker_missile:
			# 未公开阵营时仍走通用匿名弹丸，不显示双舱特效。
			if not game._hidden_team(int(projectile.team)):
				if game.medivac_visual != null and game.medivac_visual.breakers.owns_projectile(projectile):continue
				if view.grow(3.).has_point(projectile.pos): missiles.append(projectile)
				continue
		if not view.grow(1.0).has_point(projectile.pos):continue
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
		if game.medivac_visual != null and game.medivac_visual.summons.owns_projectile(projectile):continue
		if projectile.kind == "brood_lord" and game.medivac_visual != null and game.medivac_visual.brood_lords.owns_projectile(projectile):continue
		if projectile.kind == "marauder" and game.medivac_visual != null and not game._hidden_team(int(projectile.team)) and game.medivac_visual.marauders.owns_projectile(projectile):continue
		var tint: Color = game.MINT if int(projectile.team)==0 else game.CORAL
		var launch_offset := Vector2.ZERO
		if projectile.kind == "thor" and game.medivac_visual != null and not game._hidden_team(int(projectile.team)):
			var now := float(sim.tick) / float(sim.rules.tick_rate)
			if game.medivac_visual.thors.owns_javelin(projectile):
				continue
			launch_offset = game.medivac_visual.thors.projectile_offset(projectile, now)
		var p := point(projectile.pos + launch_offset)
		draw_circle(p,maxf(1.5,pixels(0.09)),tint)
		var visible_storm_ball: bool = projectile.kind == "tempest" and not game._hidden_team(int(projectile.team))
		if str(projectile.kind) not in NO_ATTACK_TRACER_KINDS and not visible_storm_ball:
			var tail: Vector2 = (projectile.goal-projectile.origin).normalized()*0.35
			draw_line(point(projectile.pos + launch_offset - tail),p,Color(tint,0.6),1.5)
	for effect in game.effects:
		if effect.type == "cone_attack" or bool(effect.get("projectile",false)):continue
		var color: Color = game.MINT if effect.team==0 else game.CORAL
		var a := point(effect.from)
		var b := point(effect.to)
		if effect.type == "point_defense_intercept":
			if game._hidden_team(int(effect.team)):continue
			var drone: Dictionary = sim.by_id.get(effect.source_id, {})
			if not drone.is_empty() and not sim.is_visible_to(0,drone):continue
			var spark := Color(color, clampf(float(effect.ttl) / 0.16, 0, 1))
			draw_line(a,b,spark,1)
			draw_arc(b,maxf(2,pixels(0.22)),0,TAU,12,spark,1.5)
			continue
		if effect.type=="area_impact":
			if effect.get("kind") == InfectorLayer.KIND and not game._hidden_team(effect.team):color=Color(sim.catalog[effect.kind].color)
			if effect.get("kind")==FrontArt.FLAK and game.medivac_visual != null:
				if game.medivac_visual.siege_squads.owns_impact(effect):continue
			ring(effect.to,float(effect.radius),Color(color,clampf(float(effect.ttl)/0.16,0,1)))
			continue
		if effect.type == "snipe_impact":
			var flash := Color(color, clampf(float(effect.ttl) / 0.16, 0.0, 1.0))
			var radius := maxf(3.0, pixels(0.4))
			draw_arc(b, radius, 0.0, TAU, 16, flash, 1.5)
			draw_circle(b, 1.4, flash)
			continue
		if effect.type=="yamato":
			var fade: float = clampf(float(effect.ttl)/0.5,0,1)
			draw_line(a,b,Color(Color("ffb347"),fade),maxf(2,pixels(0.35)))
			draw_line(a,b,Color(game.INK,fade),1)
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
			if effect.type == "attack" and effect.kind == TransportLayer.KIND and not game._hidden_team(int(effect.team)):
				draw_circle(b,maxf(1.5,pixels(.11)),Color(Color("ffd482"),color.a))
			if effect.type!="attack" or str(effect.get("kind","")) not in NO_ATTACK_TRACER_KINDS:
				draw_line(a,b,color,1.5)
			if float(effect.get("splash",0))>0:
				ring(effect.to,float(effect.splash),Color(color,color.a*0.5))
	var alpha: float = clampf(float(game.accumulator)*float(sim.rules.tick_rate),0,1)
	if not sim.incendiaries.is_empty():
		FirebikeVisual.draw_incendiaries(self, view, alpha, false)
	for corpse in game.rifle_visual.corpses:
		var rifle_body: Array = sim.catalog[corpse.get("kind","rifle")]["size"]
		var rifle_frame_world := maxf(float(rifle_body[0]),float(rifle_body[1])) * RifleVisual.frame_scale(corpse.get("kind","rifle"))
		if view.grow(rifle_frame_world*2.0).has_point(corpse.pos):
			game.rifle_visual.draw_corpse(self,point(corpse.pos),corpse,pixels(rifle_frame_world))
	for unit in sim.units:
		if unit.kind == "locust" and game.medivac_visual != null and game.medivac_visual.fleet_spawn.inside_egg(unit.id):
			continue
		var position: Vector2 = _unit_position(unit, alpha, sim.tick)
		if not sim.is_visible_to(0, unit):continue
		var stats: Dictionary = sim.catalog[unit.kind]
		var body: Array = stats.get("size",[1.0,1.0])
		if unit.kind == "adept" and unit.has("shade_position") and not game._hidden_team(int(unit.team)):
			var shade: Vector2 = unit.shade_previous.lerp(unit.shade_position,alpha)
			if view.grow(float(body[0])).has_point(shade):
				adepts.projection.draw_shade(self, self, unit, maxf(float(body[0]), float(body[1])), alpha, adepts.render_time(sim, alpha))
		if not view.grow(maxf(float(body[0]),float(body[1]))*(RifleVisual.frame_scale(unit.kind) if RifleVisual.supports(unit.kind) else 1.0)).has_point(position):continue
		var p := point(position)
		var dimensions := Vector2(pixels(float(body[0])),pixels(float(body[1])))
		var color: Color = game.MINT if unit.team==0 else game.CORAL
		var hidden: bool = game._hidden_team(int(unit.team))
		var ground := p
		if not hidden and unit.has("tongue_immune_until_tick"):
			var pull := CaptureMotion.progress(unit,sim,alpha)
			if pull>=0. and pull<1.5:
				var native_shadow: bool = unit.kind in [MudbeastLayer.KIND,InfectorLayer.KIND,"widow_mine","herc"]
				if pull>=1. or not native_shadow or game.medivac_visual==null or not game.medivac_visual.has_model(unit.id):
					_capture_ground(ground,maxf(3.,pixels(sim.body_radius(unit))),pull)
				p.y += pixels(CaptureMotion.offset(pull).z)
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
			if not frontier and unit.kind != "ultralisk":
				draw_rect(Rect2(p-dimensions*.5,dimensions),Color(tint,0.14))
			if hidden:draw_rect(Rect2(p-dimensions*.5,dimensions),tint)
			elif frontier:
				var art_size := minf(dimensions.x,dimensions.y)
				var team_radius := pixels(sim.body_radius(unit)) if unit.kind in [RifleVisual.ASSAULT,DemolisherLayer.KIND,MedicLayer.KIND,MudbeastLayer.KIND,BlastratLayer.KIND,TransportLayer.KIND,StarVisual.KIND,FrontArt.FLAK] else art_size*0.54
				draw_arc(ground,team_radius,0,TAU,16,Color(color,0.73),1.0)
				if unit.kind == RifleVisual.ASSAULT:
					var aiming: bool = unit.attack_phase == "firing" or unit.locked_target_id != 0
					var heading := _front_heading(unit,position) if aiming else NAN
					game.rifle_visual.draw_unit(self,p,unit,art_size * RifleVisual.frame_scale(unit.kind),heading)
				elif unit.kind == MudbeastLayer.KIND:
					if game.medivac_visual == null or not game.medivac_visual.has_model(unit.id):
						draw_circle(p,team_radius*.9,tint.darkened(.38))
						var front := Vector2.from_angle(_front_heading(unit,position))
						for side in [-1.,1.]:
							draw_circle(p+(front*.22+front.orthogonal()*side*.36)*team_radius,team_radius*.3,tint)
				elif unit.has("sludge_exposed_until_tick"):
					# 正式动作接入前用现有战术棋子，按背刺判定的宽高显示。
					draw_set_transform(p, 0.0, Vector2(dimensions.x / dimensions.y, 1.0))
					UnitArt.draw(self, Vector2.ZERO, unit.kind, tint, dimensions.y * 0.5, stats.symbol)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				elif stats.tags.has("assimilator"):
					if game.medivac_visual == null or not game.medivac_visual.has_model(unit.id):
						UnitArt.draw(self,p,unit.kind,tint,team_radius,stats.symbol)
				elif unit.kind in [DemolisherLayer.KIND,MedicLayer.KIND]:
					if game.medivac_visual == null or not game.medivac_visual.has_model(unit.id):
						UnitArt.draw_front(self,p,unit.kind,tint,art_size/3.,_front_heading(unit,position))
				elif unit.kind == FrontArt.BREAKER:
					if game.medivac_visual == null or not game.medivac_visual.breakers.has_model(unit.id):
						FrontArt.draw(self,p,unit.kind,tint,art_size/3.,_front_heading(unit,position),int(unit.get("salvo_side",0)))
				elif unit.kind == FrontArt.FLAK:
					if game.medivac_visual == null or not game.medivac_visual.siege_squads.has_model(unit.id):
						var aim := _front_heading(unit,position)
						var facing := aim if unit.siege_state == "mobile" else (0.0 if unit.team == 0 else PI)
						var spread := _siege_progress(sim,unit,stats)
						if unit.siege_state == "packing":spread = 1.0 - spread
						FrontArt.draw_flak(self,p,tint,art_size/3.0,facing,aim,spread)
				elif unit.kind == TransportLayer.KIND:
					_draw_transport(unit,p,dimensions,tint,alpha)
				elif unit.kind == StarVisual.KIND:
					flagships.append(unit)
				elif unit.kind == FirebikeVisual.KIND:
					FirebikeVisual.draw_unit(self,unit,p,dimensions.x,tint.a,p==ground)
				else:
					UnitArt.draw_front(self,p,unit.kind,tint,art_size/3.0,_front_heading(unit,position))
			elif unit.kind == "ultralisk":
				# 巨镰可以伸出碰撞圈。脚下只画实际占位，不给模型外沿再加边框。
				var radius := pixels(sim.body_radius(unit))
				draw_arc(ground, radius, 0, TAU, 32, Color(color, 0.8), 1)
				if game.medivac_visual == null or not game.medivac_visual.heavy_ground.has_model(unit.id):
					_draw_ultralisk_fallback(unit, p, radius, tint)
			elif unit.kind == "hellbat" and game.hellion_visual.has_model(int(unit.id)):
				draw_arc(ground, maxf(dimensions.x, dimensions.y) * 0.55, 0, TAU, 16, Color(color, 0.8), 1)
			elif RifleVisual.supports(unit.kind):
				draw_arc(ground,maxf(dimensions.x,dimensions.y)*0.55,0,TAU,16,Color(color,0.8),1)
				game.rifle_visual.draw_unit(self,p,unit,maxf(dimensions.x,dimensions.y) * RifleVisual.frame_scale(unit.kind))
			elif unit.kind == "mortar":
				var diameter := maxf(dimensions.x, dimensions.y)
				draw_arc(ground, diameter * 0.55, 0, TAU, 20, Color(color, 0.8), 1)
				if not tanks.has_model(unit.id):
					tanks.draw_fallback(self, p, diameter, unit, game, alpha)
			elif game.medivac_visual != null and game.medivac_visual.has_model(int(unit.id)):
				# Shared 3D layer is composited below, before all tactical overlays.
				draw_arc(ground,maxf(dimensions.x,dimensions.y)*0.55,0,TAU,20,Color(color,0.8),1)
			elif unit.kind in ["adept", "tempest"]:
				var fleet := adepts if unit.kind == "adept" else tempests
				var diameter := maxf(dimensions.x, dimensions.y)
				draw_arc(ground, diameter * 0.55, 0, TAU, 16, Color(color, 0.8), 1)
				fleet.draw_fallback(self, p, diameter, unit, game, alpha)
			elif unit.kind == "ghost" and game.medivac_visual != null:
				var diameter := maxf(dimensions.x, dimensions.y)
				draw_arc(ground, diameter * 0.55, 0, TAU, 20, Color(color, 0.8), 1)
				game.medivac_visual.ghosts.draw_fallback(self, p, diameter, unit, game, alpha)
			elif unit.kind in ["cyclone", "banshee"]:
				var diameter := maxf(dimensions.x, dimensions.y)
				draw_arc(ground, diameter*0.55, 0, TAU, 20, Color(color,0.8), 1)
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
				draw_arc(ground, diameter * 0.55, 0, TAU, 20, Color(color, 0.8), 1)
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

	# 弹丸覆盖地面棋子，出舱的第一小段不会被车体挡住。
	if not missiles.is_empty():
		# 每发在本步末端出舱。按当前步加帧内余量采样，近身飞弹可在下步命中前显示。
		_draw_storm_missiles(missiles,(float(sim.tick)+alpha)/float(sim.rules.tick_rate))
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
		for effect in game.effects:
			if effect.type == "cone_attack" and effect.kind == "hellbat_mech" and not game._hidden_team(int(effect.team)) and view.grow(float(effect.length)).has_point(effect.from):
				game.medivac_visual.hellbat_mechs.draw_fallback_flame(self, self, effect)
	if not sim.incendiaries.is_empty():
		FirebikeVisual.draw_incendiaries(self, view, alpha, true)
	if frontier:
		var now := (float(sim.tick) - 1.0 + alpha) / float(sim.rules.tick_rate)
		for shot in living_shells:
			_draw_living_shell(shot, now)
		# 腹部炮弹先于舰体绘制，让舰身遮住出膛的一小段；背部炮口闪光始终在上层。
		StarVisual.draw_shells(self,lower_shells,now)
		for ship in flagships:
			StarVisual.draw_ship(self,ship,alpha,now)
		StarVisual.draw_shells(self,upper_shells,now)
		if not sim.gamma_waves.is_empty() or not sim.gamma_blasts.is_empty():
			StarVisual.draw_gamma(self,view,alpha,now)
	_draw_oracle_beams(sim, alpha)
	_draw_infestor_eggs(alpha)
	# 雷兽与恶蝠共用命中几何，不共用喷火画法。
	for effect in game.effects:
		if effect.type != "cone_attack" or effect.kind != "ultralisk" or game._hidden_team(int(effect.team)) or not view.grow(float(effect.length)).has_point(effect.from):
			continue
		var origin := point(effect.from)
		var heading := point(effect.to) - origin
		var half_angle := deg_to_rad(float(effect.angle_degrees) * 0.5)
		var sweep := PackedVector2Array([origin])
		for i in range(13):
			sweep.append(origin + heading.rotated(lerpf(-half_angle, half_angle, float(i) / 12.0)))
		draw_colored_polygon(sweep, Color("e7ccaf", 0.22 * clampf(float(effect.ttl) / 0.16, 0.0, 1.0)))
	# Overlay pass after the transparent aircraft layer; no bars/status information hidden by models.
	var medivac_rows := {}
	for unit in sim.units:
		if not sim.is_visible_to(0, unit):continue
		if unit.kind == "locust" and game.medivac_visual != null and game.medivac_visual.fleet_spawn.inside_egg(unit.id):
			continue
		var position: Vector2 = _unit_position(unit, alpha, sim.tick)
		var stats: Dictionary = sim.catalog[unit.kind]
		var body: Array = stats.get("size",[1.0,1.0])
		if not view.grow(maxf(float(body[0]),float(body[1]))*(RifleVisual.frame_scale(unit.kind) if RifleVisual.supports(unit.kind) else 1.0)).has_point(position):continue
		var p := point(position)
		var dimensions := Vector2(pixels(float(body[0])),pixels(float(body[1])))
		var color: Color = game.MINT if unit.team==0 else game.CORAL
		var hidden: bool = game._hidden_team(int(unit.team))

		if pixels(1.0)<12.0:continue
		if hidden:
			label(p+Vector2(-3,4),"?",color)
			continue
		if unit.kind == BlastratLayer.KIND and game.medivac_visual != null:
			var rat: Dictionary = game.medivac_visual.blastrats.entries.get(unit.id,{})
			if not rat.is_empty():p.y -= pixels(rat.lift)
		if unit.has("tongue_immune_until_tick"):
			p.y += pixels(CaptureMotion.offset(CaptureMotion.progress(unit,sim,alpha)).z)
		if unit.get("watch_state","") == "deployed":
			draw_arc(p,maxf(4,dimensions.x*0.65),0,TAU,24,Color(color,0.7),1)
		if sim.tick < int(unit.get("interference_until_tick",0)):
			var half := maxf(4,dimensions.x*0.46)
			draw_rect(Rect2(p-Vector2(half,half),Vector2(half,half)*2),Color("a7c9ff"),false,1.5)
		if sim.tick < int(unit.get("stun_until_tick",0)) and sim.tick < int(unit.get("tongue_immune_until_tick",0)):
			# 落点后仍在眩晕，星芒随目标转动；免疫期本身不显示眩晕。
			var spin := (float(sim.tick)-1.+alpha)*TAU/float(sim.rules.tick_rate)
			var orbit := maxf(6.,dimensions.x*.42)
			for i in 3:
				var angle := spin+TAU*i/3.
				var star := p+Vector2(cos(angle),.34*sin(angle)-.48)*orbit
				var ray := clampf(orbit*.21,1.8,4.)*(1.+.2*sin(angle))
				draw_circle(star,ray*.72,Color("7e5125"))
				draw_line(star-Vector2.RIGHT*ray,star+Vector2.RIGHT*ray,Color("ffdb69"),1.5,true)
				draw_line(star-Vector2.UP*ray,star+Vector2.UP*ray,Color("fff1a3"),1.5,true)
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
			_draw_neural_link(sim, unit, p, dimensions.x * 0.57, alpha, view)
		if sim.tick < int(unit.get("fungal_until_tick", 0)):
			var root_radius := dimensions.x * 0.51
			draw_arc(p, root_radius, 0.38, PI - 0.38, 12, Color("acda43"), 1.7, true)
			for angle in [0.58, PI / 2, PI - 0.58]:
				draw_circle(p + Vector2.from_angle(angle) * root_radius, maxf(1.6, root_radius * 0.16), Color("d5fa64"))
		elif sim.tick<int(unit.get("root_until_tick",0)):
			draw_line(p-Vector2(dimensions.x*.5,0),p+Vector2(dimensions.x*.5,0),Color("9cba51"),2)
		if stats.get("skills",{}).has("aura") and sim.tick<int(unit.get("aura_until_tick",0)):
			ring(position,float(stats.skills.aura.radius),Color(game.SHIELD,0.25))
		if stats.get("skills",{}).has("yamato"):
			var charge: float = Yamato.charge(sim,unit)
			if charge>=0:
				draw_arc(p,maxf(4,dimensions.x*.6),-PI*.5,-PI*.5+TAU*charge,24,Color("ffb347"),2)
				var locked = sim.by_id.get(int(unit.yamato_target))
				if locked!=null:draw_line(p,point(locked.pos),Color(Color("ffb347"),0.35),1)
		var clearance := dimensions.y * 0.5
		if unit.kind == RifleVisual.ASSAULT:
			# 脚底锚点到头盔约占整帧的三分之一。
			clearance = dimensions.y * RifleVisual.ASSAULT_FRAME_SCALE / 3.0
		elif unit.kind in [DemolisherLayer.KIND,MedicLayer.KIND] and game.medivac_visual != null and game.medivac_visual.has_model(unit.id):
			clearance = dimensions.x * .84
		elif unit.kind == FrontArt.FLAK and game.medivac_visual != null and game.medivac_visual.siege_squads.has_model(unit.id):
			clearance = dimensions.x * .84
		elif unit.kind == FrontArt.BREAKER and game.medivac_visual != null and game.medivac_visual.breakers.has_model(unit.id):
			clearance = dimensions.x * .74
		elif unit.kind == StarVisual.KIND:
			clearance = dimensions.x * (0.33 + 0.2 * absf(sin(unit.battery_heading)))
		elif unit.kind == TransportLayer.KIND:
			clearance = dimensions.x * .78
		elif game.medivac_visual != null and unit.kind in ["viking", "viking_assault"]:
			var fleet = game.medivac_visual.vikings if unit.kind == "viking" else game.medivac_visual.assault_vikings
			if fleet.has_model(unit.id):
				var flight: float = fleet.entries[unit.id].actor.flight_progress
				# The upper wing is fully extended before the aircraft finishes rising.
				clearance = maxf(dimensions.x, dimensions.y) * lerpf(0.72, 1.16, smoothstep(0.0, 0.85, flight))
		elif unit.kind == "ultralisk" and game.medivac_visual != null:
			clearance = pixels(game.medivac_visual.heavy_ground.Ultra.DISPLAY_LENGTH * .5)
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
		if unit.has("brood_ammo"):
			var ammo := "%d/%d" % [unit.brood_ammo, stats.skills.brood_ammo.capacity]
			label(bar_origin + Vector2.UP * 9, ammo, Color("ffd482"), 11)
			if not unit.conversion_queue.is_empty():
				label(bar_origin + Vector2(dimensions.x - 18,-9), "转%d" % unit.conversion_queue.size(), Color("bcfa65"), 11)
		elif unit.get("carrying_corpse", false):
			label(bar_origin + Vector2.UP * 9, "载尸", Color("bcfa65"), 11)
		elif unit.has("expires_tick") and stats.tags.has("converted"):
			var remaining := ceili(float(unit.expires_tick - sim.tick) / float(sim.rules.tick_rate))
			if remaining <= 5:
				label(bar_origin + Vector2.UP * 9, "%ds" % remaining, Color("ff9276"), 11)
		if unit.has("dots") and not unit.dots.is_empty():
			var acid := Status.acid_stacks(unit, 1 - int(unit.team))
			if acid > 0:
				label(bar_origin + Vector2(dimensions.x + 2, 0), str(acid), Color("bcfa65"), 11)
		if unit.kind == TransportLayer.KIND and unit.get("cargo_used",0) > 0:
			var capacity := int(stats.skills.airlift.capacity)
			var segment := dimensions.x / capacity
			for slot in capacity:
				var fill := Color("ffd482") if slot < unit.cargo_used else Color("263245")
				draw_rect(Rect2(bar_origin+Vector2(slot*segment,-9),Vector2(segment-1.,3.)),fill)
		var pain_relief: bool = sim.tick < int(unit.get("painkiller_until_tick",0))
		if pain_relief or unit.get("injured", false):
			var marker := bar_origin + Vector2(-5,-4)
			var cross := Color("a7ffda") if pain_relief else Color("ff9276")
			draw_circle(marker,4.5,Color("0f5548") if pain_relief else Color("511d22"))
			draw_line(marker+Vector2(-3,0),marker+Vector2(3,0),cross,2)
			draw_line(marker+Vector2(0,-3),marker+Vector2(0,3),cross,2)
		if float(stats.get("shield",0))>0:
			bar(bar_origin + Vector2.UP * 9, dimensions.x, float(unit.shield) / float(stats.shield), game.SHIELD)
		if float(stats.get("energy",0))>0:
			var energy_y: float = -13.0 if float(stats.shield)>0 else -9.0
			bar(bar_origin + Vector2(0, energy_y), dimensions.x, float(unit.energy) / float(stats.energy), Color("ad86ef"))
		if sim.tick<int(unit.get("stim_until_tick",0)):
			draw_rect(Rect2(p-dimensions*.5,dimensions),Color("ffbe65"),false,1.5)
		if sim.tick<int(unit.get("slow_until_tick",0)):
			draw_line(p+Vector2(-dimensions.x*.5,dimensions.y*.5+2),p+Vector2(dimensions.x*.5,dimensions.y*.5+2),Color("77cfff"),2)
		var siege_state: String = unit.get("siege_state","mobile")
		if siege_state=="deploying" or siege_state=="packing":
			bar(p+Vector2(-dimensions.x*.5,dimensions.y*.5+5),dimensions.x,_siege_progress(sim,unit,stats),Color("f5b66e"))
		elif siege_state=="deployed":
			draw_rect(Rect2(p-dimensions*.5-Vector2.ONE,dimensions+Vector2.ONE*2),color,false,1)
		if unit.has("weapon_index") and pixels(1.0)>=24.0:
			var config: Dictionary = stats.skills.weapon_switch
			label(p+Vector2(-15,dimensions.y*.5+16),str(config.weapons[int(unit.weapon_index)].label),color,10)

	_draw_tower_placement()

## 飞机与靶点按战场插值定位。看不见发射者时只在可见受击处绘制电光。
func _draw_oracle_beams(sim, alpha: float) -> void:
	for beam in sim.active_beams:
		if beam.mode != "pulsar_beam" or not sim.beam_endpoint_visible(0, beam.target_id):continue
		var target = sim.by_id.get(beam.target_id)
		var hit := point(target.prev.lerp(target.pos, alpha) if target != null else beam.to)
		var tint: Color = game.MINT if beam.team == 0 else game.CORAL
		if sim.beam_endpoint_visible(0, beam.source_id):
			var source = sim.by_id[beam.source_id]
			var origin := point(source.prev.lerp(source.pos, alpha))
			draw_line(origin, hit, Color(tint, 0.35), maxf(3.0, pixels(0.18)), true)
			draw_line(origin, hit, tint.lightened(0.42), maxf(1.2, pixels(0.065)), true)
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
