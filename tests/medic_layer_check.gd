extends "res://tests/cyclone_banshee_visual_smoke.gd"
## Fixed poses in the shared battle viewport. No BattleSim or combat ticks.
const KIND := "expedition_medic"
const DATA := "res://data/forces/远征军/阵地医疗兵/unit.json"

class Recovery extends Snapshot:
	var assimilation := {"corpses":{}}

class CameraGame extends Game:
	var area := Rect2(0,0,40,24)
	func _camera_rect() -> Rect2: return area

func _reset_layer() -> void:
	_clear()
	game.sim.assimilation.corpses.clear()
	game.sim.active_beams.clear()
	_expect(not host.medics.active() and host.medics._fallen.is_empty() and host.medics._motion.is_empty(),"Reset left medic history")

func _medic(team := 0) -> Dictionary:
	var unit := _unit(7,KIND,team,Vector2(10.,9.))
	unit.beam_state = {"target_id":0,"wait_until":0.,"accumulator":0.}
	unit.skill_states = {"healing":{}}
	_roster([unit,_unit(8,"patient",team,Vector2(12.,9.)),_unit(9,"air_patient",team,Vector2(10.,7.))])
	return unit

func _treat(unit: Dictionary, id: int, wait_until := 0.) -> void:
	unit.skill_states.healing.patient_id = id
	unit.beam_state = {"target_id":id,"wait_until":wait_until,"accumulator":.25}
	game.sim.active_beams.clear()
	if wait_until<=_time():
		game.sim.active_beams.append({"source_id":unit.id,"target_id":id,"mode":"medical_support",
				"kind":KIND,"healing":true,"team":unit.team,"from":unit.pos,"to":game.sim.by_id[id].pos})

func _return_to(at: float) -> void:
	var area: Rect2 = game.area
	game.area = Rect2(100,100,40,24)
	_sample(at)
	_expect(not host.medics.active(),"Offscreen rig retained")
	if not game.sim.active_beams.is_empty():
		_expect(not host.owns_heal(game.sim.active_beams[0]),"Unloaded medic suppressed fallback")
	game.area = area
	_sample(at)

func _bone(joint: String) -> Transform3D:
	var actor = host.medics.entries[7]
	var rig: Skeleton3D = actor.find_child("Skeleton3D",true,false)
	return rig.global_transform*rig.get_bone_global_pose(rig.find_bone(joint))

# Verify both actual shader endpoints. They need distinct targets, not just
# distinct timers. Exercise interpolation as well as local-to-screen rotation.
func _link(suffix: String, param: String, patient: Dictionary, height: float, progress: float) -> void:
	var actor = host.medics.entries[7]
	for mesh in actor.find_children("*","MeshInstance3D",true,false):
		var material = mesh.material_override
		if not material is ShaderMaterial or not material.shader.resource_path.ends_with(suffix): continue
		_expect(mesh.is_visible_in_tree(),"Hidden effect "+suffix)
		var span: Vector4 = material.get_shader_parameter(param)
		_expect(absf(span.w-progress)<.001,"Wrong treatment clock "+suffix)
		var end: Vector3 = mesh.global_transform*Vector3(span.x,span.y,span.z)
		var screen: Vector2 = view.point(patient.prev.lerp(patient.pos,game.accumulator*RATE))
		screen.y += sin(host.medics.TILT)*height*view.pixels(1.)/actor.CELLS_TO_METRES
		_expect(Vector2(end.x,end.z).distance_to(screen)<.01,"Missed interpolated patient "+suffix)
		return
	_expect(false,"Missing effect "+suffix)

func _care() -> void:
	var unit := _medic()
	var layer = host.medics
	var other: Dictionary = game.sim.by_id[9]
	other.prev += Vector2(.075,.05)
	_sample(1.)
	_expect(host.has_model(7) and host._has_actors(),"Medic missing from battlefield")
	if not layer.has_model(7): return
	var actor = layer.entries[7]
	_expect(actor.get_viewport()==host.viewport and actor.transform.basis.z.x>0.,"Wrong viewport or initial facing")
	unit.prev += Vector2(.11,0.)
	_treat(unit,8)
	_sample(1.2)
	var event := {"type":"skill_used","id":7,"team":0,"skill":"painkiller","target":9}
	host.events([event],host.before_tick())
	var snapshot: Array = game.sim.units.duplicate(true)
	var links: Array = game.sim.active_beams.duplicate(true)
	_sample(1.425)
	var pose: Dictionary = layer._motion[7]
	var reverse := angle_difference(layer._facing(pose,_time()),pose.stride)
	_expect(absf(absf(reverse)-PI)<.001,"Healing retreat turned away from patient")
	_expect(actor.beam_enabled and host.owns_heal(links[0]),"Missing beam or duplicate line")
	var boot := _bone("BootL")
	var hand := _bone("HandR")
	_return_to(1.425)
	_expect(boot.is_equal_approx(_bone("BootL")) and hand.is_equal_approx(_bone("HandR")),"Return changed stride or grip")
	_link("medic_beam.gdshader","delta_tick",game.sim.by_id[8],1.1,.45)
	_link("medic_dose.gdshader","delta_age",other,2.15,.225)
	_expect(game.sim.units==snapshot and game.sim.active_beams==links,"Presentation mutated treatment data")
	unit.prev = unit.pos
	unit.pos += Vector2(0.,.09)
	_treat(unit,9,1.8)
	_sample(1.5)
	_return_to(1.65)
	actor = layer.entries[7]
	_expect(not actor.beam_enabled and layer._lift(pose,_time())>.99,"Switch delay emitted or lowered the arm")
	_expect(actor.transform.basis.z.z<0.,"Waiting medic failed to face the next patient")
	_sample(1.8)
	_treat(unit,9)
	_sample(1.825)
	_expect(actor.beam_enabled,"Treatment failed to resume")
	_link("medic_beam.gdshader","delta_tick",other,2.15,.45)
	game.sim.active_beams.clear()
	unit.skill_states.healing.clear()
	unit.beam_state.wait_until = 2.4
	_sample(2.)
	_sample(2.225)
	_expect(not actor.beam_enabled and layer._lift(pose,_time())==0.,"Interrupted patient id kept treatment alive")
	_reset_layer()

