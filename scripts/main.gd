# 中文导读：游戏入口，负责界面、输入、本地对局调度和存档。战斗规则在 battle_sim.gd。
# Control 是 2D 界面节点。_ready / _process / _draw 等以下划线开头的回调由 Godot 自动调用。
# 初学时先找到 handle_action（按钮做什么）和 _draw_editor（配兵界面长什么样）。
# 当前 UI 是代码直接绘制的，编辑器里不会出现每张卡片的独立 Button 节点。
# 将来升级 3D 时可替换战场表现，继续使用 sim 计算出的状态和事件。
extends Control
const HellionLayer = preload("res://scripts/visuals/hellion_layer.gd")
var hellion_visual = HellionLayer.new()
const RecruitPortrait = preload("res://scripts/recruit_portrait.gd")
const UnitSummary = preload("res://scripts/unit_summary.gd")
const UnitArt = preload("res://scripts/unit_art.gd")
const TowerButtonIcon = preload("res://scripts/visuals/tower_button_icon.gd")
const Medivac3D = preload("res://scripts/visuals/medivac_3d.gd")
const MINIMAP_GROUND = preload("res://assets/maps/dry_basin/overview.webp")
const BattleView = preload("res://scripts/battle_view.gd")
const CameraRegion = preload("res://scripts/camera_region.gd")
var _region := CameraRegion.new()
const DesktopCamera = preload("res://scripts/input/desktop/camera_input.gd")
const MobileInput = preload("res://scripts/input/mobile/formation_input.gd")
var desktop_camera=DesktopCamera.new()
var mobile_input=MobileInput.new()
const FormationPanel = preload("res://scripts/formation_panel.gd")
const FormationLayout = preload("res://scripts/formation_layout.gd")
var formation_panel = FormationPanel.new()
# preload 在脚本加载时引入其他脚本；Sim.new() 会创建独立的战斗实例。
const Sim = preload("res://scripts/battle_sim.gd")
const RifleVisual = preload("res://scripts/rifle_visual.gd")
var rifle_visual = RifleVisual.new()
const AI = preload("res://scripts/commander_ai.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Yamato = preload("res://scripts/skills/yamato.gd")
# 界面颜色常量。修改这里可以调整主题；不会改变兵种伤害或阵营规则。
const INK := Color("e4edf8")
const MUTED := Color("8e9fb5")
const MINT := Color("70e2b4")
const CORAL := Color("ff927f")
const PANEL := Color("101e30")
const SHIELD := Color("6fb6ff")
const FONT = preload("res://assets/NotoSansSC.ttf")
var sim = Sim.new()
var saved_formation_preset: Array = []
var ai = AI.new()
# selected 是当前选中的兵种 ID，也可能是 erase（删除）或 move（移动）工具。
var selected := "rifle"
const UNITS_PER_PAGE := 6
var unit_page := 0
# 移动模式第一次点击的来源格；-1 表示还没选来源。
var move_source := -1
var started := false
var paused := false
var backgrounded := false
var help_open := false
var economy_open := false
var placing_tower := false
var tower_preview := Vector2.ZERO
var tower_preview_visible := false
var tower_dialog_press := ""
var tower_notice := ""
var tower_notice_until := 0.0
# 累计还没有交给模拟器处理的真实时间，单位为秒。
var accumulator := 0.0
# 每次重绘重新生成的按钮点击区域。effects 保存短暂视觉特效，ttl 表示剩余显示秒数。
var buttons: Array = []
var effects: Array = []
var messages: Array = ["先选兵种，再点格子。绿色部队属于你。"]
var volume := 0.4
var speaker := AudioStreamPlayer.new()
var journal_error := false
var elapsed_ui := 0.0
# 取消已出场单位不退款，需要二次确认；确认前把目标阵容暂存在这里。pending_message 为空表示没有待确认操作。
var pending_formation: Array = []
var pending_message := ""
# 开局设置弹窗：每局开始前选择，双方使用同一份设置；字段与选项来自 rules.setup_options。
var setup_open := true
var match_settings: Dictionary = {}
# 玩家选了“自定义”的字段；自定义时显示 −/+ 步进。
var custom_fields: Dictionary = {}
# 开局弹窗的种族选择：[我方, 电脑]，可为 random；建局时把 random 换成具体种族再交给模拟器并写入战报。
var race_choices: Array = ["terran", "random"]
var race_rng := RandomNumberGenerator.new()
# races.json 的种族表（名称、主题色），只用于界面显示。
var race_info: Dictionary = Catalog.races()

## 节点进入场景后初始化：接管点击、准备音效、读取设置、建立对局、开启每帧更新。
var medivac_visual
var battle_viewport: SubViewport
var camera_zoom := 1.0
var camera_center := Vector2.ZERO
const DESIGN_SIZE := Vector2(1440,900)
const CLOSE_PIXELS_PER_CELL := 24.0
const MAX_PIXELS_PER_CELL := 48.0
var battle_expanded := false
var camera_follow := false
var combat_focus := Vector2.ZERO
var combat_focus_tick := -1000
var battle_dragging := false
var minimap_dragging := false
const TOWER_TAP_SLOP := 12.0 # 设计像素
const TOWER_TAP_MAX_MSEC := 450
var tower_press_started := -1
var tower_press_origin := Vector2.ZERO
# 布局/弹窗刚改变时，等下一次绘制重新生成按钮后再接收指针操作。
var interaction_ready := false

func _battle_rect() -> Rect2:
	return Rect2(70,157,1300,640 if battle_expanded else 352)

func _ui_scale() -> float:
	return minf(size.x/DESIGN_SIZE.x,size.y/DESIGN_SIZE.y)

func _ui_origin() -> Vector2:
	return (size-DESIGN_SIZE*_ui_scale())*0.5

func _design_point(point: Vector2) -> Vector2:
	return (point-_ui_origin())/maxf(_ui_scale(),0.001)

func _reset_pointer(preserve_touch: bool = false) -> void:
	tower_dialog_press=""
	desktop_camera.cancel()
	if not preserve_touch:mobile_input.cancel()
	battle_dragging=false
	minimap_dragging=false
	tower_press_started=-1
	formation_panel.cancel_drag()

func _invalidate_interaction() -> void:
	interaction_ready=false
	buttons.clear()
	_reset_pointer()

func _set_battle_expanded(expanded: bool) -> void:
	if battle_expanded==expanded:return
	var was_overview := is_equal_approx(camera_zoom,1.0)
	var scale := _camera_scale()
	camera_center=_camera_rect().get_center()
	battle_expanded=expanded
	if battle_viewport!=null:battle_viewport.size=Vector2i(_battle_rect().size)
	camera_zoom=1.0 if was_overview else maxf(1.0,scale/_camera_fit_scale())
	_invalidate_interaction()

func _ready() -> void:
	formation_panel.game=self
	medivac_visual=Medivac3D.new()
	medivac_visual.game=self
	add_child(medivac_visual)
	hellion_visual.initialize(medivac_visual)
	battle_viewport=SubViewport.new()
	battle_viewport.size=Vector2i(_battle_rect().size)
	battle_viewport.disable_3d=true
	battle_viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	add_child(battle_viewport)
	var renderer=BattleView.new()
	renderer.game=self
	battle_viewport.add_child(renderer)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(speaker)
	race_rng.randomize()
	_make_sound()
	_load_settings()
	_new_match()
	setup_open = true
	set_process(true)

## 用衰减正弦波生成短提示音，避免依赖外部音频文件。
## 每个采样点写成 16 位小端字节；这段不影响游戏规则，可最后再研究。
func _make_sound() -> void:
	var data := PackedByteArray()
	for i in range(3200):
		var value := int(sin(float(i) * TAU * 660.0 / 22050.0) * 9000.0 * (1.0 - float(i) / 3200.0))
		data.append(value & 255)
		data.append((value >> 8) & 255)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	stream.data = data
	speaker.stream = stream

## 新建模拟器与 AI，双方兵营为空；不恢复预设、不提前替电脑买兵。
## 重置开始、暂停和特效状态。进入游戏后仍要点击“开始准备”才会计时。
func _new_match() -> void:
	var overrides: Dictionary = match_settings.duplicate()
	overrides["races"] = [_resolve_race(race_choices[0]), _resolve_race(race_choices[1])]
	sim = Sim.new(42, overrides)
	if medivac_visual!=null:medivac_visual.reset()
	formation_panel.reset()
	hellion_visual.reset()
	_set_battle_expanded(true)
	_set_camera_scale(CLOSE_PIXELS_PER_CELL)
	camera_follow=false
	combat_focus_tick=-1000
	economy_open=false
	placing_tower=false
	tower_preview_visible=false
	tower_notice=""
	camera_center=sim.layout_pos(0,"spawn")
	ai = AI.new(42, sim.races[1])
	var config := ConfigFile.new()
	saved_formation_preset=[]
	if config.load("user://settings.cfg")==OK:
		saved_formation_preset=_read_formation_preset(config)
		if sim.races[0]=="protoss":
			var adept_tactic: String = str(config.get_value("player","adept_tactic",Sim.DEFAULT_ADEPT_TACTIC))
			var old_tactics = config.get_value("player","unit_tactics_protoss",{})
			if old_tactics is Dictionary:
				adept_tactic = str(old_tactics.get("adept",adept_tactic))
			sim.set_adept_tactic(0,adept_tactic)
	if not sim.catalog.has(selected) or sim.kind_error(0, selected) != "":
		selected = _shop_kinds()[0]
	started = false
	paused = false
	accumulator = 0.0
	effects.clear()
	rifle_visual.reset()
	messages = ["兵营永久保留；每3秒收入，中央资源井第10波开放。"]
	pending_formation = []
	move_source = -1
	journal_error = false
	_invalidate_interaction()
	queue_redraw()

## random 在建局时随机成具体种族；结果写入战报，重放时不再随机。
func _resolve_race(choice: String) -> String:
	if Catalog.RACES.has(choice):
		return choice
	return Catalog.RACES[race_rng.randi_range(0, Catalog.RACES.size() - 1)]

func _race_name(race: String) -> String:
	return str(race_info[race].name) if race_info.has(race) else "随机"

## 从 user://settings.cfg 读取音量；user:// 是玩家数据目录，不是源码目录。
func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load("user://settings.cfg") == OK:
		volume = clampf(float(config.get_value("audio","volume",0.4)), 0.0, 1.0)
	speaker.volume_db = linear_to_db(maxf(volume, 0.001))
	match_settings = _recommended_settings()
	custom_fields.clear()
	var options: Dictionary = Catalog.rules().setup_options
	for field in options:
		var value = config.get_value("match", field, match_settings[field]) if int(config.get_value("match","economy_schema",0))==1 else match_settings[field]
		if (value is int or value is float) and value >= options[field].min and value <= options[field].max:
			match_settings[field] = int(value)
			if not options[field].choices.has(int(value)):
				custom_fields[field] = true
	race_choices = Catalog.rules().race_setup.recommended.duplicate()
	for index in range(2):
		var choice = config.get_value("match", "race_%d" % index, race_choices[index])
		if choice is String and (Catalog.RACES.has(choice) or choice == "random"):
			race_choices[index] = choice

## 每个设置字段的推荐值。
func _recommended_settings() -> Dictionary:
	var result: Dictionary = {}
	var options: Dictionary = Catalog.rules().setup_options
	for field in options:
		result[field] = int(options[field].recommended)
	return result

## 改名保留格位与单兵坐标。已停用的地面医疗兵沿用旧版移除策略。
func _migrate_saved_formation(formation: Array) -> Array:
	var migrated: Array = formation.duplicate(true)
	for slot in migrated:
		if slot is Dictionary and slot.get("kind") is String:
			slot.kind = Catalog.saved_unit_kind(slot.kind)
			# 旧预设中独立购买的进化单位占一格。恢复为原购买组，首只进化，其余成员沿用补位规则。
			if sim.evolution_sources.has(slot.kind) and not slot.has("member_kinds"):
				var target: String = slot.kind
				slot.kind = sim.evolution_sources[target]
				slot.member_kinds = []
				slot.member_kinds.resize(int(sim.catalog[slot.kind].spawn_count))
				slot.member_kinds.fill(slot.kind)
				slot.member_kinds[0] = target
	if str(sim.races[0])!="terran" or not sim.catalog.has("medic") or bool(sim.catalog.medic.get("available",true)):
		return migrated
	return migrated.filter(func(slot):return not (slot is Dictionary and slot.get("kind","")=="medic"))

## 按种族读取显式预设；兼容旧版按种族及单独一份的阵容文件，不在此改写。
func _read_formation_preset(config: ConfigFile) -> Array:
	var race: String=str(sim.races[0])
	var saved = config.get_value("player","manual_formation_"+race,config.get_value("player","formation_"+race,config.get_value("player","formation",[])))
	return saved.duplicate(true) if saved is Array else []

## 本地阵容允许按旧组数恢复已放置的成员，新成员由排布器补位。
const PREVIOUS_PACK_COUNTS := {"rifle":4,"zergling":1,"roach":1,"hydralisk":1,"hellbat":1,"stalker":1,"vanguard":1}

func _preset_placements(formation: Array, target) -> Dictionary:
	var saved_by_cell: Dictionary = {}
	for slot in formation:
		if not slot is Dictionary or not slot.has("member_positions"):continue
		if not slot.member_positions is Array:return {"error":"排布数据无效"}
		var kind := str(slot.get("kind",""))
		if not target.catalog.has(kind):return {"error":"排布兵种无效"}
		var count := maxi(1,int(target.catalog[kind].get("spawn_count",1)))
		var saved: Array = slot.member_positions
		if saved.size()!=count and saved.size()!=int(PREVIOUS_PACK_COUNTS.get(kind,-1)):
			return {"error":"排布人数已改变"}
		for point in saved:
			if not FormationLayout.valid_position(point):return {"error":"排布位置无效"}
		saved_by_cell[int(slot.cell)]=saved
	if saved_by_cell.is_empty():return {"placements":[],"error":""}
	var retained: Array = []
	var generated: Array = []
	var members: Array = target.deployment_members(0)
	for unit in members:
		if not saved_by_cell.has(unit.cell):continue
		var saved: Array = saved_by_cell[unit.cell]
		if int(unit.member)<saved.size():
			retained.append({"cell":unit.cell,"member":unit.member,"position":saved[unit.member]})
		else:
			generated.append(unit)
	return FormationLayout.added_preset_members(members,retained,generated,target.deployment_bounds())

func _restore_deployment(formation: Array, target = null) -> String:
	if target==null:target=sim
	var plan: Dictionary = _preset_placements(formation,target)
	if not str(plan.error).is_empty():return str(plan.error)
	return target.restore_deployment(0,plan.placements) if not plan.placements.is_empty() else ""

func _can_load_formation_preset() -> bool:
	return not started and not sim.finished and sim.tick==0 and sim.wave==0 and sim.formations[0].is_empty() and not saved_formation_preset.is_empty()

## 仅显式操作允许载入。先用同一套已结算钱包和规则做无副作用验证，不把未验证的阵容买进本局。
func _load_formation_preset() -> String:
	if not _can_load_formation_preset():return "只能在开始准备前、兵营为空时载入阵容。"
	var preset: Array=_migrate_saved_formation(saved_formation_preset)
	if preset.is_empty():return "已存阵容没有可用兵种。"
	var probe_rules: Dictionary = sim.rules.duplicate(true)
	probe_rules["structures"]=false
	var probe = Sim.new(42,probe_rules)
	probe.minerals[0]=sim.minerals[0]
	probe.economy.gas[0]=sim.economy.gas[0]
	probe.economy.cores[0]=sim.economy.cores[0]
	# Preflight and live commit use the same current catalog and exact resolved points.
	probe.catalog=sim.catalog.duplicate(true)
	var error: String=probe.submit_formation(0,preset)
	if not error.is_empty():return error
	var plan: Dictionary = _preset_placements(preset,probe)
	if not str(plan.error).is_empty():return str(plan.error)
	if not plan.placements.is_empty():
		error=probe.restore_deployment(0,plan.placements)
		if not error.is_empty():return error
	error=sim.submit_formation(0,preset)
	if not error.is_empty():return error
	return sim.restore_deployment(0,plan.placements) if not plan.placements.is_empty() else ""

## 新预设只由显式按钮写入，不覆盖旧版的阵容键。
func _save_formation_preset() -> String:
	if sim.finished or sim.formations[0].is_empty():return "没有可保存的部队。"
	var config := ConfigFile.new()
	var load_error := config.load("user://settings.cfg")
	if load_error!=OK and load_error!=ERR_FILE_NOT_FOUND:return "读取设置失败，未改动已存阵容。"
	var preset: Array=[]
	for slot in sim.formations[0]:
		var entry: Dictionary={"kind":slot.kind,"cell":slot.cell}
		if slot.has("member_kinds"):entry.member_kinds=slot.member_kinds.duplicate()
		if slot.has("member_positions"):entry.member_positions=slot.member_positions.duplicate(true)
		preset.append(entry)
	config.set_value("player","manual_formation_"+str(sim.races[0]),preset)
	if config.save("user://settings.cfg")!=OK:return "阵容保存失败。"
	saved_formation_preset=preset
	return ""

## 音量与开局设置保存不写入或抹掉任何阵容预设。
func _save_settings() -> void:
	var config := ConfigFile.new()
	var load_error := config.load("user://settings.cfg")
	if load_error!=OK and load_error!=ERR_FILE_NOT_FOUND:
		_note("读取设置失败，未覆盖设置文件。")
		return
	config.set_value("audio","volume",volume)
	if sim.races[0]=="protoss":
		config.set_value("player","adept_tactic",sim.adept_tactics[0])
	var old_tactics_key := "unit_tactics_"+str(sim.races[0])
	if config.has_section_key("player",old_tactics_key):
		config.erase_section_key("player",old_tactics_key)
	config.set_value("match","economy_schema",1)
	for field in match_settings:
		config.set_value("match",field,match_settings[field])
	for index in range(2):
		config.set_value("match","race_%d" % index,race_choices[index])
	if config.save("user://settings.cfg") != OK:
		_note("设置保存失败；本局仍可继续。")

## 写出最近一局的波次记录；最终结束事件会补写结果，用于重现战斗。
func _save_journal() -> void:
	var file := FileAccess.open("user://last_match.json", FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(sim.journal, "  "))
	elif not journal_error:
		journal_error = true
		_note("战报保存失败；本局仍可继续。")

## 接收操作系统切后台/恢复通知。恢复时清空积累时间，避免把后台时间补算进战斗。
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		backgrounded = true
		_reset_pointer()
		if OS.is_debug_build():
			print("LIFECYCLE paused tick=",sim.tick)
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		backgrounded = false
		accumulator = 0.0
		if OS.is_debug_build():
			print("LIFECYCLE resumed tick=",sim.tick)
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and is_node_ready():
		_reset_pointer()
	elif what == NOTIFICATION_RESIZED and is_node_ready():
		_invalidate_interaction()
		queue_redraw()

## Godot 每个画面帧调用一次，delta 是上一帧到这一帧经过的秒数。
## 累计够 0.05 秒才推进一步战斗；特效按画面时间更新，并请求重绘。
func _process(delta: float) -> void:
	elapsed_ui += delta
	if started and not paused and not backgrounded and not help_open and not economy_open and not sim.finished:
		# 每帧最多积累 0.25 秒，防止卡顿后瞬间补算过多步。当前节拍固定 20 Hz。
		# 如果修改 rules.json 的 tick_rate，必须同步这里的 0.05 和下面插值、时间显示等计算。
		accumulator += minf(delta, 0.25)
		while accumulator >= 0.05:
			accumulator -= 0.05
			advance_tick()
	desktop_camera.update(self,delta,_desktop_camera_allowed())
	if camera_follow and not placing_tower and not paused and not backgrounded and not _navigation_blocked():
		camera_center=_camera_rect().get_center().lerp(_frontline_point(),1.0-exp(-minf(delta,0.25)*6.0))
	if not paused and not backgrounded and not help_open and not economy_open:
		rifle_visual.update(delta)
	if formation_panel.opened:
		formation_panel.update_line_preview()
	for effect in effects:
		effect.ttl -= delta
	effects = effects.filter(func(e): return e.ttl > 0)
	queue_redraw()

## 同一份有序候选供战场画布、血条和各 3D 图层使用。镜头跳转时即使
## 没有新模拟步，也要立刻恢复当前姿态。阵营、隐形与侦测由各层独立判断。
func _refresh_view(keep_dead := false) -> void:
	var previous := _region.bounds
	if _region.refresh(sim, _camera_rect()):
		rifle_visual.observe(_region.rifles, not keep_dead, sim)
		if previous == _region.bounds:
			return
		# 快速切走时停止短命特效，返回后不重播。
		if not effects.is_empty():
			effects = effects.filter(func(e): return CameraRegion.includes_effect(_region.bounds, e))
		if not rifle_visual.corpses.is_empty():
			rifle_visual.corpses = rifle_visual.corpses.filter(func(c): return _region.bounds.has_point(c.pos))

func view_units() -> Array:
	_refresh_view()
	return _region.units

func view_model_units() -> Array:
	_refresh_view()
	return _region.models

func view_area_sources() -> Array:
	_refresh_view()
	return _region.area_sources

func effect_in_view(event: Dictionary, area := Rect2()) -> bool:
	if not area.has_area():
		area = _camera_rect().grow(CameraRegion.MARGIN)
	return CameraRegion.includes_effect(area, event)

const LOCAL_EFFECTS := ["attack","line_attack","cone_attack","area_cast","area_impact","heal",
		"yamato","mobility","snipe_impact"]
# 这些弹丸需要发射时的侦测记录，切入镜头时才能安全地显示飞行段。
const TRACKED_LAUNCHES := ["adept","tempest","stalker","cyclone","banshee","liberator"]

## 主场景和各表现层共用过滤后的事件顺序，保留死亡、拦截、命中和战报通知。
func _presentation_events(events: Array) -> Array:
	var result: Array = []
	for event in events:
		if event.type in LOCAL_EFFECTS and not CameraRegion.includes_effect(_region.bounds, event):
			if not (event.type == "attack" and event.kind in TRACKED_LAUNCHES and event.get("projectile", false)):
				continue
		result.append(event)
	return result

## 推进战斗一步并消费事件；显示攻击、更新波次战报，以及让 AI 计划下一波。
## AI 只拿到玩家刚刚出兵的公开阵容，不拿到玩家正在修改的下一波。
func advance_tick() -> void:
	_refresh_view()
	var hellion_waves: Array = hellion_visual.before_step(sim)
	var rifle_before: Dictionary = {}
	rifle_visual.snapshot(_region.rifles, sim, rifle_before)
	var aircraft_before: Dictionary = medivac_visual.before_tick() if medivac_visual!=null else {}
	var all_events: Array = sim.step()
	_remember_combat(all_events)
	_refresh_view(true)
	var tick_events := _presentation_events(all_events)
	var lance_segments: Dictionary = medivac_visual.events(tick_events, aircraft_before, all_events) if medivac_visual != null else {}
	# 补齐本步刚出场或进入缓冲区的单位，已死亡者等事件处理完再释放。
	if not tick_events.is_empty():
		rifle_visual.snapshot(_region.rifles, sim, rifle_before)
	var line_sources: Dictionary = hellion_visual.observe_step(self, hellion_waves, tick_events)
	line_sources.merge(lance_segments)
	if not line_sources.is_empty():
		# Add renderer ownership only to a private copy of the event list.
		tick_events = tick_events.duplicate()
		for index in line_sources:
			var line: Dictionary = tick_events[index].duplicate()
			line["colossus_source" if line.kind == "colossus" else "hellion_source"] = line_sources[index]
			tick_events[index] = line
	var indexed := false
	var shop_due := false
	var journal_due := false
	for event in tick_events:
		if not rifle_before.is_empty() and event.type in ["attack", "death"]:
			if event.type == "attack" and not indexed:
				rifle_visual.prepare_events(rifle_before, _region.rifles)
				indexed = true
			rifle_visual.event(event, rifle_before, _region.rifles, sim.revealed)
		# 普通步枪没有弹道线，开火和受击已由上面处理。
		if event.type == "attack" and event.kind == "rifle" and float(event.get("splash",0)) <= 0.0:
			continue
		if medivac_visual != null:
			if event.type in ["attack", "chain", "area_impact"] and medivac_visual.swarm_units.owns_effect(event):
				continue
			if event.type in ["attack", "cone_attack", "area_impact", "mobility"] and medivac_visual.heavy_ground.owns_effect(event):
				continue
			if event.type == "attack" and medivac_visual.fleet_spawn.owns_effect(event):
				continue
			if event.type == "attack" and medivac_visual.brood_lords.owns_attack(event):
				continue
			if medivac_visual.adepts.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.tempests.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.ghosts.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.dark_templars.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.vanguards.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.stalkers.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.tanks.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.assault_vikings.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.cyclones.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.banshees.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.liberators.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.vikings.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			if medivac_visual.marauders.event(event, aircraft_before, self, medivac_visual.clock):
				continue
			medivac_visual.thors.event(event, aircraft_before, self, medivac_visual.clock)
			if event.type == "attack" and medivac_visual.thors.owns_javelin_launch(event):
				continue
			if event.type == "area_impact" and medivac_visual.thors.accept_javelin_impact(event, self):
				continue
		var ship_owns_effect: bool = medivac_visual != null and medivac_visual.battlecruisers.event(event, aircraft_before, self, medivac_visual.clock)
		if ship_owns_effect and event.type in ["attack", "yamato"]:
			continue
		if event.type == "attack" and event.get("projectile", false):
			continue # 飞行段由模拟器的弹丸和专属特效层绘制。
		# 弹跳前一段决定下一段的起点和时间，先让虫群层读完整链，再裁剪二维连线。
		if event.type in ["point_defense_intercept", "chain"] and not CameraRegion.includes_effect(_region.bounds, event):
			continue
		if event.type == "cone_attack":
			event = event.duplicate()
			event.ttl = Medivac3D.HellbatMechLayer.FLAME_DURATION if event.kind == "hellbat_mech" else 0.16
			effects.append(event)
		elif event.type in ["attack", "heal", "line_attack", "yamato", "chain", "mobility", "area_impact", "snipe_impact", "point_defense_intercept"]:
			event = event.duplicate()
			event.ttl = 0.5 if event.type == "yamato" else (0.24 if event.type == "line_attack" else 0.16)
			effects.append(event)
		elif event.type == "wave":
			_note("第 %d 波出兵 · 我方 %d / 敌方 %d" % [sim.wave,sim.last_formations[0].size(),sim.last_formations[1].size()])
			shop_due = true
			journal_due = true
			if volume > 0:
				speaker.play()
		elif event.type == "income":
			shop_due = true
		elif event.type == "center_captured":
			_note("%s占领中央资源井 · 每3秒额外+3矿" % ("我方" if event.team==0 else "敌方"))
		elif event.type == "income_tier" and sim.wave>0:
			_note("基础收入提高至 %d 矿/3秒" % int(event.amount))
		elif event.type == "base_defense_lost":
			_note("%s基地防御失效 · 无法恢复" % ("我方" if event.team == 0 else "敌方"))
		elif event.type == "structure_destroyed":
			if sim.catalog[event.kind].get("status","") == "summoned":continue
			var names := {"treasury":"宝库","gate_tower":"基地防御模块","tower":"防御塔","terran_bunker":"地堡","protoss_photon_cannon":"光子炮台","zerg_tower_cluster":"爬虫防御群"}
			var side: String = "我方" if event.team == 0 else "敌方"
			if event.team == 0 and event.kind == sim.tower_kind(0):
				_show_tower_notice("防御塔已被摧毁")
			elif event.kind == "treasury":
				_note("%s宝库被摧毁 · %s +1 灵核" % [side,"敌方" if event.team == 0 else "我方"])
			else:
				_note("%s%s被摧毁" % [side,names.get(event.kind,"建筑")])
		elif event.type == "revealed":
			shop_due = true
			_note("首次交战 · 敌方种族：%s" % _race_name(str(sim.races[1])))
		elif event.type == "tower_built" and event.team == 1:
			_note("敌方建造了防御塔")
		elif event.type == "ended":
			formation_panel.close_panel()
			placing_tower=false
			tower_preview_visible=false
			pending_formation=[]
			pending_message=""
			_invalidate_interaction()
			journal_due = true
			speaker.play()
	if shop_due and not sim.finished:
		_ai_shop()
	if journal_due:
		_save_journal()
	rifle_visual.prune_poses()
	if indexed:
		rifle_visual.clear_events()

## 从本方钱包和公开波次重新规划。订单失败时排除失败项，用已经成交后的真实余额重算一次。
func _ai_shop() -> void:
	var income: Dictionary = sim.economy.recruitment_income(sim.wave, sim.next_wave_tick,
			sim.wave_ticks(), sim.rules.tick_rate, sim.rules.wave_limit)
	var ctx := {
		"enemy_public": sim.revealed, "last_enemy": sim.visible_enemy_formation(1),
		"own_roster": sim.formations[1], "waves_remaining": int(sim.rules.wave_limit) - sim.wave,
		"own_tower": {"level": sim.tower_level(1), "cooldown": sim.tower_cooldown_left(1),
				"upgrade_cost": sim.tower_upgrade_cost(1)},
		"future_minerals": income.minerals, "future_gas": income.gas,
		"wait_budget": 30 * sim.economy.base_income(sim.wave), "blocked": []
	}
	for attempt in range(2):
		ctx.wallet = sim.wallet(1)
		var plan: Dictionary = ai.plan_turn(ctx)
		if _execute_ai_plan(plan, ctx):
			_ai_configure_gas(plan.saving_for)
			return

func _execute_ai_plan(plan: Dictionary, ctx: Dictionary) -> bool:
	for index in range(plan.purchases.size() + 1):
		if index == plan.tower_at:
			ctx.erase("own_tower") # 每次决策至多一次建造或升级，包括重算订单时。
			var error: String
			if plan.tower == "build":
				error = sim.build_tower(1, sim.suggested_tower_position(1))
			else:
				error = sim.upgrade_tower(1)
			if not error.is_empty():
				return false
		if index < plan.purchases.size():
			var slot: Dictionary = plan.purchases[index]
			if not sim.buy_group(1, slot).is_empty():
				ctx.blocked.append(Catalog.member_kind(slot, 0))
				return false
	return true

func _ai_configure_gas(goal: String) -> void:
	if sim.economy.stopped(sim):
		return
	var gas_cost := int(sim.catalog.get(goal, {}).get("gas_cost", 0))
	var gasworks := mini(2, sim.economy.gasworks_limit(sim.wave)) if gas_cost > sim.economy.gas[1] else 0
	if int(sim.economy.gasworks[1]) != gasworks:
		sim.economy.set_gasworks(sim, 1, gasworks)

## 将最新提示放在消息列表最前面，最多保留五条；界面显示最新一条。
func _note(message: String) -> void:
	messages.push_front(message)
	if messages.size() > 5:
		messages.pop_back()

## 绘制一行文字。pos 是文字基线位置，font_size 是字号，color 是颜色。
func _text(pos: Vector2, message: String, font_size: int = 20, color: Color = INK) -> void:
	draw_string(FONT, pos, message, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

## 绘制圆角面板；StyleBoxFlat 指定背景、边框和圆角。
func _panel(rect: Rect2, color: Color = PANEL, border: Color = Color("26384e"), radius: int = 12) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	draw_style_box(style, rect)

## 绘制按钮，同时将点击矩形和动作名加入 buttons，稍后由 _gui_input 判定点击。
func _button(rect: Rect2, label: String, action: String, active: bool = false) -> void:
	_panel(rect, Color("204b43") if active else Color("192b40"), MINT if active else Color("34465c"))
	_text(rect.position + Vector2(14, rect.size.y * 0.5 + 7), label, 19, MINT if active else INK)
	buttons.append({"rect":rect,"action":action})

## 绘制进度条/血条；ratio 是 0～1 的比例，先画底色，再画剩余部分。
func _bar(rect: Rect2, ratio: float, color: Color) -> void:
	draw_rect(rect, Color("263245"))
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(ratio,0,1),rect.size.y)),color)

