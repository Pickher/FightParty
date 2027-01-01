# 中文导读：游戏入口，负责界面、输入、本地对局调度和存档。战斗规则在 battle_sim.gd。
# Control 是 2D 界面节点。_ready / _process / _draw 等以下划线开头的回调由 Godot 自动调用。
# 对局按钮由 handle_action 分发，布局见 battle_hud.gd，配兵见 formation_panel.gd。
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
const TideGround = preload("res://scripts/visuals/tide_ground.gd")
const Frontier = preload("res://scripts/frontier.gd")
const BattleView = preload("res://scripts/battle_view.gd")
const BattleHud = preload("res://scripts/battle_hud.gd")
const BattleGuide = preload("res://scripts/battle_guide.gd")
var hud := BattleHud.new(self)
const Menu = preload("res://scripts/main_menu.gd")
const Page = Menu.Page
var menu := Menu.new()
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
const INK := BattleHud.ICE
const MUTED := Color("a0bacc")
const MINT := BattleHud.CYAN
const CORAL := Color("ff826b")
const PANEL := Color("0c2031")
const SHIELD := Color("6fb6ff")
const FONT = preload("res://assets/NotoSansSC.ttf")
var sim = Sim.new(42, {"frontier":true})
var saved_formation_preset: Array = []
var ai = AI.new(42, sim.races[1])
# selected 是当前选中的兵种 ID，也可能是 erase（删除）或 move（移动）工具。
var selected := ""
const UNITS_PER_PAGE := 6
var unit_page := 0
# 移动模式第一次点击的来源格；-1 表示还没选来源。
var move_source := -1
var started := false
var paused := false
var backgrounded := false
var help_open := false
var economy_open := false
var force_tab := false
var debug_open := false
var debug_message := ""
var placing_tower := false
var tower_preview := Vector2.ZERO
var tower_preview_visible := false
var dialog_press := ""
var tower_notice := ""
var tower_notice_until := 0.0
# 累计还没有交给模拟器处理的真实时间，单位为秒。
var accumulator := 0.0
# 每次重绘重新生成的按钮点击区域。effects 保存短暂视觉特效，ttl 表示剩余显示秒数。
var buttons: Array = []
var effects: Array = []
var messages: Array = ["打开「部队配置」招募部队。"]
var volume := 0.4
var show_fps := true
var menu_motion := true
var fullscreen := false
var speaker := AudioStreamPlayer.new()
var journal_error := false
var elapsed_ui := 0.0
# 取消已出场单位不退款，需要二次确认；确认前把目标阵容暂存在这里。pending_message 为空表示没有待确认操作。
var pending_formation: Array = []
var pending_message := ""
# 开局设置弹窗：每局开始前选择，双方使用同一份设置；字段与选项来自 rules.setup_options。
var setup_open: bool:
	get: return menu.page == Page.SETUP
var match_settings: Dictionary = {}
# 玩家选了“自定义”的字段；自定义时显示 −/+ 步进。
var custom_fields: Dictionary = {}
# 选择与最终抽取分开保存。随机选项下次开局仍然随机，战报固定记录实际结果。
var race_choices: Array = sim.rules.race_setup.recommended.duplicate()
var force_choices: Array = sim.rules.force_setup.recommended.duplicate()
var race_rng := RandomNumberGenerator.new()
var race_info: Dictionary = Catalog.races(true)
var faction_ids: Array = race_info.keys()
var force_info: Dictionary = sim.force_info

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
	return Rect2(18,138,1404,646 if battle_expanded else 360)

func _ui_scale() -> float:
	return minf(size.x/DESIGN_SIZE.x,size.y/DESIGN_SIZE.y)

func _ui_origin() -> Vector2:
	return (size-DESIGN_SIZE*_ui_scale())*0.5

func _design_point(point: Vector2) -> Vector2:
	return (point-_ui_origin())/maxf(_ui_scale(),0.001)

func _reset_pointer(preserve_touch: bool = false) -> void:
	dialog_press=""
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
	battle_viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(battle_viewport)
	var renderer=BattleView.new()
	renderer.game=self
	battle_viewport.add_child(renderer)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(speaker)
	race_rng.randomize()
	_make_sound()
	get_tree().quit_on_go_back = false
	_load_settings()
	menu.game = self
	add_child(menu)
	_show_page(Page.HOME)

