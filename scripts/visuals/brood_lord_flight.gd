extends Node3D
## A detached, curled broodling. The caller supplies a flight time and hit
## confirmation, then takes over the same larva for its ground animation.
const Larva = preload("res://scripts/visuals/broodling_actor.gd")
const Burst = preload("res://scripts/visuals/brood_burst.gd")
const BEADS := 12
const OPEN_TIME := 0.17
static var _resin: SphereMesh

var larva := Larva.new()
var splash := Burst.new()
var duration: float
var _launch: Transform3D
var _side: float
var _sap: MultiMesh
var _goal := Vector3.ZERO
var landed := false
var _handed_off := false
var _invalid := false
var _fresh := false
var _next_fresh := false

# Swap, rather than duplicate, the insect that was hovering by the tail.
func take_reserve(stored: Larva, fresh: bool = false) -> Larva:
	_next_fresh = fresh
	var spare := larva
	if spare.get_parent():
		remove_child(spare)
	stored.get_parent().remove_child(stored)
	larva = stored
	add_child(larva)
	larva.show()
	return spare

func launch(start: Transform3D, goal: Vector3, seconds: float, side: int) -> void:
	if not larva.get_parent():
		add_child(larva)
		larva.setup()
	if not _sap:
		add_child(splash)
		_trail()
	_fresh = _next_fresh
	_next_fresh = false
	_invalid = false
	landed = false
	_handed_off = false
	larva.show()
	larva.scale = Vector3.ONE
	splash.setup(false,side+17)
	_side = -1.0 if side == 0 else 1.0
	_launch = start.orthonormalized()
	duration = maxf(seconds,0.001)
	_goal = goal
	sample(0.0,goal,false)

func _trail() -> void:
	if not _resin:
		_resin = SphereMesh.new()
		_resin.radial_segments = 7
		_resin.rings = 4
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 0.23
		material.emission_enabled = true
		material.emission = Color("e64715")
		material.emission_energy_multiplier = 0.43
		_resin.material = material
	_sap = MultiMesh.new()
	_sap.transform_format = MultiMesh.TRANSFORM_3D
	_sap.use_colors = true
	_sap.mesh = _resin
	_sap.instance_count = BEADS
	for i in BEADS:
		_sap.set_instance_color(i, Color("ffad34") if i%3 == 0 else Color("bc3932"))
	var stream := MultiMeshInstance3D.new()
	stream.multimesh = _sap
	stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(stream)

func _path(u: float) -> Vector3:
	var end := _goal + Vector3.UP*0.15
	var length := _launch.origin.distance_to(end)
	# A direct launch already clears the wing. It springs forward on a
	# lower, straighter trajectory than the two insects held by the tail.
	if _fresh:
		var spring := u*(1.34-0.34*u)
		var lift := minf(0.59,length*0.19)*4.0*u*(1.0-u)
		return _launch.origin.lerp(end,spring) + Vector3.UP*lift
	# Stored insects swing out around the wing before diving.
	var travel := u*u*(2.0-u)
	var arc := minf(1.12,length*0.29)*4.0*u*(1.0-u)
	var flare := smoothstep(0.0,0.28,u)*(1.0-smoothstep(0.28,1.0,u))
	var spread := _launch.basis.x*_side * minf(0.87,length*0.24) * flare
	return _launch.origin.lerp(end,travel) + Vector3.UP*arc + spread

# A lost airborne shot cannot be resurrected by a later target or contact.
# After landing the broodling belongs to the ground unit, not the old target.
func invalidate() -> void:
	if landed:
		return
	_invalid = true
	hide()

func sample(age: float, goal: Vector3, hit: bool) -> void:
	if _invalid:
		return
	var after := age-duration
	if after >= 0.0 and not hit and not landed:
		invalidate()
		return
	visible = age >= 0.0
	if not visible:
		return
	if not landed:
		_goal = goal
		landed = after >= 0.0
	var u := minf(1.0,age/duration)
	var bearing := _goal - _launch.origin
	var yaw := atan2(bearing.x,bearing.z)
	var forward := Basis(Vector3.UP,yaw)
	_sap.visible_instance_count = BEADS if after < 0 else 0
	splash.position = _goal
	splash.sample(after)
	if _handed_off:
		return
	if after >= OPEN_TIME:
		_handed_off = true
		# Finish the handoff even when the last opening frame was skipped.
		larva.position = _goal + Vector3.UP*0.12
		larva.basis = forward
		larva.pose(0.0,0.0)
		return
	if after >= 0.0:
		var spring := sin(PI*clampf(after/OPEN_TIME,0.0,1.0))
		var curl := 0.60*(1.0-smoothstep(0.0,OPEN_TIME,after))
		larva.position = _goal + Vector3.UP*(0.12+0.03*curl+0.045*spring)
		larva.basis = forward * Basis(Vector3.RIGHT,-0.29*spring)
		larva.pose(curl,0.0,0.64*spring)
		return
	larva.position = _path(u)
	var turn := _launch.basis.slerp(forward,smoothstep(0,0.64,u))
	if _fresh:
		larva.basis = turn*Basis(Vector3.RIGHT,0.58*sin(PI*u))*Basis(Vector3.BACK,TAU*u*_side)
	else:
		larva.basis = turn*Basis(Vector3.RIGHT,TAU*u)*Basis(Vector3.BACK,sin(PI*u)*0.61*_side)
	larva.pose(1.0-0.4*smoothstep(0.79,1.0,u),0.0)
	for i in BEADS:
		var t := (i+1.0)/BEADS
		var part := maxf(0,u-t*minf(0.41,0.076/duration))
		var a := 2.4*i + 11*age
		var offset := Vector3(cos(a),sin(a)*0.79-0.85*t,sin(a))*(0.034+t*0.152)
		var p := _path(part)+offset
		var r := (0.095-0.062*t) * smoothstep(0,0.11*t,part)*(1.0-smoothstep(0.78,1.0,u))
		var axis := (_path(part+0.002)-_path(part)).normalized()
		var b := Basis(Quaternion(Vector3.UP,axis)).scaled_local(Vector3(r,r*(1.0+(1.0-t)*2.1),r))
		_sap.set_instance_transform(i,Transform3D(b,p))