## 按 1440×900 的设计坐标绘制整屏，再缩放到当前窗口尺寸。
## 这一步只表现数据；不要把扣血、出兵等游戏规则写进这里。
func _draw() -> void:
	if not is_node_ready():
		return
	# 全界面等比缩放并留边；手机宽屏不会把世界格或小地图拉成矩形。
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
	draw_rect(Rect2(Vector2.ZERO,size),Color("050c16"))
	draw_set_transform(_ui_origin(),0,Vector2.ONE*_ui_scale())
	buttons.clear()
	draw_rect(Rect2(0,0,1440,900),Color("091321"))
	_text(Vector2(32,43),"FIGHT / PARTY",30,MINT)
	_text(Vector2(33,70),"公平配兵 · 自动推进",16,MUTED)
	var limit: int = int(sim.rules.wave_limit)
	if sim.wave < limit:
		_text(Vector2(400,37),"下一波  %d / %d" % [sim.wave+1,limit],18,MUTED)
		var countdown: int = int(ceil(float(sim.ticks_to_next_wave()) / float(sim.rules.tick_rate)))
		_text(Vector2(400,74),"%02d 秒" % countdown,30,INK)
	else:
		_text(Vector2(400,37),"已出满 %d 波" % limit,18,MUTED)
		_text(Vector2(400,74),"最终决战",30,CORAL)
	var income: Dictionary = sim.economy.rates(0,sim.wave)
	_text(Vector2(577,37),"矿物 +%d/3秒" % int(income.minerals),16,MUTED)
	_text(Vector2(577,74),str(int(sim.minerals[0])),28,MINT)
	_text(Vector2(745,37),"瓦斯 +%d/3秒" % int(income.gas),16,MUTED)
	_text(Vector2(745,74),str(int(sim.economy.gas[0])),26,SHIELD)
	_text(Vector2(895,37),"灵核",16,MUTED)
	_text(Vector2(895,74),str(int(sim.economy.cores[0])),26,Color("ffcd70"))
	if formation_panel.opened:
		var status: String = "战斗继续" if started and not paused else ("战斗已暂停" if paused else "尚未开始")
		_text(Vector2(1040,55),"配置中 · "+status,21,MINT)
	else:
		_button(Rect2(1000,24,120,48),"音量 %d" % int(volume*100),"volume")
		_button(Rect2(1132,24,120,48),"玩法说明","help")
		_button(Rect2(1264,24,144,48),"开始准备" if not started else ("继续战斗" if paused else "暂停战斗"),"start",true)
	_draw_battle()
	if not battle_expanded:_draw_editor()
	_text(Vector2(34,882),"v%s  /  战局 %02d:%02d  /  无击杀收入" % [str(sim.rules.version),sim.tick/int(sim.rules.tick_rate)/60,sim.tick/int(sim.rules.tick_rate)%60],16,MUTED)
	_text(Vector2(1000,882),"%d FPS   ·   %d 个战场单位" % [Engine.get_frames_per_second(),sim.units.size()],16,MUTED)
	if not started and not placing_tower:
		var intro: Vector2 = _battle_rect().get_center()-Vector2(280,65)
		_panel(Rect2(intro,Vector2(560,130)), Color("102d32"), MINT)
		_text(intro+Vector2(35,45),"先布阵，再让军队替你战斗。",28,MINT)
		_text(intro+Vector2(35,83),"点下方「部队配置」招募、自动排布或拖线布阵。",18)
		_text(intro+Vector2(35,110),"配置好后点「开始准备」；已有部队每波出场。",18,MUTED)
	if paused and not sim.finished and not placing_tower:
		var pause_box: Vector2 = _battle_rect().get_center()-Vector2(195,45)
		_panel(Rect2(pause_box,Vector2(390,90)))
		_text(pause_box+Vector2(36,54),"已暂停 · 可打开部队配置",23,MINT)
	if formation_panel.opened:formation_panel.draw()
	if tower_preview_visible:_draw_tower_confirm()
	if not tower_notice.is_empty() and elapsed_ui<tower_notice_until:
		var toast := Rect2(410,862,580,36)
		_panel(toast,PANEL,Color("526579"),7)
		draw_string(FONT,toast.position+Vector2(0,25),tower_notice,HORIZONTAL_ALIGNMENT_CENTER,toast.size.x,18,INK)
	if sim.finished:
		_draw_result()
	if pending_message != "":
		_draw_confirm()
	if setup_open:
		_draw_setup()
	if help_open:
		_draw_help()
	if economy_open:
		_draw_economy()
	interaction_ready=true