## 战前界面接管输入，关闭后台战场渲染。离开确认时只保留战场最后一帧。
func _show_page(page: Menu.Page, focus_action := "") -> void:
	var battle := page == Page.BATTLE
	battle_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if battle else SubViewport.UPDATE_DISABLED
	battle_viewport.process_mode = Node.PROCESS_MODE_INHERIT if battle else Node.PROCESS_MODE_DISABLED
	if medivac_visual.viewport != null and not battle:
		medivac_visual.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_invalidate_interaction()
	if page == Page.HOME:
		started = false
		paused = false
		_cancel_tower_placement()
	menu.show_page(page,focus_action)
	queue_redraw()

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
	overrides.frontier = true
	overrides.races = Frontier.resolve(race_choices, faction_ids, true, race_rng)
	overrides.forces = Frontier.resolve(force_choices, force_info.keys(), false, race_rng)
	sim = Sim.new(42, overrides)
	if medivac_visual!=null:medivac_visual.reset()
	formation_panel.reset()
	hellion_visual.reset()
	_set_battle_expanded(true)
	_set_camera_scale(CLOSE_PIXELS_PER_CELL)
	camera_follow=false
	combat_focus_tick=-1000
	economy_open=false
	force_tab = false
	debug_open=false
	debug_message=""
	placing_tower=false
	tower_preview_visible=false
	tower_notice=""
	# 开局同时看见基地和出兵点，开战后沿用原来的前线追踪。
	camera_center=sim.base_pos(0).lerp(sim.layout_pos(0,"spawn"),0.52)+Vector2(3,0)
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
	messages = ["%s每波增援  %s" % [force_info[sim.forces[0]].name, force_info[sim.forces[0]].description]]
	pending_formation = []
	pending_message = ""
	help_open = false
	unit_page = maxi(0,_shop_kinds().find(selected)) / UNITS_PER_PAGE
	move_source = -1
	journal_error = false
	_invalidate_interaction()
	queue_redraw()

func _race_name(race: String) -> String:
	return str(race_info[race].name) if race_info.has(race) else "随机"

func _valid_force_choice(choice: String) -> bool:
	return force_info.has(choice) or (choice == "random" and force_info.size() > 1)

## 读取界面偏好、音量和开局参数。保存的阵容由玩家手动载入。
func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load("user://settings.cfg") == OK:
		volume = clampf(float(config.get_value("audio","volume",0.4)), 0.0, 1.0)
		show_fps = config.get_value("display","show_fps",true) == true
		menu_motion = config.get_value("display","menu_motion",true) == true
		if config.get_value("display","fullscreen",false) == true:
			_set_fullscreen(true)
	speaker.volume_linear = volume
	match_settings = _recommended_settings()
	custom_fields.clear()
	var options: Dictionary = sim.rules.setup_options
	for field in options:
		var value = config.get_value("frontier", field, match_settings[field])
		if (value is int or value is float) and value >= options[field].min and value <= options[field].max:
			match_settings[field] = int(value)
			# JSON 数值是浮点数，存档是整数。统一比较，避免推荐值被当成自定义。
			if not options[field].choices.any(func(choice): return int(choice) == int(value)):
				custom_fields[field] = true
	race_choices = sim.rules.race_setup.recommended.duplicate()
	force_choices = sim.rules.force_setup.recommended.duplicate()
	for index in range(2):
		var faction = config.get_value("frontier", "faction_%d" % index, race_choices[index])
		var force = config.get_value("frontier", "force_%d" % index, force_choices[index])
		if faction is String and (faction_ids.has(faction) or faction == "random"):
			race_choices[index] = faction
		if force is String and _valid_force_choice(force):
			force_choices[index] = force
	if race_choices[0] == race_choices[1]:
		race_choices[1] = "random"

func _set_fullscreen(enabled: bool) -> void:
	if OS.has_feature("mobile") or DisplayServer.get_name() == "headless":
		return
	fullscreen = enabled
	get_window().mode = Window.MODE_FULLSCREEN if enabled else Window.MODE_WINDOWED

## 只改显示和音效，避免在主页用空阵容覆盖玩家的兵营。
func _save_preferences() -> void:
	var config := ConfigFile.new()
	var error := config.load("user://settings.cfg")
	if error != OK and error != ERR_FILE_NOT_FOUND:
		menu.save_error = true
		return
	config.set_value("audio","volume",volume)
	config.set_value("display","show_fps",show_fps)
	config.set_value("display","menu_motion",menu_motion)
	config.set_value("display","fullscreen",fullscreen)
	menu.save_error = config.save("user://settings.cfg") != OK

