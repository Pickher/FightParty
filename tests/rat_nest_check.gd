extends SceneTree
## Check the relay handoff, the alert clock and intact ejection independently
## of the battlefield simulation and without requiring a graphics device.
const Nest = preload("res://tools/art/assimilation/rat_nest.gd")
var nest := Nest.new()
var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _expect(ok: bool, message: String) -> void:
	if not ok and not errors.has(message): errors.append(message)

func _load() -> void:
	var m := nest.mother
	var close := Nest.DOCK+float(m.rat.skills.brood_supply.load_seconds)
	nest.sample("load",Nest.DOCK)
	var entering := nest.rats[0]
	var waiting := nest.rats[1]
	var stop := waiting.position
	var edge := entering.position.x
	_expect(entering.visible and waiting.visible and not m.supply.visible,"duplicate supply")
	_expect(m.ammo+1==int(m.magazine.capacity),"reservation counted as loaded")
	nest.sample("load",close-.001)
	_expect(entering.position.x>edge+.20 and entering.visible,"missing flank uptake")
	nest.sample("load",close)
	_expect(not entering.visible and waiting.visible and waiting.position==stop,"wrong rat swallowed")
	_expect(m.ammo==int(m.magazine.capacity),"last chamber empty")
	nest.sample("load",Nest.ALERT+.10)
	_expect(m.alert and waiting.player.assigned_animation=="guard","no guard response")
	nest.sample("load",Nest.QUIET)
	var front := waiting.position
	_expect(front.distance_to(stop)>1. and waiting.visible,"guard stayed near mother")
	var safe := Nest.QUIET+float(m.magazine.safe_seconds)
	nest.sample("load",safe-.01)
	_expect(m.alert and front.is_equal_approx(waiting.position),"premature stand down")
	nest.sample("load",Nest.LENGTHS[0])
	_expect(not m.alert and is_equal_approx(stop.length(),waiting.position.length()),"guard did not return")

func _release() -> void:
	var m := nest.mother
	nest.sample("release",Nest.FATAL-.01)
	var count := m.ammo
	nest.sample("release",Nest.OPEN-.01)
	_expect(m.ammo==0 and not m.shell.visible,"spurious projectile")
	for rat in nest.rats: _expect(not rat.visible,"early drop")
	nest.sample("release",Nest.OPEN+.22)
	_expect(m.spill.visible and m.eyes.visible,"missing rupture")
	var airborne: Array[Transform3D] = []
	for rat in nest.rats:
		if not rat.visible: continue
		_expect(rat.altitude>1. and rat.player.assigned_animation=="release","no arc")
		_expect(absf(rat.shade.global_position.y-Nest.FLOOR)<.01,"airborne shadow")
		airborne.append(rat.body.global_transform)
	_expect(airborne.size()==count,"magazine count mismatch")
	nest.sample("release",Nest.OPEN+.59)
	for i in count:
		var rat := nest.rats[i]
		_expect(rat.body.visible and not rat.flash.visible and not rat.puddle.visible,"explosive landing")
		for j in i:
			_expect(rat.position.distance_to(nest.rats[j].position)>2.*Nest.CELL*m.rat.collision_radius,"overlapping exits")
	nest.sample("release",Nest.LENGTHS[1])
	for rat in nest.rats:
		_expect(rat.position.length()>2. and rat.player.assigned_animation=="roll","no independent charge")
	nest.sample("load",Nest.ALERT)
	_expect(not m.spill.visible and not m.eyes.visible and not m.shell.visible,"stale burst")
	nest.sample("release",Nest.OPEN+.22)
	for i in airborne.size():
		_expect(nest.rats[i].body.global_transform.is_equal_approx(airborne[i]),"seek drift")

func _run() -> void:
	root.add_child(nest)
	nest.setup()
	_load()
	_release()
	for issue in errors: push_error(issue)
	if errors.is_empty(): print("PASS rat delivery, standby, defense, release and rewind")
	quit(int(not errors.is_empty()))