## 相机的像素密度只影响画面。全图按宽和高共同适配，近景保持固定设计像素/格。
func _camera_fit_scale() -> float:
	var area := _battle_rect().size
	return minf(area.x/float(sim.rules.world_width),area.y/float(sim.rules.world_height))

func _camera_scale() -> float:
	return _camera_fit_scale()*camera_zoom

func _set_camera_scale(value: float) -> void:
	desktop_camera.cancel()
	camera_zoom=maxf(1.0,minf(value,MAX_PIXELS_PER_CELL)/_camera_fit_scale())

func _camera_rect() -> Rect2:
	var span: Vector2 = _battle_rect().size/_camera_scale()
	var center := camera_center
	for axis in range(2):
		var extent: float = float(sim.rules.world_width) if axis==0 else float(sim.rules.world_height)
		center[axis]=extent*0.5 if span[axis]>=extent else clampf(center[axis],span[axis]*0.5,extent-span[axis]*0.5)
	return Rect2(center-span*.5,span)

func _world(pos: Vector2) -> Vector2:
	var view := _camera_rect()
	var rect := _battle_rect()
	return rect.position+(pos-view.position)*rect.size/view.size

## 跟随最近一处交火，不按兵种、射程或下一波配置推测敌情；没有交火时跟随己方前锋。
func _remember_combat(events: Array) -> void:
	var best := INF
	for event in events:
		if str(event.type) not in ["attack","line_attack","cone_attack","yamato","chain","area_impact"]:continue
		if not event.has("from") or not event.has("to"):continue
		var point: Vector2 = (event.from+event.to)*0.5
		var source = sim.by_id.get(int(event.get("source_id", 0)))
		if source != null and not sim.is_visible_to(0, source):
			point = event.to
		var distance: float = point.distance_squared_to(camera_center)
		if distance<best:
			best=distance
			combat_focus=point
	# 持续光束不会重复发出普通 attack 事件；治疗和回盾不作为交火焦点。
	for beam in sim.active_beams:
		if bool(beam.healing) or bool(beam.get("shield_restore",false)):continue
		if not sim.beam_endpoint_visible(0, beam.target_id):continue
		var point: Vector2 = beam.to
		if sim.beam_endpoint_visible(0, beam.source_id):
			point = (beam.from + beam.to) * 0.5
		var distance: float = point.distance_squared_to(camera_center)
		if distance<best:
			best=distance
			combat_focus=point
	if best<INF:combat_focus_tick=sim.tick

