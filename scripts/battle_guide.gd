## 战场内的经济面板与指挥官手册。只展示模拟器状态，所有操作仍走主场景。
extends RefCounted

const GOLD := Color("ffc25f")
const LINE := Color("31536b")
const ForceStrategy = preload("res://scripts/force_strategy.gd")

static func _frame(game, title: String, subtitle: String, footer_y := 730) -> void:
	game.buttons.clear()
	game.draw_rect(Rect2(0,0,1440,900),Color("010913ca"))
	game._panel(Rect2(172,64,1096,772),game.PANEL,Color("5489a5"),24)
	game._text(Vector2(218,130),title,34,game.INK)
	game._text(Vector2(250+34*title.length(),126),subtitle,17,game.MINT)
	if game.sim.finished:
		game._text(Vector2(1134,126),"战斗结束",20,game.MUTED)
	else:
		for x in [1104,1114]:
			game.draw_rect(Rect2(x,109,5,18),GOLD)
		game._text(Vector2(1134,126),"计时暂停",20,GOLD)
	_rule(game,161)
	game.draw_rect(Rect2(218,159,84,4),GOLD)
	_rule(game,footer_y)

static func _rule(game, y: int) -> void:
	game.draw_line(Vector2(218,y),Vector2(1222,y),LINE,1.5)

## 游戏的基础收入按波次变化，两个面板共用同一份规则说明。
static func _income_tiers(rules: Dictionary) -> String:
	var stages := PackedStringArray()
	for tier in rules.economy.income_tiers:
		if tier.wave >= rules.wave_limit: break
		stages.append("%d 矿" % tier.minerals if tier.wave == 0 else "第 %d 波 %d 矿" % [tier.wave,tier.minerals])
	return "  →  ".join(stages)

static func draw_debug(game) -> void:
	_frame(game,"战场调试","DEBUG    关闭面板后恢复原计时状态。",660)
	var hud = game.hud
	var unlimited: bool = game.sim.debug_unlimited_minerals
	hud.plate(Rect2(218,186,1004,106),Color("103048"),Color("0b243a"),LINE)
	hud.resource_icon(Vector2(261,239),"minerals")
	game._text(Vector2(304,229),"无限晶体矿",25,game.INK)
	game._text(Vector2(304,265),"只免除我方矿物支出。当前实际余额 %d 矿。" % game.sim.minerals[0],17,game.MUTED)
	var toggle := Rect2(971,207,224,64)
	hud.button(toggle,"已开启  ·  点击关闭" if unlimited else "开启无限晶体矿","debug_minerals",unlimited,"",false,20)
	game._text(Vector2(218,342),"立即出兵",23,game.MINT)
	game._text(Vector2(352,341),"按当前编队增援，不影响正常波次和倒计时。",18,game.MUTED)
	for i in 3:
		var rect := Rect2(218 + i * 340,364,324,82)
		var tint: Color = [GOLD,game.MINT,game.CORAL][i]
		hud.button(rect,["双方立即出兵","我方立即出兵","对方立即出兵"][i],
				["debug_both","debug_ally","debug_enemy"][i],false,"",false,23)
		game.draw_rect(Rect2(rect.position.x+2,rect.position.y+18,4,46),tint)
	_rule(game,460)
	game._text(Vector2(218,495),"战场重置",23,game.MINT)
	hud.button(Rect2(218,512,492,66),"战场单位全部死亡","debug_clear",false,"",false,22)
	hud.button(Rect2(730,512,492,66),"回满双方宝库和基地","debug_restore",false,"",false,22)
	hud.center_text(Rect2(218,582,492,32),"保留建筑和永久兵营，清除场上部队和弹道",17,game.MUTED)
	hud.center_text(Rect2(730,582,492,32),"恢复基地防御层和宝库护盾，重建已毁宝库",17,game.MUTED)
	if not game.debug_message.is_empty():
		hud.center_text(Rect2(218,615,1004,40),game.debug_message,21,GOLD)
	else:
		hud.center_text(Rect2(218,615,1004,40),"可连续操作。增援包含势力兵，空兵营也能出兵。",17,game.MUTED)
	if not game.sim.forces.is_empty() and game.sim.forces[0] == "expedition":
		var kinds := ["breaker","transport","firebike","medic","flak","star"]
		for i in kinds.size():
			var unit_name: String = game.sim.catalog["expedition_" + kinds[i]].name
			var rect := Rect2(218 + 203 * (i % 5),674 + 76 * floori(i / 5.0),192,64)
			hud.button(rect,"我方派出" + unit_name,"debug_" + kinds[i],false,"",false,20)
	if game.sim.rules.get("frontier", false):
		hud.button(Rect2(421,750,192,64),"我方派出蚀泥兽","debug_mudbeast",false,"",false,20)
		hud.button(Rect2(624,750,192,64),"我方派出感染者","debug_infector",false,"",false,20)
		hud.button(Rect2(827,750,192,64),"我方派出泥中舌","debug_mudtongue",false,"",false,20)
	hud.button(Rect2(1030,750,192,64),"关闭面板","debug",false,"",true,22)

