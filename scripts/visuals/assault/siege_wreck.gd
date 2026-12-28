extends Node3D
## Trike only. Read poses from the intact rig, never from the previous
## wreck frame. All travel is in metres in the rig's +X forward frame.
const Chassis := preload("res://scripts/visuals/assault/siege_chassis.gd")
const Gear := preload("res://scripts/visuals/assault/siege_running_gear.gd")
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const G := 9.81

enum { BELLY, CANNON, FORK, RIGHT_SEAT, LEFT_SEAT, RIGHT_ARMOR, LEFT_ARMOR, WHEELS }
# Independent rigid clusters, ordered as above. The belly heaves and lands
# first. The shield plates break away from the two pillions and land flat.
const RELEASE := [.0, .043, .073, .056, .083, .028, .041]
const FLIGHT := [.428, .74, .595, .623, .531, .788, .69]
const PIVOT := [
	Vector3(.03,.595,0.), Vector3(.21,.646,0.), Vector3(.977,.747,0.),
	Vector3(-.682,.724,.558), Vector3(-.682,.724,-.558),
	Vector3(-.219,.558,.44), Vector3(-.219,.558,-.44)]
const LAND := [
	Vector3(.19,0.,-.04), Vector3(1.25,0.,1.15), Vector3(1.48,0.,-.92),
	Vector3(-.59,0.,1.13), Vector3(-.64,0.,-1.18),
	Vector3(.24,0.,1.85), Vector3(.39,0.,-1.86)]
const YAW := [.382,-.86,.46,1.04,-.65,-1.78,2.24]
const ROLL := [-.36,1.57,-1.57,2.05,-1.78,4.61,-4.61]
const WHEEL_THROW := [Vector3(3.06,0.,-1.25),Vector3(-.35,0.,-2.87),Vector3(-.86,0.,2.51)]
const WHEEL_AIR := [.709,.569,.807]
const ROLL_OUT := [1.15,1.42,.867]

var _rig: Node3D
var _sources: Array[MeshInstance3D] = []
var _copies: Array[MeshInstance3D] = []
var _cluster: Array[Node3D] = []
var _originals: Array[Node3D] = []
var _restore: Array[bool] = []
var _finishes := {}

func setup(rig: Node3D) -> void:
	hide()
	_rig = rig
	var cabin := rig.get("frame") as Chassis
	var gear := rig.get("gear") as Gear
	_originals = [rig.get("gun") as Node3D,cabin,gear]
	for i in WHEELS+WHEEL_THROW.size():
		var piece := Node3D.new()
		add_child(piece)
		_cluster.append(piece)
	_bind(BELLY,rig.get("mount"))
	for leg in rig.get("legs"): _bind(BELLY,leg)
	for group in [gear._links,cabin.beams,cabin.steps]:
		for part in group: _bind(BELLY,part)
	for part in [cabin.seats[2],cabin.rests[2],cabin.arm,cabin.switch,cabin.lever]:
		_bind(BELLY,part)
	for part in [rig.get("trunnion"),rig.get("tube"),cabin.hubs[0],cabin.hubs[1]]:
		_bind(CANNON,part)
	for part in [cabin.front,cabin.column,cabin.dock,cabin.stalk,gear._guards[0]]:
		_bind(FORK,part)
	for i in 2:
		_bind(RIGHT_SEAT+i,cabin.seats[i])
		_bind(RIGHT_SEAT+i,cabin.rests[i])
		_bind(RIGHT_SEAT+i,gear._guards[2-i])
		_bind(RIGHT_ARMOR+i,cabin.sills[i])
	for i in 3: _bind(WHEELS+i,gear._rollers[i])

# Only the wreck owns scorched materials. Keep the GLB textures, UVs and
# vertex-painted plates shared and never write to a live vehicle's material.
func _bind(group: int, part: MeshInstance3D) -> void:
	var copy := MeshInstance3D.new()
	copy.mesh = part.mesh
	var paint := part.get_active_material(0) as StandardMaterial3D
	if paint:
		if not _finishes.has(paint): _finishes[paint] = paint.duplicate()
		copy.material_override = _finishes[paint]
	_cluster[group].add_child(copy)
	_sources.append(part)
	_copies.append(copy)
	for child in part.get_children():
		if child is MeshInstance3D: _bind(group,child)

func _intact_pose() -> void:
	for i in _sources.size():
		var src := _sources[i]
		var at := src.transform
		var parent := src.get_parent_node_3d()
		while parent!=_rig:
			at = parent.transform*at
			parent = parent.get_parent_node_3d()
		_copies[i].transform = at
		_copies[i].visible = src.visible