func _frontline_point() -> Vector2:
	if sim.tick-combat_focus_tick<=int(sim.rules.tick_rate)*3:return combat_focus
	var position: Vector2 = sim.layout_pos(0,"spawn")
	var leading := -INF
	for unit in sim.units:
		if int(unit.team)!=0 or float(unit.hp)<=0 or sim.is_structure(unit):continue
		if float(unit.pos.x)>leading:
			leading=float(unit.pos.x)
			position=unit.pos
	return position

func _minimap_panel() -> Rect2:
	var rect := _battle_rect()
	return Rect2(rect.end-Vector2(250,178),Vector2(242,170))

func _minimap_field() -> Rect2:
	var panel := _minimap_panel()
	var available := Rect2(panel.position+Vector2(10,28),panel.size-Vector2(20,38))
	var world := Vector2(float(sim.rules.world_width),float(sim.rules.world_height))
	var scale := minf(available.size.x/world.x,available.size.y/world.y)
	return Rect2(available.get_center()-world*scale*0.5,world*scale)

func _minimap_point(position: Vector2) -> Vector2:
	var field := _minimap_field()
	return field.position+position*field.size/Vector2(float(sim.rules.world_width),float(sim.rules.world_height))

func _navigate_minimap(point: Vector2) -> void:
	var field := _minimap_field()
	camera_follow=false
	if is_equal_approx(camera_zoom,1.0):_set_camera_scale(CLOSE_PIXELS_PER_CELL)
	camera_center=(point-field.position).clamp(Vector2.ZERO,field.size)*Vector2(float(sim.rules.world_width),float(sim.rules.world_height))/field.size

func _draw_minimap() -> void:
	var panel := _minimap_panel()
	var field := _minimap_field()
	_panel(panel,Color("0a1623"),Color("5a7385"),6)
	_text(panel.position+Vector2(10,19),"小地图 · 点按定位",14,MUTED)
	draw_texture_rect(MINIMAP_GROUND,field,false,Color(0.57,0.63,0.66))
	var middle: Vector2 = _minimap_point(Vector2(float(sim.rules.world_width)*0.5,0))
	draw_line(middle,middle+Vector2(0,field.size.y),Color("3a5969"),1)
	if placing_tower:draw_rect(Rect2(field.position,Vector2(field.size.x*0.5,field.size.y)),Color(MINT,0.12))
	# 小地图保留全图侦测视野，投影和边界只算一次。
	var scale := field.size / Vector2(float(sim.rules.world_width), float(sim.rules.world_height))
	var low := field.position + Vector2.ONE * 2.0
	var high := field.end - Vector2.ONE * 2.0
	for unit in sim.units:
		if float(unit.hp)<=0 or not sim.is_visible_to(0, unit):continue
		# 未公开敌军一律同色同形，不显示兵种、空地、建筑类别或生命。
		var color: Color = MINT if int(unit.team)==0 else (Color("87929d") if _hidden_team(int(unit.team)) else CORAL)
		var point: Vector2 = (field.position + Vector2(unit.pos) * scale).clamp(low, high)
		draw_circle(point,1.7,color)
	for team in range(2):
		var point := _minimap_point(sim.base_pos(team))
		draw_rect(Rect2(point-Vector2(3,3),Vector2(6,6)),MINT if team==0 else CORAL)
	var center_color: Color = MUTED if sim.economy.center_owner<0 else (MINT if sim.economy.center_owner==0 else CORAL)
	draw_circle(_minimap_point(sim.economy.center_pos()),2.5,center_color)
	var world := Rect2(Vector2.ZERO,Vector2(float(sim.rules.world_width),float(sim.rules.world_height)))
	var visible := _camera_rect().intersection(world)
	var viewport_box := Rect2(_minimap_point(visible.position),visible.size*field.size/world.size)
	draw_rect(viewport_box,Color(INK,0.09))
	draw_rect(viewport_box,INK,false,1.5)