static func draw_economy(game) -> void:
	_frame(game,"潮汐枢纽","FIELD REPORT")
	var sim = game.sim
	var rules: Dictionary = sim.rules
	var config: Dictionary = rules.economy
	var amount: int = 0 if sim.economy.stopped(sim) else sim.economy.rates(0,sim.wave).minerals
	game.hud.resource_icon(Vector2(239,215),"minerals")
	game._text(Vector2(279,223),"我方收入    +%d 矿 / %d 秒" % [amount,config.income_seconds],24,game.MINT)
	game._text(Vector2(598,223),_income_tiers(rules)+"  →  第 %d 波停止" % rules.wave_limit,19,game.INK)
	_rule(game,262)
	var site := "北井" if sim.economy.tide_site == 0 else "南井"
	var status: String = ["争夺中","我方控制","敌方控制"][sim.economy.center_owner+1]
	if sim.wave == 0:status = "首波开放"
	if sim.economy.stopped(sim):status = "停止产出"
	game._text(Vector2(218,315),site+"   ·   "+status,26,GOLD)
	game._text(Vector2(572,313),"每 %d 波换井并重置归属。只有阵营兵可以占井。" % config.tide_period,20,game.INK)
	game._text(Vector2(218,362),"距离井心 %d 格内最近的阵营兵夺取控制权，每 %d 秒额外获得 %d 矿。" % [config.center_capture_radius,config.income_seconds,config.center_bonus],20,game.INK)
	game._text(Vector2(218,403),"摧毁敌方宝库一次性获得 %d 矿。击杀部队不产生额外收入。" % config.outpost_minerals,20,game.MUTED)
	for team in 2:
		var x := 218 + 513 * team
		var tint: Color = game.MINT if team == 0 else game.CORAL
		var box := Rect2(x,448,491,247)
		game.hud.plate(box,Color("103048"),Color("0b243a"),LINE)
		var visible: bool = team == 0 or sim.revealed
		var side := "我方" if team == 0 else "敌方"
		game._text(Vector2(x+24,495),side+"   /   "+(game._race_name(sim.races[team]) if visible else "未交战"),24,tint)
		if not visible:
			game._text(Vector2(x+24,560),"首次交战后公开阵营和势力。",20,game.MUTED)
			continue
		if sim.forces.is_empty():continue
		var force: Dictionary = game.force_info[sim.forces[team]]
		game._text(Vector2(x+24,548),force.name+"   ·   每波免费增援",21,GOLD)
		game._text(Vector2(x+24,599),force.description,23,game.INK)
		game._text(Vector2(x+24,656),force.flavor,19,game.MUTED)
	if not sim.forces.is_empty():
		game._text(Vector2(218,791),"势力兵不占兵营格，不受招募、退款和布阵影响。",19,game.MUTED)
		game.hud.button(Rect2(776,754,212,58),"势力策略","force_panel",false,"troops",false,21)
	game._button(Rect2(1014,754,208,58),"返回战场","economy",true)