## 每个设置字段的推荐值。
func _recommended_settings() -> Dictionary:
	var result: Dictionary = {}
	var options: Dictionary = sim.rules.setup_options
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
	probe.debug_unlimited_minerals=sim.debug_unlimited_minerals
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
	for field in match_settings:
		config.set_value("frontier",field,match_settings[field])
	for index in range(2):
		config.set_value("frontier","faction_%d" % index,race_choices[index])
		config.set_value("frontier","force_%d" % index,force_choices[index])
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
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		_go_back()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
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
	if menu.page != Page.BATTLE:
		return
	elapsed_ui += delta
	if started and not paused and not backgrounded and not help_open and not economy_open and not debug_open and not sim.finished:
		# 每帧最多积累 0.25 秒，防止卡顿后瞬间补算过多步。当前节拍固定 20 Hz。
		# 如果修改 rules.json 的 tick_rate，必须同步这里的 0.05 和下面插值、时间显示等计算。
		accumulator += minf(delta, 0.25)
		while accumulator >= 0.05:
			accumulator -= 0.05
			advance_tick()
	desktop_camera.update(self,delta,_desktop_camera_allowed())
	if camera_follow and not placing_tower and not paused and not backgrounded and not _navigation_blocked():
		camera_center=_camera_rect().get_center().lerp(_frontline_point(),1.0-exp(-minf(delta,0.25)*6.0))
	if not paused and not backgrounded and not help_open and not economy_open and not debug_open:
		rifle_visual.update(delta)
	if formation_panel.opened:
		formation_panel.update_line_preview()
	for effect in effects:
		effect.ttl -= delta
	effects = effects.filter(func(e): return e.ttl > 0)
	queue_redraw()

## 推进战斗一步并消费事件；显示攻击、更新波次战报，以及让 AI 计划下一波。
## AI 只拿到玩家刚刚出兵的公开阵容，不拿到玩家正在修改的下一波。
func advance_tick() -> void:
	var hellion_waves: Array = hellion_visual.before_step(sim)
	var rifle_before: Dictionary = {}
	for unit in sim.units:
		if RifleVisual.supports(unit.kind):
			rifle_before[unit.id] = unit.duplicate()
			rifle_before[unit.id]["body_radius"] = sim.body_radius(unit)
	rifle_visual.observe(sim.units)
	var aircraft_before: Dictionary = medivac_visual.before_tick() if medivac_visual!=null else {}
	var tick_events: Array = sim.step()
	var lance_segments: Dictionary = medivac_visual.events(tick_events,aircraft_before) if medivac_visual != null else {}
	# 新出场单位也可接收本步动画事件，同时保留刚死亡单位的姿态供死亡动画使用。
	rifle_visual.observe(sim.units, false)
	for unit in sim.units:
		if RifleVisual.supports(unit.kind) and not rifle_before.has(unit.id):
			rifle_before[unit.id] = unit.duplicate()
			rifle_before[unit.id]["body_radius"] = sim.body_radius(unit)
	var line_sources: Dictionary = hellion_visual.observe_step(self, hellion_waves, tick_events)
	line_sources.merge(lance_segments)
	if not line_sources.is_empty():
		# Add renderer ownership only to a private copy of the event list.
		tick_events = tick_events.duplicate()
		for index in line_sources:
			var line: Dictionary = tick_events[index].duplicate()
			line["colossus_source" if line.kind == "colossus" else "hellion_source"] = line_sources[index]
			tick_events[index] = line
	# 每步一次建立步初快照索引，攻击事件仅检查附近使用步枪图集的单位。
	rifle_visual.prepare_events(rifle_before, sim.units)
	var shop_due := false
	var journal_due := false
	for event in tick_events:
		rifle_visual.event(event, rifle_before, sim.units, sim.revealed)
		if medivac_visual != null:
			if event.type in ["attack", "chain", "area_impact"] and medivac_visual.swarm_units.owns_effect(event):
				continue
			if event.type in ["attack", "cone_attack", "area_impact", "mobility"] and medivac_visual.heavy_ground.owns_effect(event):
				continue
			if event.type == "attack" and medivac_visual.summons.owns_effect(event):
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
		if event.type == "cone_attack":
			event.ttl = Medivac3D.HellbatMechLayer.FLAME_DURATION if event.kind == "hellbat_mech" else 0.16
			effects.append(event)
		elif event.type in ["attack", "heal", "line_attack", "yamato", "chain", "mobility", "area_impact", "snipe_impact", "point_defense_intercept"]:
			event.ttl = 0.5 if event.type == "yamato" else (0.24 if event.type == "line_attack" else 0.16)
			effects.append(event)
		elif event.type == "wave":
			_note("第 %d 波 · 我方 %d 组 + %s援军 · %s井" % [sim.wave,sim.last_formations[0].size(),force_info[sim.forces[0]].name,"北" if sim.economy.tide_site==0 else "南"])
			shop_due = true
			journal_due = true
			if volume > 0:
				speaker.play()
		elif event.type == "income":
			shop_due = true
		elif event.type == "center_captured":
			_note("%s占领%s井 · 每%d秒额外 +%d 矿" % ["我方" if event.team==0 else "敌方","北" if sim.economy.tide_site==0 else "南",sim.rules.economy.income_seconds,sim.rules.economy.center_bonus])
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
				_note("%s宝库被摧毁" % side if event.get("debug_restored",false) else "%s宝库被摧毁 · %s +%d 矿" % [side,"敌方" if event.team == 0 else "我方",sim.rules.economy.outpost_minerals])
			else:
				_note("%s%s被摧毁" % [side,names.get(event.kind,"建筑")])
		elif event.type == "revealed":
			shop_due = true
			_note("首次交战 · 敌方 %s / %s" % [_race_name(sim.races[1]),force_info[sim.forces[1]].name])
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
			if volume > 0:
				speaker.play()
	rifle_visual.sync_recovery(sim.assimilation.corpses)
	_remember_combat(tick_events)
	if shop_due and not sim.finished:
		_ai_shop()
	if journal_due:
		_save_journal()
	rifle_visual.observe(sim.units)