func _draw_battle() -> void:
	var rect := _battle_rect()
	_panel(Rect2(32,98,1376,762 if battle_expanded else 458),Color("0d1c2b"))
	for team in range(2):
		var color: Color = MINT if team==0 else CORAL
		var x: float = 56 if team==0 else 1000
		_text(Vector2(x,130),"我方基地" if team==0 else "敌方基地",18,color)
		var capacity: float = sim.base_max_hp(team)
		_bar(Rect2(x+104,116,230,10),float(sim.bases[team])/capacity,color)
		if sim.base_has_defense(team):
			var extra_width: float = 230.0*sim.base_extra_hp(team)/capacity
			draw_rect(Rect2(x+104+230.0*float(sim.rules.base_hp)/capacity,116,extra_width,10),Color("ffcd70"))
		_text(Vector2(x+344,130),str(int(sim.bases[team])),16,color)
	if battle_viewport!=null:
		draw_texture_rect(battle_viewport.get_texture(),rect,false)
	_draw_minimap()
	if placing_tower and not tower_preview_visible:
		draw_rect(Rect2(rect.position,Vector2(rect.size.x,38)),Color(0.03,0.09,0.12,0.92))
		_text(rect.position+Vector2(12,26),"拖动查看己方半场，轻点选择建造位置" if OS.has_feature("mobile") else "WASD 或拖动移动镜头，单击己方半场选择塔位",17,MINT)
	var y: float = rect.end.y+8
	_button(Rect2(56,y,134,38),"部队配置","battle_layout",formation_panel.opened)
	_button(Rect2(198,y,70,38),"全图","camera_all")
	_button(Rect2(276,y,70,38),"近景","camera_close")
	_button(Rect2(354,y,70,38),"己方","camera_home")
	_button(Rect2(432,y,70,38),"中线","camera_middle")
	_button(Rect2(510,y,70,38),"敌方","camera_enemy")
	_button(Rect2(588,y,112,38),"跟随交战","camera_combat",camera_follow)
	_button(Rect2(708,y,40,38),"−","camera_out")
	_button(Rect2(756,y,40,38),"+","camera_in")
	_button(Rect2(804,y,80,38),"经济","economy")
	_draw_tower_button(Rect2(892,y,180,38))
	var view_size := _camera_rect().size
	_text(Vector2(1088,y+16),"全图总览" if is_equal_approx(camera_zoom,1.0) else "当前视野 %.0f × %.0f 格" % [view_size.x,view_size.y],14,MUTED)
	_text(Vector2(1088,y+34),"拖动平移 · + / − 缩放",14,MUTED)

## 对方种族尚未公开时，界面不能画出对方的兵种外形。
func _hidden_team(team: int) -> bool:
	return team != 0 and not sim.revealed

## 模型外形需要已公开阵营；匿名弹丸只检查发射者是否在观测范围内。
func _unit_visible(unit: Dictionary, require_revealed: bool = true) -> bool:
	return (not require_revealed or not _hidden_team(unit.team)) and sim.is_visible_to(0, unit)

func _race_color(race: String) -> Color:
	return Color(str(race_info[race].color)) if race_info.has(race) else MUTED

## 结构体：淡色射程圈（按战场缩放）、按种族区分的外形（数值相同）、阵营圈与较宽血条。
func _draw_structure_shape(p: Vector2, kind: String, race: String, radius: float) -> void:
	UnitArt.structure(self,p,kind,race,radius,_race_color(race))

func _draw_unit(p: Vector2, kind: String, color: Color, radius: float) -> void:
	if kind == "rifle":
		rifle_visual.draw_frame(self,p,"idle",0,rifle_visual.clock,radius*6.0)
		return
	UnitArt.draw(self,p,kind,color,radius,str(sim.catalog[kind].get("symbol","?")))

func _draw_editor() -> void:
	var columns: int = int(sim.rules.columns)
	var rows: int = int(sim.rules.rows)
	_panel(Rect2(32,573,700,287))
	_text(Vector2(52,604),"兵营布阵",23)
	_text(Vector2(178,602),"金框：本轮新买，取消全额退回",15,Color("e6c28e"))
	_text(Vector2(590,602),"后排  →  前线",18,MINT)
	# 把兵营转为“格子编号 → 兵营格”的字典，方便逐格绘制。
	var occupied := {}
	for slot in sim.formations[0]:
		occupied[int(slot.cell)] = slot
	# 网格区域固定 646×189，按列数与行数等分；金色边框表示本轮新买、取消可全额退回。
	var pitch := Vector2(646.0 / columns, 189.0 / rows)
	for cell in range(columns * rows):
		var rect := Rect2(Vector2(52,616) + Vector2(cell % columns, cell / columns) * pitch, pitch - Vector2(3,3))
		var border: Color = Color("30475a")
		if cell == move_source:
			border = MINT
		elif occupied.has(cell) and not bool(occupied[cell].deployed):
			border = Color("e6c28e")
		_panel(rect,Color("1c3445") if occupied.has(cell) else Color("102335"),border,4)
		if occupied.has(cell):
			var slot: Dictionary = occupied[cell]
			var evolved := Catalog.evolved_count(slot)
			var kind: String = slot.kind
			if evolved > 0 and evolved == slot.member_kinds.size():
				kind = slot.member_kinds[0]
			_draw_unit(rect.get_center(),kind,Color(sim.catalog[kind].color),minf(rect.size.y*0.4,11))
			if evolved > 0 and kind == slot.kind:
				_text(rect.position+Vector2(1,12),"进%d" % evolved,11,MINT)
		buttons.append({"rect":rect,"action":"cell:%d" % cell})
	_button(Rect2(52,816,110,32),"移除单位","erase",selected=="erase")
	_button(Rect2(174,816,110,32),"移动位置","move",selected=="move")
	_button(Rect2(296,816,122,32),"清空兵营","clear")
	_draw_tower_button(Rect2(440,816,180,32))
	_button(Rect2(632,816,80,32),"经济","economy")
	_panel(Rect2(746,573,452,287))
	_text(Vector2(764,604),"选择兵种",23)
	var kinds: Array = _shop_kinds()
	var page_count := ceili(float(kinds.size()) / UNITS_PER_PAGE)
	if page_count > 1:
		_button(Rect2(860,579,30,32),"<","units_prev")
		_text(Vector2(894,602),"%d/%d" % [unit_page+1,page_count],15,MUTED)
		_button(Rect2(927,579,30,32),">","units_next")
	var cost: int = sim.formation_cost(sim.formations[0])
	_text(Vector2(968,603),"兵营 %d · 可用 %d" % [cost,int(sim.minerals[0])],17,MINT)
	var i := 0
	var balance: Dictionary = sim.wallet(0)
	for kind in kinds.slice(unit_page*UNITS_PER_PAGE,(unit_page+1)*UNITS_PER_PAGE):
		var rect := Rect2(762+(i%2)*216,616+(i/2)*55,208,50)
		_draw_recruit_card(rect, kind, balance)
		i += 1
	if sim.catalog.has(selected):
		var stats: Dictionary = sim.catalog[selected]
		RecruitPortrait.draw(self, Rect2(762,786,64,64), selected)
		var summary: String = str(stats.role) + "\n" + UnitSummary.text(stats)
		var font_size := 14
		while font_size>11 and FONT.get_multiline_string_size(summary,HORIZONTAL_ALIGNMENT_LEFT,352,font_size).y>68:
			font_size-=1
		draw_multiline_string(FONT,Vector2(836,785+FONT.get_ascent(font_size)),summary,HORIZONTAL_ALIGNMENT_LEFT,352,font_size,-1,MUTED)
	else:
		_text(Vector2(764,806),"按组移除，退还未出场的购买和进化费用" if selected=="erase" else "先点单位，再点目标格；占用格会交换，免费。",17,MINT)
	_panel(Rect2(1212,573,196,287))
	_text(Vector2(1226,604),"敌情 / 上一波",20,CORAL)
	var counts: Dictionary = {}
	for slot in sim.visible_enemy_formation(0):
		for index in range(int(sim.catalog[slot.kind].get("spawn_count",1))):
			var kind := Catalog.member_kind(slot, index)
			counts[kind] = int(counts.get(kind,0)) + 1
	if not sim.revealed:
		_text(Vector2(1226,636),"尚未交战",16,MUTED)
		_text(Vector2(1226,658),"种族与阵容未知",14,MUTED)
	else:
		_text(Vector2(1226,632),"敌方种族：%s" % _race_name(str(sim.races[1])),15,_race_color(str(sim.races[1])))
		if counts.is_empty():
			_text(Vector2(1226,654),"上一波没有兵",14,MUTED)
		var n := 0
		for kind in counts:
			var label: String = "%s×%d" % [sim.catalog[kind].name,counts[kind]]
			_text(Vector2(1226+(n%2)*92,652+(n/2)*17),label,14 if label.length() <= 6 else 11)
			n+=1
	_text(Vector2(1226,742),"下一波敌方配置保密",14,MUTED)
	_text(Vector2(1226,770),"击破 %d / 损失 %d" % [sim.kills[0],sim.losses[0]],16,MINT)
	_text(Vector2(1226,798),"最新战报",14,MUTED)
	var message: String = messages[0]
	_text(Vector2(1226,822),message.left(12),14,Color("e6c28e"))
	if message.length()>12:
		_text(Vector2(1226,842),message.substr(12,12),14,Color("e6c28e"))

