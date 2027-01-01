extends "res://tests/demolisher_layer_check.gd"
## 在 FightParty 的 Godot 表现测试环境运行。只输入固定快照和事件，不调用战斗步进。
## 表中的 expected 是可见且登记有效时，地面应有的遗体数。出现偏差时退出码为 1。
const Rifle = preload("res://scripts/rifle_visual.gd")
const FLAK := "expedition_flak"
const RIFLE := "expedition_assault"
const MEDIC := "expedition_medic"
var mismatches := 0
var cases := 0

func _report(kind: String, label: String, actual: int, expected: int) -> void:
	cases += 1
	if actual != expected: mismatches += 1
	print(kind," | ",label," | ground=",actual," | expected=",expected," | ", "OK" if expected == actual else "DIFF")

func _case(kind: String, label: String, age: float, picked: bool, first_contact: bool,
		dropped := false, hidden := false, dry := false, deployed := false) -> void:
	_clear()
	var pool: Dictionary = game.sim.assimilation.corpses
	pool.clear()
	var soldier := _unit(7,kind,1,Vector2(12.,8.))
	if kind == MEDIC:
		soldier.beam_state = {"target_id":0,"wait_until":0.,"accumulator":0.}
		soldier.skill_states = {"healing":{}}
	soldier.merge({"siege_state":"deployed" if deployed else "mobile","siege_until_tick":0,"attack_phase":"idle",
		"attack_emitted":false,"attack_rate":1.,"attack_target_id":0,"locked_target_id":0})
	_roster([soldier])
	game.fog = first_contact
	_sample(10.)
	var before: Dictionary = host.before_tick()
	var rifle = Rifle.new()
	var rifle_before := {}
	if kind == RIFLE:
		rifle_before[7] = soldier.duplicate()
		rifle.observe([soldier])
	var death := {"type":"death","id":7,"team":1,"pos":soldier.pos,"kind":kind,
		"sludge_team":0,"biological":true,"tick":game.sim.tick+1}
	if dry:death.erase("sludge_team")
	game.sim.tick += 1
	var events := [death]
	if first_contact and not hidden: events.append({"type":"revealed"})
	game.fog = hidden
	game.sim.units = []
	soldier.hp = 0
	# 与战场相同，死者已从当前单位列表移除，步初 by_id 在本步仍可用。
	pool[7] = {"id":7,"kind":kind,"pos":soldier.pos,"team":0,"carrier_id":8,"expires_tick":game.sim.tick+(3 if dry else 30)*RATE}
	host.events(events,before)
	if kind == RIFLE:
		rifle.event(death,rifle_before,[],not hidden)
		rifle.sync_recovery(pool)
	_sample(10.25)
	if picked:
		pool[7].remaining_ticks = (3 if dry else 30)*RATE-10
		var pickup := {"type":"corpse_collected","team":0,"id":8,"corpse_id":7,"kind":kind,"pos":soldier.pos,"factory_id":9}
		game.sim.tick = death.tick+10
		host.events([pickup],{})
		if kind == RIFLE:rifle.sync_recovery(pool)
		_sample(10.65)
	if dropped:
		pool[7].erase("remaining_ticks")
		pool[7].carrier_id = 0
		pool[7].pos = Vector2(15.,10.)
		game.sim.tick = death.tick+16
		pool[7].expires_tick = game.sim.tick+(3 if dry else 30)*RATE-10
		host.events([{"type":"corpse_dropped","team":0,"id":8,"corpse_id":7,"kind":kind,"pos":pool[7].pos}],{})
	_sample(10.05+age)
	var on_ground := 0
	if kind == RIFLE:
		rifle.sync_recovery(pool)
		rifle.update(age)
		on_ground = rifle.corpses.size()
		if dropped and on_ground != 0:_expect(rifle.corpses[0].pos == pool[7].pos,"Wrong drop position")
	else:
		var layer = {KIND:host.demolishers,FLAK:host.siege_squads,MEDIC:host.medics}[kind]
		on_ground = int(layer.entries.has(7))
		if deployed and on_ground != 0:
			_expect(layer.entries[7].conversion_ready,"Deployed crew lost its recoverable pose")
		if dropped and on_ground != 0:
			_expect(layer._fallen[7].pos == pool[7].pos,"Wrong drop position")
	_report(kind,label,on_ground,int(not hidden and (not picked or dropped)))

	# 交付、遗体过期、最后一只母体阵亡都会移除登记。
	pool.clear()
	rifle.sync_recovery(pool)
	_sample(10.15+age)
	if kind == RIFLE:
		_expect(rifle.corpses.is_empty() and rifle._carried.is_empty(),"Rifle body outlived record")
	else:
		var after = {KIND:host.demolishers,FLAK:host.siege_squads,MEDIC:host.medics}[kind]
		_expect(not after.entries.has(7) and not after._fallen.has(7),kind+" body outlived record")

func _run() -> void:
	game = CameraGame.new()
	game.sim = Recovery.new()
	game.paused = true
	game.sim.catalog = {KIND:JSON.parse_string(FileAccess.get_file_as_string(DATA)),
		MEDIC:JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/远征军/阵地医疗兵/unit.json")),
		FLAK:JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/远征军/攻坚小队/unit.json"))}
	host.game = game
	root.add_child(host)
	for kind in [RIFLE,FLAK,KIND,MEDIC]:
		_case(kind,"reserved 6s",6.,false,false)
		_case(kind,"picked at 0.5s, check at 0.8s",0.8,true,false)
		_case(kind,"reveal and death in same tick",0.8,false,true)
		_case(kind,"still hidden",0.8,false,true,false,true)
		_case(kind,"dropped at new position",1.2,true,false,true)
		_case(kind,"dry and picked",0.8,true,false,false,false,true)
		_case(kind,"dry and reserved",2.8,false,false,false,false,true)
	_case(FLAK,"deployed crew stays until pickup",6.,false,false,false,false,false,true)
	host.free()
	for failure in failures: push_error(failure)
	print("cases=",cases," ground_count_mismatches=",mismatches," other_failures=",failures.size())
	quit(int(mismatches > 0 or not failures.is_empty()))
