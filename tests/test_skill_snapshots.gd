## 技能视图即时同步、步末完整快照及容器隔离的回归测试。
## godot --headless --path . --script res://tests/test_skill_snapshots.gd
extends SceneTree
const Sim = preload("res://scripts/battle_sim.gd")
const SkillSystem = preload("res://scripts/skills/skill_system.gd")
var failures := 0

class SnapshotProbe:
	extends "res://scripts/skills/skill.gd"
	var snapshot_calls := 0
	var handles_target := false
	func _init() -> void:
		view_fields=["mode","nested"]
	func snapshot() -> Dictionary:
		snapshot_calls+=1
		return super.snapshot()
	func before_target(_ctx: Dictionary) -> bool:
		return handles_target
	func on_attack(_ctx: Dictionary) -> bool:
		return true
	func on_death(_ctx: Dictionary) -> void:
		state.mode="dead"
		state.nested.history.append({"hits":[7]})

func check(ok: bool, message: String) -> void:
	if not ok:
		failures+=1
		printerr("FAIL: "+message)

func _initialize() -> void:
	_phase_views_and_snapshots()
	_spawn_and_external_snapshots()
	_same_tick_aura_visibility()
	_morph_replaces_skill_state()
	_reattach_runs_lifecycle()
	_snipe_cancel_publishes_state()
	print("Skill snapshots failures: ",failures)
	quit(0 if failures==0 else 1)

func _phase_views_and_snapshots() -> void:
	var system=SkillSystem.new()
	var unit := {"id":1}
	var component=SnapshotProbe.new()
	component.configure("probe",unit,{})
	component.state={"mode":"ready","nested":{"history":[{"hits":[1]}]}}
	system.instances[unit.id]=[component]
	system.publish(unit)
	var old_snapshot: Dictionary=unit.skill_states
	check(component.snapshot_calls==1,"explicit publish creates one complete snapshot")
	component.state.mode="active"
	component.state.nested.history[0].hits.append(2)
	var ctx := {"unit":unit,"sim":{"units":[unit],"aura_modifiers":{}},"dt":0.05,"hits":{},"handled":false}
	system.before_target(ctx)
	check(unit.mode=="active" and unit.nested.history[0].hits==[1,2],"phase publishes changed scalar and nested view immediately")
	check(old_snapshot.probe.mode=="ready" and old_snapshot.probe.nested.history[0].hits==[1],"previous full snapshot is detached from live component state")
	unit.nested.history[0].hits.append(99)
	check(component.state.nested.history[0].hits==[1,2],"mutating nested view cannot mutate component state")
	component.state.erase("mode")
	system.on_target(ctx)
	check(not unit.has("mode"),"removed state field is removed from the immediate view")
	component.handles_target=true
	check(system.before_target(ctx),"handled before_target path remains available")
	system.frame(ctx)
	system.select_target(ctx.sim,unit,{})
	system.before_action(ctx)
	system.after_action(ctx)
	system.attack(ctx)
	system.after_attack(ctx)
	system.hit(ctx.sim,unit,unit,{})
	system.survived(ctx)
	system.absorb(ctx.sim,unit,1.0)
	system.damage_multiplier(ctx)
	check(component.snapshot_calls==1,"ordinary action phases do not rebuild full skill snapshots")
	system.end_frame([unit])
	check(component.snapshot_calls==2 and unit.skill_states.probe==component.state,"end_frame publishes current complete state once")
	unit.skill_states.probe.nested.history[0].hits.append(88)
	check(component.state.nested.history[0].hits==[1,2],"mutating complete published snapshot cannot mutate component state")
	system.death({"sim":ctx.sim,"dead":unit})
	check(component.snapshot_calls==3 and unit.mode=="dead" and unit.skill_states.probe==component.state,"death publishes final callback state and immediate view")
	check(old_snapshot.probe.mode=="ready" and old_snapshot.probe.nested.history.size()==1,"old retained snapshot remains unchanged after later stages and death")

func _spawn_and_external_snapshots() -> void:
	var sim=Sim.new(42,{"structures":false})
	var unit: Dictionary=sim.spawn_unit(0,"mortar",Vector2(90,59))
	var component=sim.skill_system.get_component(unit,"deployment")
	check(unit.siege_state=="mobile" and unit.skill_states.deployment==component.state,"attach publishes state initialized by on_spawn")
	component.state.nested={"shots":[{"hits":[1]}]}
	sim.skill_system.publish(unit)
	var external: Dictionary=sim.get_snapshot().units[0]
	external.skill_states.deployment.nested.shots[0].hits.append(99)
	check(component.state.nested.shots[0].hits==[1] and unit.skill_states.deployment.nested.shots[0].hits==[1],"world snapshot is detached from both live state and published state")
	component.state.nested.shots[0].hits.append(2)
	sim.step()
	check(unit.skill_states.deployment==component.state,"real simulation returns a complete end-of-step snapshot")
	check(external.skill_states.deployment.nested.shots[0].hits==[1,99],"retained world snapshot is unchanged by later simulation steps")
	var plain: Dictionary=sim.spawn_unit(0,"abomination",Vector2(20,20))
	check(plain.skill_states.is_empty(),"units without skills retain an empty complete snapshot")