func _draw_recruit_card(rect: Rect2, kind: String, balance: Dictionary) -> void:
	var stats: Dictionary = sim.catalog[kind]
	var ready := Catalog.is_ready(stats)
	var active: bool = ready and selected == kind
	var secondary := RecruitPortrait.SELECTED_SECONDARY if active else MUTED
	_panel(rect, Color("233e41") if active else Color("17293c"), MINT if active else Color("304358"), 5)
	RecruitPortrait.draw(self, Rect2(rect.position+Vector2(2,1),Vector2(48,48)), kind, active, ready)
	var x := rect.position.x + 58.0
	var width := rect.size.x - 65.0
	var name_size := 18
	if ready:
		var price: Dictionary = sim.unit_price(kind)
		var minerals := "%d矿" % int(price.minerals)
		var name_width := width - FONT.get_string_size(minerals,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x - 5.0
		while name_size > 12 and FONT.get_string_size(stats.name,HORIZONTAL_ALIGNMENT_LEFT,-1,name_size).x > name_width:
			name_size -= 1
		var affordable: bool = sim.resource_error(price,balance).is_empty()
		draw_string(FONT,Vector2(x,rect.position.y+21),minerals,HORIZONTAL_ALIGNMENT_RIGHT,width,14,MINT if affordable else secondary)
		var extra := PackedStringArray()
		if int(price.gas) > 0: extra.append("%d气" % int(price.gas))
		if int(price.cores) > 0: extra.append("%d灵核" % int(price.cores))
		var detail := str(stats.role).get_slice("·",0).strip_edges() if extra.is_empty() else "另需" + " ".join(extra)
		var line := "%d名/组 · %s" % [int(stats.get("spawn_count",1)),detail]
		var size_pt := 13
		while size_pt > 11 and FONT.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,size_pt).x > width:
			size_pt -= 1
		draw_string(FONT,Vector2(x,rect.position.y+41),line,HORIZONTAL_ALIGNMENT_LEFT,width,size_pt,secondary)
		buttons.append({"rect":rect,"action":"select:"+kind})
	else:
		_text(Vector2(x,rect.position.y+41),"尚未实装",13,MUTED)
	_text(Vector2(x,rect.position.y+21),stats.name,name_size,INK if ready else MUTED)

## 本方种族的兵种卡片（含未实装的预留兵种，显示为灰色、不可选），顺序与 units.json 一致。
func _shop_kinds() -> Array:
	return Catalog.recruitable_units(sim.catalog, str(sim.races[0]), true)

## 经济面板暂停计时，所有资源修改仍经过模拟器并写入战报动作。
func _draw_economy() -> void:
	draw_rect(Rect2(0,0,1440,900),Color(0,0,0,0.82))
	_panel(Rect2(280,150,880,600),PANEL,MINT)
	buttons.clear()
	_text(Vector2(320,205),"经济与中央资源井",30,MINT)
	var income: Dictionary = sim.economy.rates(0,sim.wave)
	var owner: int = sim.economy.center_owner
	var center_status: String = "第10波开放" if not sim.economy.center_active(sim.wave) else ("无人占领" if owner<0 else ("我方控制" if owner==0 else "敌方控制"))
	var lines := [
		"当前收入：%d 矿 / %d 瓦斯，每3秒结算" % [int(income.minerals),int(income.gas)],
		"基础收入：30 → 第11波60 → 第41波120；第64波停止收入。",
		"气厂免费，每座将基础收入的10%等额转为瓦斯；拆除后恢复矿物收入。",
		"气厂上限初始3座，第32波扩至6座；分流只影响基础收入。",
		"中央井：%s；2.5格内可占领，控制方每3秒额外+3矿。" % center_status,
		"无人靠近时保留归属；摧毁敌方宝库获得1灵核，击杀单位不加钱。",
		"瓦斯可购买需气兵种，也可按1:1换矿；灵核独立记录。"]
	for i in range(lines.size()):
		_text(Vector2(320,250+i*40),lines[i],18,INK)
	_text(Vector2(320,565),"气厂 %d / %d" % [int(sim.economy.gasworks[0]),sim.economy.gasworks_limit(sim.wave)],24,MINT)
	_button(Rect2(530,530,110,48),"拆除一座","gas_remove")
	_button(Rect2(655,530,110,48),"建造一座","gas_add",true)
	_button(Rect2(800,530,300,48),"兑换全部瓦斯 %d" % int(sim.economy.gas[0]),"exchange_gas")
	_text(Vector2(320,620),"矿物 %d   瓦斯 %d   灵核 %d" % [int(sim.minerals[0]),int(sim.economy.gas[0]),int(sim.economy.cores[0])],24)
	_text(Vector2(320,660),messages[0].left(42),17,MUTED)
	_button(Rect2(320,685,180,44),"返回战场","economy",true)

## 绘制说明弹层，并清空底层点击区域，防止误操作兵营。
func _draw_help() -> void:
	draw_rect(Rect2(0,0,1440,900),Color(0,0,0,0.8))
	_panel(Rect2(290,130,860,640))
	buttons.clear()
	_text(Vector2(335,188),"指挥官手册",32,MINT)
	var lines := ["1. 打开「部队配置」招募；选人数后点放、拖线或一键自动排布。",
		"2. 买下的单位永久留在兵营，每 %d 秒全部出场一次。" % int(sim.rules.wave_seconds),
		"3. 开局 %d 矿；每3秒获得30/60/120矿，第11/41波提升。" % int(sim.rules.start_minerals),
		"4. 移除整组时退还尚未出场的招募费和进化费。",
		"5. 排布免费，只影响下一波；删除/退款进入配置中的「格阵管理」。",
		"6. 观察敌方上一波，选择克制组合。AI 不偷看你的新阵容。",
		"   宝库被摧毁奖励对方1灵核；中央井第10波开放，控制方每3秒+3矿。",
		"   花 %d 矿在己方半场选址，确认后建塔。塔被摧毁 %d 秒后可重建。" % [int(sim.catalog[sim.tower_kind(0)].cost),int(sim.rules.tower_rebuild_seconds)],
		"7. 摧毁基地获胜；第 %d 波后先没有可攻击部队的一方失败。" % int(sim.rules.wave_limit),
		"8. 打开配置不会暂停战斗和倒计时；手机切后台仍会暂停。",
		"   双方种族在开局选择、整局固定；首次交战后才看到敌方种族与阵容。",
		"提示：战场下方「经济」管理气厂分流与瓦斯兑换。"]
	match sim.races[0]:
		"zerg":
			lines.insert(8, "   点塔按钮升级。2级解锁侦测与对空，3级加强对地，4级加强对空与回血。")
		"terran":
			lines.insert(8, "   地堡射程内的友军受到隐身敌人攻击时，地堡会扫描受击位置。")
		"protoss":
			lines.insert(8, "   光子炮台持续侦测周围的隐身敌人，侦测半径比射程多2格。")
	for i in range(lines.size()):
		_text(Vector2(335,236+i*33),lines[i],20,INK if i<lines.size()-1 else MINT)
	_button(Rect2(335,675,170,52),"明白了，返回","help",true)
	_text(Vector2(540,708),"查看手册时，对局计时暂停。",18,MUTED)

## 根据 sim.winner 显示结算结果及重开按钮；不在界面里重新决定胜负。
func _draw_result() -> void:
	draw_rect(Rect2(0,0,1440,900),Color(0,0,0,0.75))
	_panel(Rect2(420,210,600,440))
	buttons.clear()
	_text(Vector2(465,275),"战线突破 · 胜利" if sim.winner==0 else ("基地失守 · 失败" if sim.winner==1 else "势均力敌 · 平局"),34,MINT if sim.winner!=1 else CORAL)
	_text(Vector2(465,330),"完成 %d 波出兵   ·   战斗 %d 秒" % [sim.wave,sim.tick/int(sim.rules.tick_rate)],22)
	_text(Vector2(465,380),"基地剩余    我方 %d  /  敌方 %d" % [sim.bases[0],sim.bases[1]],22)
	_text(Vector2(465,425),"击破 %d    损失 %d" % [sim.kills[0],sim.losses[0]],22)
	_text(Vector2(465,472),"战报保存失败，请检查磁盘空间。" if journal_error else "战报已保存，可用于复现配兵与战斗过程。",18,MUTED)
	_button(Rect2(465,535,210,60),"调整阵容，再来一局","restart",true)
	_button(Rect2(700,535,210,60),"查看玩法说明","help")

## 开局设置弹层：先选双方种族（可随机，允许同族），再选数值字段。
## 每个数值字段三个预设（★ 推荐）加自定义；自定义用 −/+ 按 step 调整。
func _draw_setup() -> void:
	draw_rect(Rect2(0,0,1440,900),Color(0,0,0,0.82))
	_panel(Rect2(290,40,860,770),PANEL,MINT)
	buttons.clear()
	_text(Vector2(335,96),"开局设置",32,MINT)
	_text(Vector2(500,94),"种族整局固定，首次交战后公开  ·  ★ 为推荐",18,MUTED)
	var race_setup: Dictionary = sim.rules.race_setup
	var row := 0
	for index in range(2):
		var y: float = 112 + row * 106
		_text(Vector2(335,y+30),str(race_setup.labels[index]),22)
		var column := 0
		for choice in Catalog.RACES + ["random"]:
			var label: String = _race_name(choice)
			if choice == str(race_setup.recommended[index]):
				label += " ★"
			_button(Rect2(335+column*158,y+44,146,50),label,"setup_race:%d:%s" % [index,choice],race_choices[index] == choice)
			column += 1
		row += 1
	var options: Dictionary = sim.rules.setup_options
	for field in options:
		var option: Dictionary = options[field]
		var y: float = 112 + row * 106
		var value: int = int(match_settings[field])
		var custom: bool = custom_fields.has(field)
		_text(Vector2(335,y+30),str(option.label),22)
		var column := 0
		for choice in option.choices:
			var label: String = "%d %s" % [int(choice), option.unit]
			if int(choice) == int(option.recommended):
				label += " ★"
			_button(Rect2(335+column*158,y+44,146,50),label,"setup_pick:%s:%d" % [field,int(choice)],not custom and value == int(choice))
			column += 1
		_button(Rect2(335+column*158,y+44,146,50),"自定义","setup_custom:"+field,custom)
		if custom:
			_button(Rect2(985,y+44,48,50),"−","setup_step:%s:-1" % field)
			_text(Vector2(1040,y+78),"%d" % value,22,MINT)
			_button(Rect2(1090,y+44,48,50),"+","setup_step:%s:1" % field)
		row += 1
	var minutes: float = (float(sim.rules.first_wave_seconds)+(float(sim.rules.wave_limit)-1.0)*float(match_settings.wave_seconds)) / 60.0
	_text(Vector2(335,700),"共 %d 波，出满约 %d 分钟；之后先没有可攻击部队的一方失败。" % [int(sim.rules.wave_limit),int(round(minutes))],17,MUTED)
	_button(Rect2(335,728,180,56),"恢复推荐","setup_reset")
	_button(Rect2(880,728,224,56),"确认，开始布阵","setup_confirm",true)

