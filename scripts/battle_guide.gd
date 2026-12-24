## 战场内的经济面板与指挥官手册。只展示模拟器状态，所有操作仍走主场景。
extends RefCounted

const GOLD := Color("ffc25f")
const LINE := Color("31536b")

static func _frame(game, title: String, subtitle: String) -> void:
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
	_rule(game,730)

static func _rule(game, y: int) -> void:
	game.draw_line(Vector2(218,y),Vector2(1222,y),LINE,1.5)

## 游戏的基础收入按波次变化，两个面板共用同一份规则说明。
static func _income_tiers(rules: Dictionary) -> String:
	var stages := PackedStringArray()
	for tier in rules.economy.income_tiers:
		if tier.wave >= rules.wave_limit: break
		stages.append("%d 矿" % tier.minerals if tier.wave == 0 else "第 %d 波 %d 矿" % [tier.wave,tier.minerals])
	return "  →  ".join(stages)

static func _balance(game, x: int, icon: String, title: String, amount: int, rate: String) -> void:
	game.hud.resource_icon(Vector2(x+17,216),icon)
	game._text(Vector2(x+52,223),title,22,game.INK)
	var unlimited: bool = icon == "minerals" and game.sim.debug_unlimited_minerals
	game._text(Vector2(x+52,269),"无限" if unlimited else str(amount),31,GOLD if unlimited else game.INK)
	var tint: Color = game.MINT if icon=="minerals" else (game.hud.GREEN if icon=="gas" else game.hud.VIOLET)
	game._text(Vector2(x+172,265),rate,18,tint)

static func draw_debug(game) -> void:
	_frame(game,"战场调试","DEBUG")
	var hud = game.hud
	var unlimited: bool = game.sim.debug_unlimited_minerals
	hud.plate(Rect2(218,186,1004,106),Color("103048"),Color("0b243a"),LINE)
	hud.resource_icon(Vector2(261,239),"minerals")
	game._text(Vector2(304,229),"无限晶体矿",25,game.INK)
	game._text(Vector2(304,265),"仅我方生效，瓦斯和灵核照常消耗。当前实际余额 %d 矿。" % game.sim.minerals[0],17,game.MUTED)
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
	_rule(game,480)
	game._text(Vector2(218,527),"战场重置",23,game.MINT)
	hud.button(Rect2(218,550,492,75),"战场单位全部死亡","debug_clear",false,"",false,22)
	hud.button(Rect2(730,550,492,75),"回满双方宝库和基地","debug_restore",false,"",false,22)
	hud.center_text(Rect2(218,633,492,32),"保留建筑和永久兵营，清除场上部队和弹道",17,game.MUTED)
	hud.center_text(Rect2(730,633,492,32),"恢复基地防御层和宝库护盾，重建已毁宝库",17,game.MUTED)
	if not game.debug_message.is_empty():
		hud.center_text(Rect2(218,676,1004,40),game.debug_message,21,GOLD)
	else:
		hud.center_text(Rect2(218,676,1004,40),"可连续操作。兵营为空时，临时派出一组本族基础兵。",17,game.MUTED)
	game._text(Vector2(218,786),"调试只对本局有效，关闭面板后恢复原来的计时状态。",17,game.MUTED)
	hud.button(Rect2(980,749,242,64),"关闭面板","debug",false,"",true,22)

