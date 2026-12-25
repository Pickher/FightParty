# 主场景回归：从部队配置走取消进化、整组退款和移除确认。
# 用隔离的 user:// 运行：测试会走真实设置与战报保存入口。
extends SceneTree

var game
var panel
var failures := 0

func _initialize() -> void:
	preload("res://tests/legacy_front_fixture.gd").install()
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("REFUND CONFIRM FAIL: " + message)

func run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.speaker.stream = null
	game.set_process(false)
	panel = game.formation_panel

	for undo in [false,true]:
		_setup()
		_evolve([1,2])
		check(game.sim.refund_value(0,5)==400,"fresh group refund includes both fees")
		_select([1])
		if undo:
			var before: int = game.sim.minerals[0]
			game.handle_action("formation:cancel_evolution:5-1-baneling")
			check(game.sim.minerals[0]==before+50 and _kind(1)=="zergling" and _kind(2)=="baneling",
				"cancel button restores only the selected member")
			check(game.sim.refund_value(0,5)==350,"group refund excludes cancelled evolution")
		game.handle_action("formation:refund:5")
		check(game.sim.minerals[0]==600 and game.sim.formations[0].is_empty(),"one selected member refunds and removes the entire mixed group")

	for keep in [false,true]:
		_setup()
		_evolve([0])
		_wave(1)
		_evolve([1,2])
		_select([1])
		var before: int = game.sim.minerals[0]
		game.handle_action("formation:cancel_evolution:5-1-baneling")
		check(game.sim.minerals[0]==before+50 and _kind(0)=="baneling" and _kind(1)=="zergling" and _kind(2)=="baneling",
			"new evolution on a deployed group can be cancelled without touching the old one")
		before=game.sim.minerals[0]
		game.handle_action("formation:refund:5")
		check(game.sim.formations[0].size()==1 and game.sim.minerals[0]==before,"stale refund cannot remove a fielded group")
		game.handle_action("formation:remove:5")
		check(game.pending_message.contains("是否确认移除") and game.sim.formations[0].size()==1,"remove requires confirmation")
		game.handle_action("confirm_no" if keep else "confirm_yes")
		check(game.pending_message.is_empty() and game.sim.formations[0].size()==(1 if keep else 0),"confirmation controls whole-group removal")
		check(game.sim.minerals[0]==before and _fielded().size()==4,"no refund; already fielded group stays alive")

	_setup()
	_evolve([1])
	_select([1])
	_wave(1)
	var balance: int = game.sim.minerals[0]
	var action_count: int = game.sim.journal.actions.size()
	game.handle_action("formation:cancel_evolution:5-1-baneling")
	game.handle_action("formation:refund:5")
	check(game.sim.minerals[0]==balance and game.sim.journal.actions.size()==action_count and _kind(1)=="baneling",
		"buttons drawn before a wave cannot cancel or refund a group after it spawns")

	_setup()
	_wave(1)
	check(game.sim.recruit(0,"zergling",6)=="", "recruit second group after wave one")
	game.handle_action("formation:legacy")
	game.handle_action("clear")
	check(game.pending_message.contains("300矿"),"mixed clear shows refund of the fresh group")
	_wave(2)
	balance=game.sim.minerals[0]
	game.handle_action("confirm_yes")
	check(not game.pending_message.contains("300矿") and not game.pending_message.is_empty()
		and game.sim.formations[0].size()==2 and game.sim.minerals[0]==balance,
		"legacy mixed clear must reconfirm when the fresh group deploys")
	game.handle_action("confirm_yes")
	check(game.sim.formations[0].is_empty() and game.sim.minerals[0]==balance,"legacy removal returns nothing after deployment")

	print("REFUND CONFIRM: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	game.queue_free()
	await process_frame
	quit(int(failures != 0))

func _setup() -> void:
	if panel.opened:game.handle_action("formation:close")
	game.handle_action("menu_start" if game.menu.page == game.menu.Page.HOME else "restart")
	game.handle_action("setup_reset")
	game.handle_action("setup_race:0:zerg")
	game.handle_action("setup_race:1:terran")
	game.handle_action("setup_pick:start_minerals:600")
	game.handle_action("setup_confirm")
	check(game.sim.recruit(0,"zergling",5)=="","recruit a legal Zergling group")
	game.handle_action("battle_layout")
	check(panel.opened,"normal formation action opens the owned tab")

func _wave(wave: int) -> void:
	if not game.started:
		game.handle_action("formation:close")
		game.handle_action("start")
		game.handle_action("battle_layout")
	while game.sim.wave < wave and game.sim.tick < 1200:
		game.advance_tick()
	check(game.sim.wave==wave,"wave spawns while formation panel is open")

func _select(members: Array) -> void:
	panel.explicit_selection=true
	panel.selection_keys.clear()
	for member in members:panel.selection_keys["5:%d" % member]=true

func _evolve(members: Array) -> void:
	_select(members)
	game.handle_action("formation:evolve:zergling:%d" % members.size())
	for member in members:check(_kind(member)=="baneling","formation evolution action succeeded")

func _kind(member: int) -> String:
	return game.sim.deployment_members(0)[member].kind if game.sim.formations[0].size()==1 else ""

func _fielded() -> Array:
	return game.sim.units.filter(func(u):return u.team==0 and u.kind in ["zergling","baneling"])