## 从本方钱包和公开波次重新规划。订单失败时排除失败项，用已经成交后的真实余额重算一次。
func _ai_shop() -> void:
	var income: Dictionary = sim.economy.recruitment_income(sim.wave, sim.next_wave_tick,
			sim.wave_ticks(), sim.rules.tick_rate, sim.rules.wave_limit)
	var ctx := {
		"enemy_public": sim.revealed, "last_enemy": sim.visible_enemy_formation(1),
		"own_roster": sim.formations[1], "waves_remaining": int(sim.rules.wave_limit) - sim.wave,
		"own_tower": {"level": sim.tower_level(1), "cooldown": sim.tower_cooldown_left(1),
				"upgrade_cost": sim.tower_upgrade_cost(1)},
		"future_minerals": income.minerals,
		"wait_budget": 30 * sim.economy.base_income(sim.wave), "blocked": []
	}
	for attempt in range(2):
		ctx.wallet = sim.wallet(1)
		var plan: Dictionary = ai.plan_turn(ctx)
		if _execute_ai_plan(plan, ctx):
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

## 将最新提示放在消息列表最前面，最多保留五条；界面显示最新一条。
func _note(message: String) -> void:
	messages.push_front(message)
	if messages.size() > 5:
		messages.pop_back()

## 绘制一行文字。pos 是文字基线位置，font_size 是字号，color 是颜色。
func _text(pos: Vector2, message: String, font_size: int = 20, color: Color = INK) -> void:
	draw_string(FONT, pos, message, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

## 对局中的弹层、列表与按钮共用同一套切角和悬停样式。
func _panel(rect: Rect2, color: Color = PANEL, border: Color = BattleHud.LINE, cut: int = 12) -> void:
	hud.plate(rect,color,color.darkened(0.22),border,cut)

func _button(rect: Rect2, label: String, action: String, active: bool = false) -> void:
	hud.button(rect,label,action,active)

## 按 1440×900 的设计坐标绘制整屏，再缩放到当前窗口尺寸。
## 这一步只表现数据；不要把扣血、出兵等游戏规则写进这里。
func _draw() -> void:
	if not is_node_ready() or menu.page not in [Page.BATTLE,Page.LEAVE]:
		return
	# 全界面等比缩放并留边；手机宽屏不会把世界格或小地图拉成矩形。
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
	draw_rect(Rect2(Vector2.ZERO,size),Color("050c16"))
	draw_set_transform(_ui_origin(),0,Vector2.ONE*_ui_scale())
	buttons.clear()
	hud.header()
	if formation_panel.opened:
		formation_panel.draw()
	else:
		var rect := _battle_rect()
		if battle_viewport!=null:
			draw_texture_rect(battle_viewport.get_texture(),rect,false)
		hud.field(rect)
		if not battle_expanded:_draw_editor()
	hud.footer()
	if tower_preview_visible:_draw_tower_confirm()
	if not tower_notice.is_empty() and elapsed_ui<tower_notice_until:
		var toast := Rect2(410,862,580,36)
		_panel(toast,PANEL,Color("526579"),7)
		draw_string(FONT,toast.position+Vector2(0,25),tower_notice,HORIZONTAL_ALIGNMENT_CENTER,toast.size.x,18,INK)
	if sim.finished:
		_draw_result()
	if pending_message != "":
		_draw_confirm()
	if help_open:
		BattleGuide.draw_help(self)
	if economy_open:
		if force_tab:BattleGuide.draw_force(self)
		else:BattleGuide.draw_economy(self)
	if debug_open:
		BattleGuide.draw_debug(self)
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
	return Rect2(rect.end-Vector2(258,186),Vector2(242,170))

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
	_panel(panel,Color("0a1c2df5"),Color("6692ad"),9)
	draw_circle(panel.position+Vector2(15,15),3.5,MINT)
	_text(panel.position+Vector2(26,20),"小地图",15,INK)
	_text(panel.position+Vector2(173,20),"点按定位",14,MUTED)
	TideGround.draw_minimap(self,field,sim)
	hud.brackets(field,Color("9eb4bf"),8)
	var middle: Vector2 = _minimap_point(Vector2(float(sim.rules.world_width)*0.5,0))
	draw_line(middle,middle+Vector2(0,field.size.y),Color("3a5969"),1)
	if placing_tower:draw_rect(Rect2(field.position,Vector2(field.size.x*0.5,field.size.y)),Color(MINT,0.12))
	for unit in sim.units:
		if float(unit.hp)<=0 or not sim.is_visible_to(0, unit):continue
		# 未公开敌军一律同色同形，不显示兵种、空地、建筑类别或生命。
		var color: Color = MINT if int(unit.team)==0 else (Color("87929d") if _hidden_team(int(unit.team)) else CORAL)
		var point: Vector2 = _minimap_point(unit.pos).clamp(field.position+Vector2.ONE*2,field.end-Vector2.ONE*2)
		draw_circle(point,1.7,color)
	for team in range(2):
		var point := _minimap_point(sim.base_pos(team))
		draw_rect(Rect2(point-Vector2(3,3),Vector2(6,6)),MINT if team==0 else CORAL)
	var center_color: Color = MUTED if sim.economy.center_owner<0 else (MINT if sim.economy.center_owner==0 else CORAL)
	draw_circle(_minimap_point(sim.economy.center_pos()),2.5,center_color)
	var world := Rect2(Vector2.ZERO,Vector2(float(sim.rules.world_width),float(sim.rules.world_height)))
	var visible := _camera_rect().intersection(world)
	var viewport_box := Rect2(_minimap_point(visible.position),visible.size*field.size/world.size)
	draw_rect(viewport_box,Color(MINT,0.15))
	draw_rect(viewport_box,INK,false,1.5)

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
	if RifleVisual.supports(kind):
		rifle_visual.draw_frame(self,p,"idle",0,rifle_visual.clock,radius*2.0*RifleVisual.frame_scale(kind),kind)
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
	_text(Vector2(968,603),"兵营 %d · 可用 %s" % [cost,"无限" if sim.debug_unlimited_minerals else str(sim.minerals[0])],17,MINT)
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
		_text(Vector2(1226,658),"阵营与势力未知",14,MUTED)
	else:
		_text(Vector2(1226,632),"%s · %s" % [_race_name(sim.races[1]),force_info[sim.forces[1]].name],15,_race_color(str(sim.races[1])))
		if counts.is_empty():
			_text(Vector2(1226,654),"上波只有势力增援",14,MUTED)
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
	_panel(rect, Color("214a62") if active else Color("17293c"), MINT if active else Color("304358"), 5)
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
		var detail := "另需%d灵核" % int(price.cores) if int(price.cores) > 0 else str(stats.role).get_slice("·",0).strip_edges()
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

## 根据 sim.winner 显示结算结果及重开按钮；不在界面里重新决定胜负。
func _draw_result() -> void:
	var tint: Color = CORAL if sim.winner==1 else (BattleHud.GOLD if sim.winner==0 else MINT)
	var title := "战线突破 · 胜利" if sim.winner==0 else ("基地失守 · 失败" if sim.winner==1 else "势均力敌 · 平局")
	buttons.clear()
	draw_rect(Rect2(0,0,1440,900),Color("010913ca"))
	_panel(Rect2(332,208,776,484),PANEL,Color("53819d"),25)
	draw_rect(Rect2(659,206,122,4),tint)
	hud.center_text(Rect2(362,238,716,68),title,38,tint,true)
	var seconds: int = sim.tick/int(sim.rules.tick_rate)
	hud.center_text(Rect2(362,310,716,40),"完成 %d 波出兵   /   战斗时间  %02d:%02d" % [sim.wave,seconds/60,seconds%60],19,MUTED)
	draw_rect(Rect2(376,380,688,106),Color("071726"))
	var labels := ["我方基地","敌方基地","击破","损失"]
	var values := [sim.bases[0],sim.bases[1],sim.kills[0],sim.losses[0]]
	for i in 4:
		var x := 376+i*172
		if i>0:draw_line(Vector2(x,400),Vector2(x,466),BattleHud.LINE)
		hud.center_text(Rect2(x,392,172,34),labels[i],18,MUTED)
		hud.center_text(Rect2(x,424,172,50),str(int(values[i])),27,MINT if i%2==0 else CORAL)
	hud.center_text(Rect2(376,510,688,38),"战报保存失败，请检查磁盘空间。" if journal_error else "战报已保存，可用于复现配兵与战斗过程。",18,CORAL if journal_error else MUTED)
	hud.button(Rect2(376,586,284,60),"调整阵容，再来一局","restart",false,"play",true,20)
	_button(Rect2(682,586,186,60),"查看玩法说明","help")
	_button(Rect2(890,586,174,60),"返回主页","menu_home")

## 处理开局设置弹层的按钮；确认后按新设置重建对局。
func _handle_setup(action: String) -> void:
	var options: Dictionary = sim.rules.setup_options
	var parts: PackedStringArray = action.split(":")
	if parts[0] == "setup_reset":
		match_settings = _recommended_settings()
		custom_fields.clear()
		race_choices = sim.rules.race_setup.recommended.duplicate()
		force_choices = sim.rules.force_setup.recommended.duplicate()
	elif parts[0] == "setup_race" and parts.size() == 3:
		var team := int(parts[1])
		if team not in [0, 1]:return
		if parts[2] == "random" or (parts[2] in faction_ids and parts[2] != race_choices[1-team]):
			race_choices[team] = parts[2]
		else:return
	elif parts[0] == "setup_force" and parts.size() == 3:
		if int(parts[1]) in [0, 1] and _valid_force_choice(parts[2]):
			force_choices[int(parts[1])] = parts[2]
	elif parts[0] == "setup_confirm":
		_new_match()
		_show_page(Page.BATTLE)
		_save_settings()
		return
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

	menu.show_page(Page.SETUP,action)

## 取消已出场单位的二次确认弹层；清空底层点击区域，只保留确认与取消。
func _draw_confirm() -> void:
	draw_rect(Rect2(0,0,1440,900),Color(0,0,0,0.7))
	_panel(Rect2(420,300,600,220),PANEL,CORAL)
	buttons.clear()
	_text(Vector2(460,360),pending_message,22,INK)
	_text(Vector2(460,390),"已出场的组不会退款，移除后无法恢复。",17,MUTED)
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
	var label := "建造防御塔  %d矿" % cost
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
	var tint := MUTED if action.is_empty() or seconds>0 or (not placing_tower and sim.wallet(0).minerals<cost) else MINT
	hud.button_skin(rect,placing_tower,false,not action.is_empty())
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
	return menu.page != Page.BATTLE or help_open or economy_open or debug_open or formation_panel.opened or pending_message!="" or tower_preview_visible or sim.finished

func _tower_pointer_allowed(point: Vector2) -> bool:
	return _battle_rect().has_point(point) and not _minimap_panel().has_point(point) and point.y>=_battle_rect().position.y+38

func _cancel_tower_placement() -> void:
	placing_tower=false
	tower_preview_visible=false
	_reset_pointer()

## 确认框也在松开时触发，避免从按钮上开始滑动时意外扣矿。
func _dialog_input(event: InputEvent) -> void:
	if not interaction_ready or event.is_canceled():
		dialog_press=""
		return
	if event is InputEventMouseMotion:
		if tower_press_origin.distance_to(_design_point(event.position))>=TOWER_TAP_SLOP:
			dialog_press=""
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		var point := _design_point(event.position)
		var action := ""
		for button in buttons:
			if button.rect.has_point(point):
				action=button.action
				break
		if event.pressed:
			dialog_press=action
			tower_press_origin=point
		else:
			var activate := not action.is_empty() and action==dialog_press and tower_press_origin.distance_to(point)<TOWER_TAP_SLOP
			dialog_press=""
			if activate:handle_action(action)

func _gui_input(event: InputEvent) -> void:
	if menu.page != Page.BATTLE:
		return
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
	if tower_preview_visible or debug_open or force_tab:
		_dialog_input(event)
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

func _go_back() -> void:
	if menu.page != Page.BATTLE:
		handle_action("menu_exit" if menu.page == Page.HOME else "menu_back")
	elif debug_open:
		handle_action("debug")
	elif tower_preview_visible:
		handle_action("tower_reselect")
	elif pending_message != "":
		handle_action("confirm_no")
	elif formation_panel.opened and not help_open and not economy_open:
		if formation_panel.dragging or formation_panel.desktop_input.button!=0:
			_reset_pointer()
			_note("已取消本次布置或选择。")
		else:
			handle_action("formation:close")
	else:
		handle_action("cancel_tower" if placing_tower else ("economy" if economy_open else "help"))

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_go_back()
		get_viewport().set_input_as_handled()
		return
	if menu.page != Page.BATTLE:
		return
	if event is InputEventKey and desktop_camera.key(event,_desktop_camera_allowed()):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE and not _navigation_blocked():
			handle_action("start")

func _handle_option(action: String) -> void:
	var value := action.get_slice(":",1).to_int()
	match action.get_slice(":",0):
		"option_volume":
			volume = clampf(value/100.0,0,1)
			menu.slider.set_value_no_signal(roundi(volume*100))
		"option_fps": show_fps = value == 1
		"option_motion": menu_motion = value == 1
		"option_fullscreen": _set_fullscreen(value == 1)
		"option_reset":
			volume = 0.4
			show_fps = true
			menu_motion = true
			_set_fullscreen(false)
		_: return
	speaker.volume_linear = volume
	_save_preferences()
	if action.begins_with("option_volume:"):
		menu.queue_redraw()
	else:
		menu.show_page(Page.OPTIONS,action)

func _handle_menu(action: String) -> void:
	match menu.page:
		Page.HOME:
			match action:
				"menu_start": _show_page(Page.SETUP)
				"menu_options": _show_page(Page.OPTIONS)
				"menu_exit": _show_page(Page.EXIT)
		Page.OPTIONS:
			if action == "menu_back":
				_show_page(Page.HOME,"menu_options")
			elif action.begins_with("option_"):
				_handle_option(action)
		Page.SETUP:
			if action == "menu_back":
				_load_settings()
				_show_page(Page.HOME)
			elif action == "faction_preview":
				_show_page(Page.FACTION_PREVIEW)
			elif action.begins_with("setup_"):
				_handle_setup(action)
		Page.FACTION_PREVIEW:
			if action == "menu_back":
				_show_page(Page.SETUP,"faction_preview")
		Page.EXIT:
			if action == "menu_back":
				_show_page(Page.HOME,"menu_exit")
			elif action == "menu_quit":
				get_tree().quit()
		Page.LEAVE:
			if action == "menu_back":
				_show_page(Page.BATTLE)
			elif action == "menu_leave":
				_show_page(Page.HOME)

## 只在调试面板内接受指令。暂停和开局准备时也可立即执行，不推进模拟时钟。
func _debug_action(action: String) -> void:
	match action:
		"debug":
			debug_open = false
			return
		"debug_minerals":
			sim.debug_set_minerals(not sim.debug_unlimited_minerals)
			debug_message = "我方无限晶体矿已开启" if sim.debug_unlimited_minerals else "已恢复实际余额，现有 %d 矿" % sim.minerals[0]
		"debug_transport":
			var error: String = sim.debug_transport()
			debug_message = "防卫运输机已派出，可点「我方立即出兵」配合运兵" if error.is_empty() else error
		"debug_breaker":
			var error: String = sim.debug_breaker()
			debug_message = "我方已派出 1 辆破阵战车，仅本次生效" if error.is_empty() else error
		"debug_medic":
			var error: String = sim.debug_medic()
			debug_message = "我方已派出 1 名阵地医疗兵，仅本次生效" if error.is_empty() else error
		"debug_flak":
			var error: String = sim.debug_flak()
			debug_message = "我方已派出 1 组攻坚小队，仅本次生效" if error.is_empty() else error
		"debug_star":
			var error: String = sim.debug_star()
			debug_message = "我方已派出 1 艘远征之星，仅本次生效" if error.is_empty() else error
		"debug_mudbeast":
			var error: String = sim.debug_mudbeast()
			debug_message = "我方已派出 1 只蚀泥兽，仅本次生效" if error.is_empty() else error
		"debug_infector":
			var error: String = sim.debug_infector()
			debug_message = "我方已派出 1 只感染者，仅本次生效" if error.is_empty() else error
		"debug_mudtongue":
			var error: String = sim.debug_mudtongue()
			debug_message = "我方已派出 1 只泥中舌，仅本次生效" if error.is_empty() else error
		"debug_mother":
			var error: String = sim.debug_mother()
			debug_message = "我方已派出 1 只同化之母，附带 1 只验尸官" if error.is_empty() else error
		"debug_bomb_rat":
			var error: String = sim.debug_bomb_rat()
			debug_message = "我方已派出 1 只爆鼠，仅本次生效" if error.is_empty() else error
		"debug_coroner":
			var error: String = sim.debug_coroner()
			debug_message = "我方已派出 1 只验尸官，仅本次生效" if error.is_empty() else error
		"debug_sprayer":
			var error: String = sim.debug_sprayer()
			debug_message = "我方已派出 1 只喷泥管虫，需在己方淤泥上对空喷射" if error.is_empty() else error
		"debug_firebike":
			var error: String = sim.debug_firebike()
			debug_message = "我方已派出 1 辆纵火狂徒，仅本次生效" if error.is_empty() else error
		"debug_both", "debug_ally", "debug_enemy":
			var team := -1 if action == "debug_both" else (0 if action == "debug_ally" else 1)
			var result: Array = sim.debug_spawn(team)
			if result.is_empty():
				debug_message = "兵营为空，请先在部队配置中招募。"
				return
			var counts: Array = result[0].counts
			debug_message = "我方增援 %d 个单位，敌方增援 %d 个单位" % counts
			var temporary: Array = result[0].temporary
			if not temporary.is_empty():
				var side := "双方" if temporary.size() == 2 else ("我方" if temporary[0] == 0 else "敌方")
				debug_message += "（%s临时编组）" % side
			rifle_visual.observe(sim.units)
		"debug_clear":
			var deaths: Array = sim.debug_clear_units()
			effects.clear()
			rifle_visual.reset()
			hellion_visual.reset()
			if medivac_visual != null:medivac_visual.reset()
			combat_focus_tick = -1000
			debug_message = "已清除 %d 个战场单位，兵营和建筑保留" % deaths.size()
		"debug_restore":
			sim.debug_restore_structures()
			debug_message = "双方基地和宝库已恢复，防御塔状态不变"
		_:
			return
	_save_journal()

## 把动作字符串分发到具体操作；例如 select:rifle 选择陆战队员，cell:5 编辑第 5 格。
## 绘制按钮和处理操作通过动作名连接，添加按钮时要在这里增加对应逻辑。
func handle_action(action: String) -> void:
	if menu.page != Page.BATTLE:
		_handle_menu(action)
		return
	# 即使同一帧连点，也不能使用切换前的布局或弹窗按钮。
	_invalidate_interaction()
	queue_redraw()
	if debug_open:
		_debug_action(action)
		return
	if help_open and action!="help":return
	if not pending_message.is_empty():
		if action in ["confirm_yes","confirm_no"]:
			var formation: Array = pending_formation
			var acknowledged_quote: String = pending_message
			pending_formation = []
			pending_message = ""
			if action=="confirm_yes":_commit(formation,acknowledged_quote)
		return
	if action=="menu_home" and not economy_open and not tower_preview_visible and not formation_panel.opened:
		_show_page(Page.HOME if sim.finished else Page.LEAVE)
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
	# 两页共用经济面板的暂停、返回键及镜头输入边界，只记录我方本局的策略偏好。
	if action == "force_panel" and not sim.forces.is_empty() and not formation_panel.opened:
		_cancel_tower_placement()
		economy_open = true
		force_tab = true
		return
	if force_tab and action != "economy":
		if action == "economy_panel":
			force_tab = false
		elif action.begins_with("force_mode:") and sim.wave < sim.rules.wave_limit:
			var mode := action.trim_prefix("force_mode:")
			if mode == sim.force_modes[0]:return
			var error: String = sim.set_force_strategy(0,mode)
			if error.is_empty():_save_journal()
			else:_note(error)
		return
	if action in ["help","economy","clear","erase","move"] or action.begins_with("select:") or action.begins_with("cell:"):
		_cancel_tower_placement()
	if action == "economy":
		economy_open = not economy_open
		force_tab = false
		queue_redraw()
		return
	if economy_open:
		return
	if action == "debug":
		_cancel_tower_placement()
		debug_open = true
		debug_message = ""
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
		speaker.volume_linear = volume
		_save_preferences()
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
		_show_page(Page.SETUP)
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
	var refund_parts: Dictionary = sim.economy.price()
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
