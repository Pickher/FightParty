extends SceneTree
## Sample clip boundaries non-sequentially. No renderer or game state required.
const Mother = preload("res://tools/art/assimilation/mother_study.gd")
var m := Mother.new()
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)

func _weight(key: String) -> float:
	return m.mesh.get_blend_shape_value(m.mesh.find_blend_shape_by_name(key))

func _artillery() -> void:
	m.sample("fire",.4999)
	_check(m.ammo==4 and not m.shell.visible,"no pre-fire")
	m.sample("fire",.5)
	_check(m.ammo==3 and m.shell.airborne and _weight("Fire")>.99,"instant launch")
	var opening := m.vent.position+Vector3.UP*.016
	_check(m.shell.center.is_equal_approx(opening),"vent alignment")
	var flight := m.flight
	_check(is_equal_approx(flight,10./24.),"distance-based flight")
	m.sample("fire",.5+flight*.4)
	_check(m.shell.center.y>opening.y and _weight("Kick")>.5,"arc and recoil")
	m.sample("fire",.5+flight+.00001)
	_check(m.shell.impacted and not m.shell.airborne and not m.shell.rat.body.visible,"no bounce")
	_check(m.shell.center.is_equal_approx(Vector3.BACK*5.5),"fixed target")
	m.sample("fire",1.9999)
	_check(m.ammo==3 and not m.shell.visible,"between shots")
	m.sample("fire",2.)
	_check(m.ammo==2 and m.shell.airborne,"repeat interval")
	m.sample("retreat",.42)
	opening = m.shell.center
	var launch := m.body.position.z
	flight = m.flight
	m.sample("retreat",.42+flight*.5)
	var mid := m.shell.center
	m.sample("retreat",.42+flight+.001)
	_check(m.body.position.z<launch and m.shell.impacted,"retreat overlaps flight")
	_check(is_equal_approx(mid.z,lerpf(opening.z,m.shell.center.z,.5)),"launch point drift")
	m.sample("death",.57)
	_check(m.ammo==0 and m.shell.airborne,"stock lost but shell persists")
	m.sample("death",.43+m.flight+.01)
	_check(m.shell.impacted and m.shell.center.z>2.,"round survives owner")

func _burst() -> void:
	var pop := Mother.FATAL+Mother.BREAK
	m.sample("death",pop-.001)
	_check(m.body.visible and _weight("Pressure")>.99,"body expands before tearing")
	_check(not m.spill.visible and not m.eyes.visible,"no early debris")
	m.sample("death",pop+.21)
	var weights := m._weights.duplicate()
	var drops := m.spill.spray.multimesh.visible_instance_count
	_check(m.eyes.globes.multimesh.visible_instance_count==7,"seven eyes detach")
	_check(_weight("Burst03")>.97 and drops>0 and m.spill.visible,"torn mantle and spray")
	m.sample("death",3.2)
	_check(not m.shell.visible and not m.factory.newborn.visible,"no guest actors")
	_check(not m.body.visible and not m.eyes.visible and not m.trail.visible,"no dry husk")
	_check(m.spill.visible and is_equal_approx(m.spill.pool.get_shader_parameter("radius"),3.36*Mother.CELL),"large death pool")
	m.sample("idle",.61)
	_check(not m.spill.visible and m.body.visible and m.trail.visible,"reset after burst")
	m.sample("death",pop+.21)
	_check(m._weights==weights and m.spill.spray.multimesh.visible_instance_count==drops,"burst seek")
	m.spill.sample(30.,1.848)
	_check(not m.spill.visible,"death pool expires")


func _supply() -> void:
	m.sample("hatch",9.9999)
	_check(m.ammo==7 and m.state.brood>.99 and not m.shell.visible,"no early hatching")
	m.sample("hatch",10.)
	_check(m.ammo==8 and is_equal_approx(_weight("Seal"),1.) and not m.shell.visible,"hatch without fire")
	m.sample("hatch",10.91)
	_check(is_zero_approx(m.state.brood) and m.ammo==8,"full magazine pause")
	m.sample("load",.3)
	_check(m.ammo==0 and _weight("Empty")>.99,"empty vent")
	m.sample("load",Mother.DOCK+.2999)
	_check(m.supply.visible and m.ammo==0,"reservation is not ammunition")
	m.sample("load",Mother.DOCK+.30)
	_check(not m.supply.visible and m.ammo==1,"one external load")
	m.sample("load",Mother.CLEAR+.999)
	_check(m.alert and _weight("Guard")>.5 and m.ammo==1,"watch safe period")
	m.sample("load",Mother.CLEAR+1.2)
	_check(not m.alert and is_zero_approx(_weight("Guard")),"stand down")

func _factory() -> void:
	for heavy in [false,true]:
		var clip := "convert_heavy" if heavy else "convert"
		var done := 7. if heavy else 5.
		var exit_at := Mother.REOPEN if heavy else done
		m.sample(clip,.06)
		_check(m.factory.get_carrier().visible and m.factory.fallen.visible and not m.factory.silk.visible,clip+" direct handoff")
		_check(_weight("Open")>.99 and m.factory.fallen.position.z<-.9,clip+" open rear gate")
		m.sample(clip,.44)
		_check(not m.factory.fallen.visible,clip+" inside")
		m.sample(clip,done-.001)
		_check(not m.factory.newborn.visible and not m.blocked,clip+" not ready")
		if heavy:
			m.sample(clip,7.65)
			_check(m.blocked and not m.factory.newborn.visible and _weight("Ready")>.99,"hold for space")
		m.sample(clip,exit_at+.73)
		_check(m.factory.newborn.visible and not m.factory.fallen.visible and not m.blocked,clip+" exit")
		_check(is_equal_approx(m.factory.newborn.position.length(),1.21055 if heavy else 1.10055),clip+" landing")
	m.sample("combined",2.07)
	var shot := m.shell.center
	var weights := m._weights.duplicate()
	var vent := m.vent.position
	_check(_weight("Kick")>.2 and _weight("Flinch")>.2 and _weight("Fill")>.3,"composed body")
	_check(m.state.retreating and m.ammo==2 and m.state.brood>.94,"concurrent production")
	m.sample("combined",2.61)
	_check(m.ammo==3 and m.state.converting>3.8,"hatching through damage")
	m.sample("combined",3.81)
	_check(m.ammo==2 and m.factory.newborn.visible,"third shot and exit")
	m.sample("death",3.2)
	m.sample("combined",2.07)
	_check(shot.is_equal_approx(m.shell.center) and weights==m._weights and vent.is_equal_approx(m.vent.position),"rewind")

func _run() -> void:
	root.add_child(m)
	m.setup()
	for clip in Mother.CLIPS+["receive","emerge","settle","alert","empty"]:
		_check(m.player.has_animation(clip),clip+" missing")
	_artillery()
	_burst()
	_supply()
	_factory()
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS mother animation: volley, retreat, loading, alert, rear intake, obstruction, burst, eyes, sludge, rewind")
	quit(int(not failures.is_empty()))