## 处理开局设置弹层的按钮；确认后按新设置重建对局。
func _handle_setup(action: String) -> void:
	var options: Dictionary = sim.rules.setup_options
	var parts: PackedStringArray = action.split(":")
	if parts[0] == "setup_reset":
		match_settings = _recommended_settings()
		custom_fields.clear()
		race_choices = sim.rules.race_setup.recommended.duplicate()
	elif parts[0] == "setup_race" and parts.size() == 3:
		if int(parts[1]) in [0, 1] and (Catalog.RACES.has(parts[2]) or parts[2] == "random"):
			race_choices[int(parts[1])] = parts[2]
	elif parts[0] == "setup_confirm":
		_new_match()
		setup_open = false
		_save_settings()
	elif parts.size() >= 2 and options.has(parts[1]):
		var field: String = parts[1]
		var option: Dictionary = options[field]
		if parts[0] == "setup_pick" and parts.size() == 3:
			match_settings[field] = int(parts[2])
			custom_fields.erase(field)
		elif parts[0] == "setup_custom":
			custom_fields[field] = true
		elif parts[0] == "setup_step" and parts.size() == 3:
			custom_fields[field] = true
			match_settings[field] = clampi(int(match_settings[field]) + int(parts[2]) * int(option.step), int(option.min), int(option.max))

## 取消已出场单位的二次确认弹层；清空底层点击区域，只保留确认与取消。
func _draw_confirm() -> void:
	draw_rect(Rect2(0,0,1440,900),Color(0,0,0,0.7))
	_panel(Rect2(420,300,600,220),PANEL,CORAL)
	buttons.clear()
	_text(Vector2(460,360),pending_message,22,INK)
	_text(Vector2(460,390),"已出场的组不会退款，且此操作不可撤销。",17,MUTED)
	_text(Vector2(460,416),"整组从下波起不再出场，战场上的部队不受影响。",17,MUTED)
	_button(Rect2(460,445,200,56),"确认移除","confirm_yes",true)
	_button(Rect2(690,445,200,56),"保留单位","confirm_no")

func _draw_tower_button(rect: Rect2) -> void:
	var kind: String = sim.tower_kind(0)
	var level: int = sim.tower_level(0)
	var max_level: int = sim.tower_max_level(0)
	var upgrade := level > 0 and level < max_level
	var cost: int = sim.tower_upgrade_cost(0) if upgrade else int(sim.catalog[kind].cost)
	var seconds: float = sim.tower_cooldown_left(0)
	var label := "建造防御塔 %d" % cost
	var action := "build_tower"
	if upgrade:
		label = "%d级 → %d级  %d矿" % [level, level + 1, cost]
		action = "upgrade_tower"
	elif level > 0:
		label = "%d级防御塔 · 满级" % level if max_level > 1 else "已建造防御塔"
		action = ""
	elif seconds > 0:
		label = "防御塔已被摧毁"
	elif placing_tower:
		label = "取消建造防御塔"
	var tint := MUTED if action.is_empty() or seconds>0 or (not placing_tower and sim.minerals[0]<cost) else MINT
	var fill := Color("192b40")
	var border := Color("34465c")
	if action.is_empty():
		fill=Color("2b3037")
		border=Color("414750")
	elif placing_tower:
		fill=Color("204b43")
		border=MINT
	_panel(rect,fill,border)
	var icon_tint := _race_color(sim.races[0]) if seconds>0 else tint
	var batteries := UnitArt.tower_batteries(sim.catalog[kind], maxi(level, 1)) if kind == "zerg_tower_cluster" else Vector2i.ZERO
	TowerButtonIcon.draw(self,rect.position+Vector2(20,rect.size.y*0.5),minf(15,rect.size.y*0.5-3),kind,sim.races[0],icon_tint,seconds/maxf(1,float(sim.rules.tower_rebuild_seconds)),batteries)
	_text(rect.position+Vector2(41,rect.size.y*0.5+6),label,16,tint)
	if not action.is_empty():buttons.append({"rect":rect,"action":action})

func _show_tower_notice(message: String) -> void:
	tower_notice=message
	tower_notice_until=elapsed_ui+3.0
	_note(message)
	queue_redraw()

func _draw_tower_confirm() -> void:
	# 把提示放在落点的另一侧，确认时仍能看见虚影和附近的建筑。
	var rect := _battle_rect()
	var y := rect.position.y+12 if tower_preview.y>=_camera_rect().get_center().y else rect.end.y-80
	var panel := Rect2(rect.get_center().x-362,y,724,68)
	_panel(panel,PANEL,MINT)
	_text(panel.position+Vector2(18,28),"在此处建造防御塔？",22,INK)
	_text(panel.position+Vector2(18,52),"建造费用  %d 矿" % int(sim.catalog[sim.tower_kind(0)].cost),16,MUTED)
	buttons=buttons.filter(func(b):return b.action=="build_tower")
	_button(Rect2(panel.position+Vector2(292,9),Vector2(192,50)),"取消，重新选址","tower_reselect")
	_button(Rect2(panel.position+Vector2(500,9),Vector2(206,50)),"确认建造","tower_confirm",true)

func select_tower_site(world_pos: Vector2) -> void:
	if not placing_tower or _navigation_blocked():return
	var error: String = sim.tower_error(0,world_pos)
	if not error.is_empty():
		_show_tower_notice(error)
		return
	tower_notice=""
	tower_preview=world_pos
	tower_preview_visible=true
	_invalidate_interaction()
	queue_redraw()

func _toggle_tower_placement() -> void:
	if placing_tower:
		_cancel_tower_placement()
		return
	var error: String = sim.tower_error(0)
	if not error.is_empty():
		_show_tower_notice(error)
		return
	var from_layout: bool = formation_panel.opened or not battle_expanded
	if from_layout:
		formation_panel.close_panel()
		_set_battle_expanded(true)
		_set_camera_scale(CLOSE_PIXELS_PER_CELL)
		camera_center=sim.layout_pos(0,"treasury")
		camera_follow=false
	tower_notice=""
	placing_tower=true

## 渲染与点击共用同一个视口，先还原设计坐标，再映射到世界。
func _battle_point(design_position: Vector2) -> Vector2:
	var view := _camera_rect()
	var rect := _battle_rect()
	return view.position+(design_position-rect.position)*view.size/rect.size

func _navigation_blocked() -> bool:
	return setup_open or help_open or economy_open or formation_panel.opened or pending_message!="" or tower_preview_visible or sim.finished

func _tower_pointer_allowed(point: Vector2) -> bool:
	return _battle_rect().has_point(point) and not _minimap_panel().has_point(point) and point.y>=_battle_rect().position.y+38

func _cancel_tower_placement() -> void:
	placing_tower=false
	tower_preview_visible=false
	_reset_pointer()

## 确认框也在松开时触发，避免从按钮上开始滑动时意外扣矿。
func _tower_dialog_input(event: InputEvent) -> void:
	if not interaction_ready or event.is_canceled():
		tower_dialog_press=""
		return
	if event is InputEventMouseMotion:
		if tower_press_origin.distance_to(_design_point(event.position))>=TOWER_TAP_SLOP:
			tower_dialog_press=""
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		var point := _design_point(event.position)
		var action := ""
		for button in buttons:
			if button.rect.has_point(point):
				action=button.action
				break
		if event.pressed:
			tower_dialog_press=action
			tower_press_origin=point
		else:
			var activate := not action.is_empty() and action==tower_dialog_press and tower_press_origin.distance_to(point)<TOWER_TAP_SLOP
			tower_dialog_press=""
			if activate:handle_action(action)

func _gui_input(event: InputEvent) -> void:
	# Raw touch has one owner; discard Godot's emulated mouse duplicate (device -1).
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event is InputEventScreenTouch and event.pressed and mobile_input.active==-1:
			_reset_pointer()
		desktop_camera.cancel()
		event=mobile_input.adapt(self,event)
		if event==null:
			accept_event()
			return
	elif (event is InputEventMouseButton or event is InputEventMouseMotion) and (event.device==InputEvent.DEVICE_ID_EMULATION or OS.has_feature("mobile")):
		accept_event()
		return
	if (event is InputEventMouseButton or event is InputEventMouseMotion) and not bool(event.get_meta("touch_origin",false)) and mobile_input.active!=-1:
		if event is InputEventMouseButton and event.pressed:
			_reset_pointer()
		else:
			accept_event()
			return
	if tower_preview_visible:
		_tower_dialog_input(event)
		accept_event()
		return
	if formation_panel.opened and not setup_open and not help_open and not economy_open and pending_message=="" and not sim.finished:
		if not interaction_ready or event.is_canceled():
			_reset_pointer()
			accept_event()
			return
		if event is InputEventMouseButton or event is InputEventMouseMotion:
			var p := _design_point(event.position)
			if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
				for button in buttons:
					if button.rect.has_point(p):
						handle_action(button.action)
						accept_event()
						return
			formation_panel.pointer(event,p)
		accept_event()
		return
	if event is InputEventMouseButton:
		if event.is_canceled():
			_reset_pointer()
			accept_event()
			return
		var p := _design_point(event.position)
		if event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:
			var tap := (battle_dragging and tower_press_started>=0
				and Time.get_ticks_msec()-tower_press_started<=TOWER_TAP_MAX_MSEC
				and tower_press_origin.distance_to(p)<TOWER_TAP_SLOP)
			battle_dragging=false
			minimap_dragging=false
			tower_press_started=-1
			if tap and placing_tower and interaction_ready and not _navigation_blocked() and _tower_pointer_allowed(p):
				select_tower_site(_battle_point(p))
				accept_event()
			return
		if not event.pressed:return
		if not interaction_ready:
			accept_event()
			return
		# 弹窗重建后 buttons 只包含弹窗按钮；小地图和战场随后才处理。
		if event.button_index==MOUSE_BUTTON_LEFT:
			for button in buttons:
				if button.rect.has_point(p):
					handle_action(button.action)
					accept_event()
					return
		if _navigation_blocked():
			_reset_pointer()
			accept_event()
			return
		if placing_tower and event.button_index==MOUSE_BUTTON_RIGHT:
			handle_action("cancel_tower")
			accept_event()
			return
		# 标题/边框也吞掉点击；点击小地图只能导航，永不落塔。
		if _minimap_panel().has_point(p):
			_reset_pointer(bool(event.get_meta("touch_origin",false)))
			if event.button_index==MOUSE_BUTTON_LEFT and _minimap_field().has_point(p):
				minimap_dragging=true
				_navigate_minimap(p)
			elif event.button_index==MOUSE_BUTTON_WHEEL_UP:_set_camera_scale(_camera_scale()*1.25)
			elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN:_set_camera_scale(_camera_scale()/1.25)
			queue_redraw()
			accept_event()
			return
		if not _battle_rect().has_point(p):return
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			tower_press_started=-1
			_set_camera_scale(_camera_scale()*(1.25 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.0/1.25))
		elif event.button_index==MOUSE_BUTTON_LEFT:
			if not placing_tower or _tower_pointer_allowed(p):
				battle_dragging=true
				if placing_tower:
					tower_press_origin=p
					tower_press_started=Time.get_ticks_msec()
				else:camera_follow=false
		queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion:
		if not interaction_ready or _navigation_blocked():
			_reset_pointer()
			return
		var p := _design_point(event.position)
		if minimap_dragging:
			_navigate_minimap(p)
		elif battle_dragging:
			var motion: Vector2 = event.relative/maxf(_ui_scale(),0.001)
			if tower_press_started>=0:
				# 第一次越过阈值才开始平移，此后即使拖回起点也不能选址。
				motion=p-tower_press_origin
				if motion.length()<TOWER_TAP_SLOP:
					accept_event()
					return
				tower_press_started=-1
			camera_follow=false
			camera_center=_camera_rect().get_center()-motion/_camera_scale()
		queue_redraw()
		accept_event()