func _same_tick_aura_visibility() -> void:
	var sim=Sim.new(42,{"structures":false})
	var first: Dictionary=sim.spawn_unit(0,"sentry",Vector2(90,59))
	var second: Dictionary=sim.spawn_unit(0,"sentry",Vector2(91,59))
	first.energy=200.0
	second.energy=200.0
	sim.spawn_unit(1,"rifle",Vector2(94,59))
	sim._build_buckets()
	sim.skill_system.frame({"sim":sim,"dt":0.05,"hits":{}})
	check(int(first.get("aura_until_tick",0))>sim.tick,"first sentry immediately publishes activated shield")
	check(int(second.get("aura_until_tick",0))==0 and second.energy==200.0,"second sentry sees first shield within the same frame and keeps its energy")
	sim.skill_system.end_frame(sim.units)
	for unit in sim.units:
		for component in sim.skill_system.components(unit):
			check(unit.skill_states[component.id]==component.state,"end_frame includes each component's final state")

func _morph_replaces_skill_state() -> void:
	var sim=Sim.new(42,{"structures":false})
	# 生产配置不挂变形；单独启用可复用组件，覆盖真实 step 中的重挂载路径。
	sim.catalog.hellbat.skills.proximity_morph={"target_kind":"hellbat_mech","duration":0.1,"escort_speed":2.25}
	var unit: Dictionary=sim.spawn_unit(0,"hellbat",Vector2(90,59))
	var original_id: int=unit.id
	sim.spawn_unit(1,"abomination",Vector2(94,59))
	check(sim.wave_march.travelers.has(unit.id),"morph on_spawn registers the traveling unit")
	sim.step()
	check(unit.has("morph_end_tick") and unit.skill_states.proximity_morph.has("morph_end_tick"),"morph publishes its timer both immediately and at step end")
	var old_snapshot: Dictionary=unit.skill_states
	sim.step()
	check(unit.kind=="hellbat_mech" and unit.id==original_id,"real simulation reattaches skills after changing the same entity's form")
	check(not unit.has("morph_start_tick") and not unit.has("morph_end_tick"),"reattach removes the previous form's published fields")
	check(not sim.wave_march.travelers.has(unit.id),"reattach calls the previous morph component's on_removed")
	check(not unit.skill_states.has("proximity_morph") and old_snapshot.proximity_morph.has("morph_end_tick"),"reattach replaces complete skill state without mutating retained snapshots")
	for component in sim.skill_system.components(unit):
		check(unit.skill_states[component.id]==component.state,"morphed unit has current end-of-step component snapshots")

func _reattach_runs_lifecycle() -> void:
	var sim=Sim.new(42,{"structures":false})
	var unit: Dictionary=sim.spawn_unit(0,"protoss_photon_cannon",Vector2(90,59))
	check(sim.detectors[0].has(unit.id),"detector on_spawn registers the unit")
	var detector_snapshot: Dictionary=unit.skill_states
	sim.unit_model(unit).change_form(sim.definitions.ghost)
	sim.skill_system.attach(sim,unit)
	check(not sim.detectors[0].has(unit.id),"reattach unregisters the old detector")
	check(unit.get("cloaked",false) and unit.skill_states.permanent_cloak.cloaked,"reattach immediately publishes new on_spawn view and state")
	check(int(unit.skill_states.snipe.charges)==int(sim.catalog.ghost.skills.snipe.charges),"reattach publishes new skill's initial charge state")
	check(not unit.skill_states.has("detector") and detector_snapshot.has("detector"),"reattach replaces complete state while retaining independent old snapshots")
	sim.unit_model(unit).change_form(sim.definitions.abomination)
	sim.skill_system.attach(sim,unit)
	check(not unit.has("cloaked") and unit.skill_states.is_empty(),"reattach to a unit without skills clears old projections and full snapshots")

func _snipe_cancel_publishes_state() -> void:
	var sim=Sim.new(42,{"structures":false})
	sim.definitions.ghost.energy_regen=0.0
	var ghost: Dictionary=sim.spawn_unit(0,"ghost",Vector2(90,59))
	ghost.energy=200.0
	var target: Dictionary=sim.spawn_unit(1,"marauder",Vector2(98.5,59))
	sim.step()
	var channel_snapshot: Dictionary=ghost.skill_states.snipe
	check(channel_snapshot.get("target_id",0)==target.id and ghost.get("channeling_skill","")=="snipe","snipe channel is visible immediately and in the completed step's snapshot")
	sim.units.erase(target)
	sim.step()
	check(not ghost.has("channeling_skill") and not ghost.skill_states.snipe.has("target_id"),"cancelled snipe removes channel view and updates complete state")
	check(ghost.energy==200.0 and int(ghost.skill_states.snipe.charges)==0,"cancelled snipe refunds energy while retaining its spent charge")
	check(channel_snapshot.get("target_id",0)==target.id,"retained channel snapshot stays independent after cancellation")