# Vertical clearance of a rotating cluster around its own centre of mass.
# Use the original local boxes before rotating, not an axis-aligned union.
func _clearance(i: int, spin: Basis) -> float:
	var low := INF
	var cluster := _cluster[i]
	for j in cluster.get_child_count():
		var part := cluster.get_child(j) as MeshInstance3D
		var extent := (Transform3D(spin,Vector3.ZERO)*part.transform)*part.get_aabb()
		low = minf(low,extent.position.y)
	return (spin*PIVOT[i]).y-low

static func _bounce(after: float, period: float) -> float:
	var skip := minf(after,period)
	var settle := clampf(after-period,0.,period*.37)
	return .5*G*(skip*(period-skip)+settle*(period*.37-settle))

static func _brake(t: float, air: float, coast: float) -> float:
	var run := clampf((t-air)/coast,0.,1.)
	return (minf(t,air)+coast*run*(1.-.5*run))/(air+coast*.5)

func _throw(i: int, t: float) -> Transform3D:
	var age := maxf(0.,t-RELEASE[i])
	if age<=0.: return Transform3D.IDENTITY
	var duration: float = FLIGHT[i]
	var air := minf(age,duration)
	var after := age-air
	var u := air/duration
	var skid := _brake(age,duration,.42*duration)
	var wobble := sin(22.*after)*exp(-10.*after)
	var roll := float(ROLL[i])*u+.172*wobble*signf(ROLL[i])
	var spin := Basis(Y,YAW[i]*skid)*Basis(X,roll)
	var pivot: Vector3 = PIVOT[i]
	var center := pivot.lerp(LAND[i],skid)
	var floor_y := _clearance(i,spin)
	var end_y := floor_y if after>0. else _clearance(i,Basis(X,ROLL[i]))
	center.y = lerpf(pivot.y,end_y,u)+.5*G*air*(duration-air)
	center.y = maxf(center.y,floor_y)+_bounce(after,duration*.276)
	return Transform3D(spin,center-spin*pivot)

func _wheel(i: int, t: float) -> Transform3D:
	var age := maxf(0.,t-.061-.018*i)
	if age<=0.: return Transform3D.IDENTITY
	var rim := _cluster[WHEELS+i].get_child(0) as MeshInstance3D
	var source := rim.transform
	var radius := .345 if i==0 else .373
	var width := .12 if i==0 else .127
	var duration: float = WHEEL_AIR[i]
	var air := minf(age,duration)
	var after := age-air
	var u := air/duration
	var coast: float = ROLL_OUT[i]
	var f := _brake(age,duration,coast)
	var line: Vector3 = WHEEL_THROW[i]-source.origin
	line.y = 0.
	# Steer into the tangent while airborne. At touchdown, tread speed
	# matches travel; only the airborne part carries the extra initial spin.
	var steer := atan2(source.basis.z.x,source.basis.z.z)
	var yaw := lerp_angle(steer,atan2(-line.z,line.x),smoothstep(0.,.74,u))
	var roll := -line.length()*f/radius-(2.13+.51*i)*u*(2.-u)
	var tip := clampf((after-.13)/(coast-.13),0.,1.)
	var land := maxf(0.,after-coast)
	var lean := (.26*sin(PI*u)+.092*sin(14.*after)*(1.-tip)
			+PI*.5*tip*tip+.18*sin(24.*land)*exp(-9.*land))
	if i==1: lean = -lean
	var axes := Basis(Y,yaw)*Basis(X,lean)*Basis(Z,roll)*Basis(Y,-steer)
	var center := source.origin+line*f
	var side := absf(sin(lean))
	var upright := absf(cos(lean))
	# Contact moves from tread to shoulder to the face of the hub.
	center.y = maxf(radius*upright+.088*side,.9*radius*upright+width*side)
	center.y += .5*G*air*(duration-air)+_bounce(after,.24+.038*i)
	return Transform3D(axes,center-axes*source.origin)

func sample(t: float) -> void:
	if t<0.:
		if not _restore.is_empty():
			for i in _originals.size(): _originals[i].visible = _restore[i]
			_restore.clear()
		hide()
		return
	if _restore.is_empty():
		for part in _originals: _restore.append(part.visible)
	for part in _originals: part.hide()
	show()
	_intact_pose()
	var scorch := smoothstep(.018,.6,t)
	for source: StandardMaterial3D in _finishes:
		var paint: StandardMaterial3D = _finishes[source]
		paint.albedo_color = source.albedo_color*Color.WHITE.lerp(Color(.45,.36,.31),scorch)
		paint.emission_energy_multiplier = source.emission_energy_multiplier*(1.-smoothstep(.01,.19,t))
	for i in WHEELS: _cluster[i].transform = _throw(i,t)
	for i in 3: _cluster[WHEELS+i].transform = _wheel(i,t)