static func draw_force(game) -> void:
	var sim = game.sim
	var hud = game.hud
	var force: Dictionary = game.force_info[sim.forces[0]]
	var selected: String = sim.force_modes[0]
	var final_wave: bool = sim.wave >= sim.rules.wave_limit
	_frame(game,"势力策略","我方  /  " + str(force.name))
	game._text(Vector2(218,214),"每波基础援军",21,game.MUTED)
	game._text(Vector2(380,215),force.description,23,game.INK)
	game._text(Vector2(956,214),"当前选择   " + str(ForceStrategy.LABELS[selected]),21,game.MINT)
	var y := 244
	for mode in ForceStrategy.LABELS:
		var rect := Rect2(218,y,1004,78)
		var active: bool = mode == selected
		var ink: Color = hud.button_skin(rect,active,false,not final_wave)
		if not final_wave:
			game.buttons.append({"rect":rect,"action":"force_mode:"+str(mode)})
		var center := Vector2(259,y+39)
		game.draw_arc(center,11,0,TAU,24,ink if active else game.MUTED,2,true)
		if active:game.draw_circle(center,6,ink)
		game._text(Vector2(296,y+48),ForceStrategy.LABELS[mode],24,ink)
		game._text(Vector2(467,y+47),ForceStrategy.DESCRIPTIONS[mode],21,game.INK if active else game.MUTED)
		y += 88
	var notice := "最终决战已开始，援军已全部出发。" if final_wave else "当前仅记录策略选择，援军仍按基础编组免费出兵。"
	hud.center_text(Rect2(218,680,1004,40),notice,20,GOLD)
	game._text(Vector2(218,791),"势力兵自动作战，无法单独招募或指挥。",19,game.MUTED)
	hud.button(Rect2(776,754,212,58),"经济概览","economy_panel",false,"economy",false,21)
	hud.button(Rect2(1014,754,208,58),"返回战场","economy",false,"",true,21)

static func _section(game, index: int, title: String, lines: Array) -> void:
	var y := 203 + (index-1)*141
	if index>1:
		_rule(game,y-42)
	game._text(Vector2(218,y),"%02d" % index,21,GOLD)
	game._text(Vector2(263,y),title,24,game.MINT)
	for i in lines.size():
		game._text(Vector2(421,y+i*34),lines[i],21,game.INK)

static func draw_help(game) -> void:
	_frame(game,"指挥官手册","FIELD MANUAL")
	var sim = game.sim
	var rules: Dictionary = sim.rules
	var config: Dictionary = rules.economy
	_section(game,1,"阵营与势力",[
		"阵营决定可招募的兵种，双方不能选同一阵营。势力可以相同。",
		"每波势力自动增援，不花矿，也不占兵营格。空兵营仍有援军。",
		"顶部「势力策略」可预选出兵倾向。交战后点「经济」查看敌方势力。"
	])
	_section(game,2,"招募布阵",[
		"在「部队配置」招募，选好人数后点放、拖线或一键排布。",
		"买下的编组每波出场，残兵继续作战。未出场的编组可全额退款。",
		"首波准备 %d 秒，之后每 %d 秒出兵。阵营兵和势力兵一起推进。" % [rules.first_wave_seconds,rules.wave_seconds]
	])
	_section(game,3,"潮汐争夺",[
		"首波开放北井，此后每 %d 波切换南北井。部队自动向当前井推进。" % config.tide_period,
		"派阵营兵抢占井心，每 %d 秒多获 %d 矿。势力兵只能掩护争夺。" % [config.income_seconds,config.center_bonus],
		"在己方半场花 %d 矿建塔。摧毁敌方宝库获得 %d 矿。" % [sim.catalog[sim.tower_kind(0)].cost,config.outpost_minerals]
	])
	_section(game,4,"交战与胜负",[
		"首次交战后公开上波阵容。观察敌方兵力，选择克制组合。",
		"摧毁敌方基地获胜。第 %d 波出场后停止出兵和收入。" % rules.wave_limit,
		"最终决战时，先失去全部可攻击部队的一方失败。"
	])
	game._text(Vector2(218,791),"打开「部队配置」时战斗和倒计时继续，手机切到后台会暂停。",20,game.MUTED)
	game._button(Rect2(1014,754,208,58),"明白了，返回","help",true)