static func draw_economy(game) -> void:
	_frame(game,"战场经济","ECONOMY")
	var sim = game.sim
	var economy = sim.economy
	var config: Dictionary = economy.config
	var income: Dictionary = {"minerals":0,"gas":0} if economy.stopped(sim) else economy.rates(0,sim.wave)
	var interval := int(config.income_seconds)
	var gas := int(economy.gas[0])
	for x in [548,889]:
		game.draw_line(Vector2(x,199),Vector2(x,277),LINE,1.5)
	_balance(game,230,"minerals","矿物",sim.minerals[0],"+%d / %d 秒" % [income.minerals,interval])
	_balance(game,571,"gas","瓦斯",gas,"+%d / %d 秒" % [income.gas,interval])
	_balance(game,912,"cores","灵核",economy.cores[0],"摧毁宝库 +%d" % config.outpost_core_reward)
	game.draw_rect(Rect2(218,303,1004,54),Color("071928"))
	game._text(Vector2(240,338),"基础收入",20,game.MUTED)
	var stop_wave := mini(int(config.income_stop_wave),int(sim.rules.wave_limit))
	game._text(Vector2(366,338),_income_tiers(sim.rules)+"  →  第 %d 波停止" % stop_wave,20,game.INK)
	game._text(Vector2(960,338),"击杀无收入，灵核独立记录",18,game.MUTED)

	var plants := int(economy.gasworks[0])
	var limit := int(economy.gasworks_limit(sim.wave))
	game._text(Vector2(218,413),"气厂分流",24,game.MINT)
	game._text(Vector2(352,413),"%d / %d" % [plants,limit],23,game.INK)
	for i in limit:
		game.draw_rect(Rect2(443+32*i,397,26,15),game.MINT if i<plants else Color("31536b"))
	game._text(Vector2(218,454),"气厂免费，每座将 %d%% 的基础收入等额转为瓦斯。" % roundi(config.gasworks_fraction*100),20,game.INK)
	game._text(Vector2(218,486),"拆除后恢复矿物收入。初始上限 %d 座，第 %d 波增至 %d 座。" %
		[config.gasworks_initial_limit,config.gasworks_unlock_wave,config.gasworks_expanded_limit],20,game.MUTED)
	game._button(Rect2(865,405,170,60),"拆除一座","gas_remove")
	game._button(Rect2(1052,405,170,60),"建造一座","gas_add",true)

	_rule(game,510)
	game._text(Vector2(218,552),"瓦斯兑换",24,game.MINT)
	game._text(Vector2(218,588),"部分兵种需要瓦斯。多余的瓦斯可按 1:1 兑换矿物。",20,game.INK)
	game._button(Rect2(865,529,357,60),"兑换全部瓦斯  →  %d 矿" % gas,"exchange_gas")

	_rule(game,612)
	var owner := int(economy.center_owner)
	var status := "第 %d 波开放" % config.center_unlock_wave
	if economy.center_active(sim.wave):
		status = "无人占领" if owner<0 else ("我方控制" if owner==0 else "敌方控制")
	game._text(Vector2(218,655),"中央资源井",24,game.MINT)
	game._text(Vector2(382,655),status,21,GOLD if owner<0 else (game.MINT if owner==0 else game.CORAL))
	game._text(Vector2(218,696),"占领范围为 %s 格，控制方每 %d 秒额外获得 %d 矿。无人靠近时保留归属。" %
		[str(config.center_capture_radius),interval,config.center_bonus],20,game.INK)
	game._text(Vector2(218,791),game.messages[0].left(42),18,game.MUTED)
	game._button(Rect2(1014,754,208,58),"返回战场","economy",true)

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
	_section(game,1,"招募布阵",[
		"打开「部队配置」招募，选好人数后点放、拖线或一键自动排布。",
		"部队永久留在兵营。首波准备 %d 秒，之后每 %d 秒全员出场。" % [rules.first_wave_seconds,rules.wave_seconds],
		"排布免费，只影响下一波。「格阵管理」移除整组会退回未出场的招募费和进化费。"
	])
	_section(game,2,"资源管理",[
		"开局 %d 矿，每 %d 秒收入  " % [rules.start_minerals,config.income_seconds] + _income_tiers(rules),
		"在战场下方点「经济」管理气厂或兑换瓦斯。摧毁敌方宝库获得 %d 灵核。" % config.outpost_core_reward,
		"中央资源井第 %d 波开放，控制方每 %d 秒额外获得 %d 矿。" % [config.center_unlock_wave,config.income_seconds,config.center_bonus]
	])
	var tower := [
		"在己方半场选址，确认后花 %d 矿建塔。防御塔被摧毁 %d 秒后可重建。" %
			[sim.catalog[sim.tower_kind(0)].cost,rules.tower_rebuild_seconds]
	]
	match sim.races[0]:
		"zerg":
			tower.append("点塔按钮升级。2 级解锁侦测与对空，3 级强化对地，4 级强化对空与回血。")
		"terran":
			tower.append("地堡射程内的友军受到隐身敌人攻击时，地堡会扫描受击位置。")
		"protoss":
			tower.append("光子炮台持续侦测周围的隐身敌人，侦测半径比射程多 2 格。")
	_section(game,3,"基地防御",tower)
	_section(game,4,"交战与胜负",[
		"双方种族在开局选定，整局固定。首次交战后才能看到敌方种族和阵容。",
		"观察敌方上一波，选择克制组合。AI 也只能参考你上一波的阵容。",
		"摧毁敌方基地获胜。第 %d 波后，先失去全部可攻击部队的一方失败。" % rules.wave_limit
	])
	game._text(Vector2(218,791),"打开「部队配置」时战斗和倒计时继续，手机切到后台会暂停。",20,game.MUTED)
	game._button(Rect2(1014,754,208,58),"明白了，返回","help",true)