## 处理快捷键：空格开始/暂停，Esc 打开或关闭说明；忽略长按产生的重复事件。
func _desktop_camera_allowed() -> bool:
	return get_window().has_focus() and get_viewport().gui_get_focus_owner()==null and not OS.has_feature("mobile") and interaction_ready and not backgrounded and (not paused or placing_tower) and not _navigation_blocked() and not battle_dragging and not minimap_dragging

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and desktop_camera.key(event,_desktop_camera_allowed()):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if tower_preview_visible:
			if event.keycode==KEY_ESCAPE:handle_action("tower_reselect")
			get_viewport().set_input_as_handled()
			return
		if pending_message!="":
			if event.keycode==KEY_ESCAPE:handle_action("confirm_no")
			get_viewport().set_input_as_handled()
			return
		if formation_panel.opened and not help_open and not economy_open:
			if event.keycode==KEY_ESCAPE:
				if formation_panel.dragging or formation_panel.desktop_input.button!=0:
					_reset_pointer()
					_note("已取消本次布置或选择。")
				else:handle_action("formation:close")
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_SPACE and not help_open and not economy_open and not setup_open and not sim.finished:
			handle_action("start")
		elif event.keycode == KEY_ESCAPE:
			handle_action("cancel_tower" if placing_tower else ("economy" if economy_open else "help"))

## 把动作字符串分发到具体操作；例如 select:rifle 选择陆战队员，cell:5 编辑第 5 格。
## 绘制按钮和处理操作通过动作名连接，添加按钮时要在这里增加对应逻辑。
func handle_action(action: String) -> void:
	# 即使同一帧连点，也不能使用切换前的布局或弹窗按钮。
	_invalidate_interaction()
	queue_redraw()
	if help_open and action!="help":return
	if not pending_message.is_empty():
		if action in ["confirm_yes","confirm_no"]:
			var formation: Array = pending_formation
			var acknowledged_quote: String = pending_message
			pending_formation = []
			pending_message = ""
			if action=="confirm_yes":_commit(formation,acknowledged_quote)
		return
	if sim.finished and action not in ["restart","help"]:return
	if tower_preview_visible:
		if action=="tower_confirm":
			var error: String = sim.build_tower(0,tower_preview)
			tower_preview_visible=false
			if error.is_empty():
				_cancel_tower_placement()
				_show_tower_notice("已建造防御塔")
				_save_journal()
			else:
				_show_tower_notice(error)
		elif action=="tower_reselect":
			tower_preview_visible=false
		elif action=="build_tower" or action=="cancel_tower":
			_cancel_tower_placement()
		return
	if action=="cancel_tower":
		_cancel_tower_placement()
		queue_redraw()
		return
	if action in ["help","economy","clear","erase","move"] or action.begins_with("select:") or action.begins_with("cell:"):
		_cancel_tower_placement()
	if setup_open:
		if action.begins_with("setup"):
			_handle_setup(action)
		queue_redraw()
		return
	if action == "economy":
		economy_open = not economy_open
		queue_redraw()
		return
	if economy_open:
		var error := ""
		if action=="gas_add" or action=="gas_remove":
			error=sim.apply_action({"type":"gasworks","team":0,"count":int(sim.economy.gasworks[0])+(1 if action=="gas_add" else -1)})
		elif action=="exchange_gas":
			error=sim.apply_action({"type":"exchange_gas","team":0})
		if not error.is_empty(): _note(error)
		_save_journal()
		queue_redraw()
		return
	if action=="build_tower":
		_toggle_tower_placement()
		return
	if action=="upgrade_tower":
		var error: String = sim.upgrade_tower(0)
		if error.is_empty():
			_show_tower_notice("防御塔已升至 %d 级" % sim.tower_level(0))
			_save_journal()
		else:
			_show_tower_notice(error)
		return
	if action.begins_with("formation:"):
		if formation_panel.opened:formation_panel.handle_action(action)
		return
	if formation_panel.opened and action!="legacy_editor":return
	if action=="battle_layout":
		_cancel_tower_placement()
		_set_battle_expanded(true)
		formation_panel.open_panel()
	elif action=="legacy_editor":
		formation_panel.close_panel()
		_set_battle_expanded(false)
	elif action.begins_with("camera_"):
		var was_following := camera_follow
		camera_follow=false
		if action=="camera_all":
			camera_zoom=1.0
			camera_center=Vector2(float(sim.rules.world_width)*.5,float(sim.rules.world_height)*.5)
		elif action=="camera_close":_set_camera_scale(CLOSE_PIXELS_PER_CELL)
		elif action=="camera_in" or action=="camera_out":
			_set_camera_scale(_camera_scale()*(1.5 if action=="camera_in" else 1.0/1.5))
			camera_follow=was_following and not placing_tower
		elif action=="camera_home":
			camera_center=sim.layout_pos(0,"spawn")
			_set_camera_scale(CLOSE_PIXELS_PER_CELL)
		elif action=="camera_enemy":
			camera_center=sim.layout_pos(1,"spawn")
			_set_camera_scale(CLOSE_PIXELS_PER_CELL)
		elif action=="camera_middle":
			camera_center=Vector2(float(sim.rules.world_width)*.5,float(sim.rules.world_height)*.5)
			_set_camera_scale(CLOSE_PIXELS_PER_CELL)
		elif action=="camera_combat":
			# 选址时允许定位一次，但不能自动移动玩家的落塔视野。
			camera_follow=not was_following and not placing_tower
			if not was_following:
				camera_center=_frontline_point()
				_set_camera_scale(CLOSE_PIXELS_PER_CELL)
	elif action == "help":
		help_open = not help_open
	elif action == "volume":
		volume = 0.0 if volume >= 0.99 else minf(1.0, volume + 0.2)
		speaker.volume_db = linear_to_db(maxf(volume,0.001))
		_save_settings()
	elif action == "start":
		if not started:
			started=true
			_set_battle_expanded(true)
			_set_camera_scale(CLOSE_PIXELS_PER_CELL)
			camera_follow=true
		else:
			paused=not paused
	elif action == "restart":
		_new_match()
		setup_open = true
	elif not sim.finished:
		if action == "units_prev" or action == "units_next":
			var page_count := ceili(float(_shop_kinds().size()) / UNITS_PER_PAGE)
			unit_page = posmod(unit_page + (1 if action == "units_next" else -1),page_count)
		elif action.begins_with("select:"):
			var kind := action.get_slice(":",1)
			var index: int = _shop_kinds().find(kind)
			if index >= 0:
				selected = kind
				unit_page = index / UNITS_PER_PAGE
			move_source = -1
		elif action == "erase" or action == "move":
			selected=action
			move_source=-1
		elif action == "clear":
			_commit([])
		elif action.begins_with("cell:"):
			_edit_cell(int(action.get_slice(":",1)))
	queue_redraw()

## 将编辑后的阵容送入统一校验入口。合法才保存，不合法则保留旧阵容并提示。
## 移除出过场的组需确认，只有尚未出场的进化费可退。
func _commit(formation: Array, acknowledged_quote: String = "") -> void:
	var wanted: Dictionary = {}
	for slot in formation:
		wanted[int(slot.cell)] = slot.kind
	var removed := 0
	var deployed_removed := 0
	var refund_parts := {"minerals":0,"gas":0,"cores":0}
	for slot in sim.formations[0]:
		if wanted.get(int(slot.cell), "") == slot.kind:continue
		removed+=1
		if bool(slot.deployed):
			deployed_removed+=1
		else:
			var price: Dictionary = sim.refund_resources(0,slot.cell)
			for key in refund_parts:refund_parts[key]+=int(price[key])
	if deployed_removed > 0:
		var refund := formation_panel._resource_text(refund_parts)
		var current_quote := "是否确认移除 %d 组部队？" % removed
		if refund_parts.values().any(func(amount):return int(amount)>0):current_quote += " 未出场组退 " + refund
		if current_quote != acknowledged_quote:
			pending_formation = formation
			pending_message = current_quote
			return
	var error: String = sim.submit_formation(0, formation)
	if error != "":
		_note(error)
	elif removed > 0:
		formation_panel.clear_explicit_selection()
		_save_journal()

## 在阵容副本上执行放置、替换、删除或移动，再提交校验。
## 移动分两次点击：第一次记住来源格，第二次移到空格或与已有单位交换。
func _edit_cell(cell: int) -> void:
	# 先改副本；若最后超预算被拒绝，原阵容仍然保持完整。
	var formation: Array = sim.formations[0].duplicate(true)
	var index := -1
	for i in range(formation.size()):
		if int(formation[i].cell) == cell:
			index=i
	if selected=="move":
		if move_source<0:
			if index>=0:
				move_source=cell
		else:
			var error: String = sim.move(0, move_source, cell)
			move_source=-1
			if error != "":
				_note(error)
		return
	if index>=0:
		formation.remove_at(index)
	if selected!="erase":
		formation.append({"kind":selected,"cell":cell})
	_commit(formation)