func _offscreen() -> void:
	var unit := _medic()
	var area: Rect2 = game.area
	game.area = Rect2(100,100,40,24)
	_sample(2.4)
	_treat(unit,8)
	for step in 5:
		var before: Dictionary = host.before_tick()
		game.sim.tick += 1
		unit.prev = unit.pos
		unit.pos += Vector2(0.,.09)
		var events := []
		if step==1:
			events.append({"type":"skill_used","id":7,"team":0,"skill":"painkiller","target":9})
		host.events(events,before)
	_expect(not host.medics.active(),"Tick history loaded an offscreen model")
	game.area = area
	_sample(2.675)
	var pose: Dictionary = host.medics._motion[7]
	var lateral := absf(angle_difference(host.medics._facing(pose,_time()),pose.stride))
	_expect(absf(lateral-PI*.5)<.45 and is_equal_approx(pose.travel,.45),"Offscreen sidestep lost direction or distance")
	_link("medic_beam.gdshader","delta_tick",game.sim.by_id[8],1.1,.45)
	_link("medic_dose.gdshader","delta_age",game.sim.by_id[9],2.15,.175)
	game.sim.by_id[9].hp = 0.
	game.sim.by_id[8].hp = 0.
	_sample(2.7)
	var actor = host.medics.entries[7]
	_expect(not actor.drug.visible and not actor.beam.visible,"Treatment followed a dead patient")
	_reset_layer()

func _visibility() -> void:
	var unit := _medic(1)
	_treat(unit,8)
	game.fog = true
	_sample(3.)
	_expect(not host.medics.active() and not host.owns_heal(game.sim.active_beams[0]),"Model leaked before reveal")
	game.fog = false
	unit.cloaked = true
	_sample(3.025)
	_expect(not host.has_model(7),"Undetected medic visible")
	unit.cloaked = false
	game.sim.by_id[8].cloaked = true
	_sample(3.05)
	_expect(host.has_model(7) and not host.medics.entries[7].beam_enabled,"Beam exposed a hidden patient")
	game.sim.detected = true
	_sample(3.15)
	_expect(host.medics.entries[7].beam_enabled,"Detected patient stayed hidden")
	_reset_layer()

func _fall(style: String, recover: bool) -> void:
	var unit := _medic()
	var layer = host.medics
	unit.prev -= Vector2(0.,.08)
	_sample(5.)
	_sample(5.25)
	var facing: Basis = layer.entries[7].transform.basis
	var before: Dictionary = host.before_tick()
	var event := {"type":"death","team":0,"id":7,"pos":unit.pos,"death_style":style}
	var bodies: Dictionary = game.sim.assimilation.corpses
	if recover:
		event.sludge_team = 1
		if style!="burn": bodies[7] = {"id":7,"pos":unit.pos,"carrier_id":3}
	# Active beams and by_id can refer to a unit removed at the end of a tick.
	_treat(unit,8)
	unit.hp = 0.
	game.sim.units.clear()
	host.events([event],before)
	_sample(5.275)
	_expect(host.owns_heal(game.sim.active_beams[0]),"Fallen medic left a generic treatment line")
	game.sim.active_beams.clear()
	_return_to(5.82)
	_expect(not host.has_model(7) and layer.entries.has(7) and layer._fallen[7].style==style,"Missing casualty "+style)
	_expect(layer.entries[7].transform.basis.is_equal_approx(facing),"Death lost facing")
	_sample(7.9)
	_sample(8.6)
	if bodies.is_empty():
		_expect(not layer.active() and layer._fallen.is_empty(),"Unrecoverable casualty persisted "+style)
	else:
		_expect(layer.entries.has(7),"Carrier reservation hid body")
		var torso := _bone("Chest")
		_return_to(20.)
		_expect(torso.is_equal_approx(_bone("Chest")),"Recovered camera did not restore settled body")
		bodies[7].remaining_ticks = 50
		_sample(20.1)
		_expect(not layer.active(),"Pickup duplicated body")
		bodies[7].erase("remaining_ticks")
		bodies[7].pos = Vector2(13.,8.)
		_sample(20.2)
		_expect(layer.active() and layer._fallen[7].pos==bodies[7].pos,"Drop lost body")
		bodies.clear()
		_sample(20.3)
		_expect(not layer.active() and layer._fallen.is_empty(),"Delivered body retained")
	_reset_layer()

func _run() -> void:
	game = CameraGame.new()
	game.sim = Recovery.new()
	game.sim.catalog = {KIND:JSON.parse_string(FileAccess.get_file_as_string(DATA)),
			"patient":{"layer":"ground"},"air_patient":{"layer":"air"}}
	game.paused = true
	host.game = game
	root.add_child(host)
	_care()
	if failures.is_empty():
		_offscreen()
		_visibility()
		_fall("",false)
		_fall("burn",true)
		_fall("corrode",false)
		_fall("corrode",true)
	host.free()
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("PASS medic retreat, dual treatment, handoff delay, visibility, culling and casualties")
	quit(int(not failures.is_empty()))
