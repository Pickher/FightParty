extends Node3D
## Two charged crescents suspend the ship's original storm sphere in the forward aperture.
const RIG_PATH := "res://assets/models/tempest/tempest_rig.glb"
const OrbShader = preload("res://scripts/visuals/tempest_sphere.gdshader")
const CurrentShader = preload("res://scripts/visuals/tempest_current.gdshader")
const GROUND := "tectonic_disruptor"
const AIR := "kinetic_overload"
const RECHARGE_START := 0.20
const RECHARGE_DURATION := 1.40
const WRECK_DURATION := 1.18
const MAX_BANK := 0.32
const HOVER := 0.25
const TURN_RATE := 2.20
const HOVER_HZ := 0.48
const FLIGHT_HZ := 0.71

# In the ship's frame (nose +X), in native model units per second and radians per second.
const BREAKUP := {
	"Hull":      [0.045, Vector3(-0.21, 0.49, 0.08), Vector3(0.30, 0.43, -0.66)],
	"CrescentL": [0.026, Vector3(0.35, 0.61, -0.94), Vector3(-1.56, 0.81, 0.46)],
	"CrescentR": [0.049, Vector3(0.23, 0.72, 0.84), Vector3(1.33, -0.93, 0.61)],
	"DriveL":    [0.009, Vector3(-0.93, 0.74, -0.32), Vector3(-1.74, 0.41, -1.25)],
	"DriveR":    [0.018, Vector3(-0.73, 0.52, 0.44), Vector3(1.46, -0.88, -1.05)]
}

var heading := 0.0
var wreck_age := -1.0
var model_root: Node3D
var _projection := Node3D.new()
var _facing := Node3D.new()
var _body := Node3D.new()
var _centered := Node3D.new()
var _joint := {}
var _rest := {}
var _socket: Node3D
var _orb: Node3D
var _feed: Node3D
var _currents: MeshInstance3D
var _jets: Array[MeshInstance3D] = []
var _orb_material := ShaderMaterial.new()
var _current_material := ShaderMaterial.new()
var _jet_material := ShaderMaterial.new()
var _fade_materials: Dictionary = {}
var _jet_shape: ArrayMesh
var _phase := 0.0
var _drive := 0.0
var _bank := 0.0
var _shot_age := INF
var _charge_age := INF
var _recharge_rate := 1.0
var _launch_heading := 0.0
var _death_charge := 1.0

func setup(model: PackedScene, bounds: AABB, initial_heading: float) -> bool:
	if model == null:
		return false
	model_root = model.instantiate() as Node3D
	if model_root == null:
		return false
	add_child(_projection)
	_projection.add_child(_facing)
	_facing.add_child(_body)
	_body.add_child(_centered)
	_centered.add_child(model_root)
	for key in BREAKUP:
		var section := model_root.find_child(key, true, false) as Node3D
		if section == null:
			return false
		_joint[key] = section
		_rest[key] = section.transform
	_socket = model_root.find_child("ChargeSocket", true, false) as Node3D
	_orb = model_root.find_child("ChargeOrb", true, false) as Node3D
	_feed = model_root.find_child("ChargeFeed", true, false) as Node3D
	var shell := model_root.find_child("ChargeOrbShell", true, false) as MeshInstance3D
	if _socket == null or _orb == null or _feed == null or shell == null:
		return false
	var original := shell.get_active_material(0) as BaseMaterial3D
	if original == null or original.albedo_texture == null:
		return false
	_orb_material.shader = OrbShader
	_orb_material.set_shader_parameter("sphere_paint", original.albedo_texture)
	shell.material_override = _orb_material
	_current_material.shader = CurrentShader
	_jet_material.shader = CurrentShader
	_jet_material.set_shader_parameter("exhaust",true)
	_currents = MeshInstance3D.new()
	_currents.name = "ChargingFilaments"
	_currents.mesh = _field_lines()
	_currents.material_override = _current_material
	model_root.add_child(_currents)
	_jet_shape = _exhaust_shape()
	for side in ["L", "R"]:
		for prefix in ["DrivePort", "KeelPort"]:
			var port := model_root.find_child(prefix + side, true, false) as Node3D
			if port == null:
				return false
			var jet := MeshInstance3D.new()
			jet.mesh = _jet_shape
			jet.material_override = _jet_material
			jet.name = "PlasmaExhaust"
			port.add_child(jet)
			_jets.append(jet)
	var diameter := maxf(0.001, maxf(bounds.size.x, bounds.size.z))
	_centered.scale = Vector3.ONE / diameter
	_centered.position = -bounds.get_center() / diameter
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var shear := 0.32*smoothstep(0.86,0.995,camera.global_basis.z.normalized().dot(Vector3.UP))
		_projection.basis = Basis(Vector3.RIGHT,Vector3(0.0,1.0,-shear),Vector3.BACK)
		_projection.position.z = HOVER*shear
	heading = initial_heading
	_launch_heading = heading
	_pose()
	return true

# A ribbon uses u along the flow, v across it; adjacent segments share an edge.
static func _append_ribbon(builder: SurfaceTool, points: PackedVector3Array, widths: PackedFloat32Array) -> void:
	var edge := PackedVector3Array()
	for i in points.size():
		var tangent := points[mini(i+1, points.size()-1)] - points[maxi(i-1,0)]
		edge.append(tangent.cross(Vector3.UP).normalized()*widths[i])
	for i in range(points.size()-1):
		for index in [0,1,2,1,3,2]:
			var k: int = i + (int(index) >> 1)
			var across: int = int(index) % 2
			builder.set_uv(Vector2(float(k)/(points.size()-1), float(across)))
			builder.add_vertex(points[k] + edge[k]*(-1.0 if across == 0 else 1.0))

func _field_lines() -> ArrayMesh:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := model_root.to_local(_socket.global_position)
	for hand in [-1.0,1.0]:
		for band in 2:
			var side: float = hand
			var start := Vector3(0.53 + 0.18*band,0.26,side*(0.50 - 0.15*band))
			var p1 := start + Vector3(0.070,0.12,-side*0.16)
			var p2 := center + Vector3(-0.075+0.14*band,0.075,-side*0.11)
			var path := PackedVector3Array()
			var widths := PackedFloat32Array()
			for station in 17:
				var t := float(station)/16.0
				path.append(start.bezier_interpolate(p1,p2,center,t))
				widths.append((0.010 if band == 0 else 0.006)*(0.6+0.4*sin(PI*t)))
			_append_ribbon(builder,path,widths)
	return builder.commit()

static func _exhaust_shape() -> ArrayMesh:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var path := PackedVector3Array([Vector3(0.012,0,0),Vector3(-0.013,0,0),Vector3(-0.074,0,0),
			Vector3(-0.17,0.007,0),Vector3(-0.245,0.013,0)])
	_append_ribbon(builder,path,PackedFloat32Array([0.025,0.050,0.032,0.013,0.002]))
	return builder.commit()

func advance(delta: float, desired_heading: float, distance: float, aim_heading: float = NAN) -> void:
	if delta <= 0.0:
		return
	if wreck_age >= 0.0:
		wreck_age += delta
	else:
		var previous := heading
		heading = rotate_toward(heading, desired_heading, TURN_RATE*delta)
		var turning := clampf(angle_difference(previous,heading)/delta*0.18,-MAX_BANK,MAX_BANK)
		_bank = lerpf(_bank,turning,1.0-exp(-4.0*delta))
		var speed := clampf(absf(distance)/delta,0.0,1.0)
		_drive = move_toward(_drive,speed,delta*(1.35 if speed > _drive else 0.95))
		_phase = fposmod(_phase+delta*lerpf(HOVER_HZ,FLIGHT_HZ,_drive),1.0)
		if is_finite(_shot_age):
			_shot_age += delta
			_charge_age = minf(RECHARGE_DURATION,_charge_age + _recharge_rate*delta)
		if is_finite(aim_heading) and _shot_age > 0.16:
			_launch_heading = aim_heading
	_pose()

func travel_phase() -> float:
	return _phase

func set_sprite_pose(facing: float, phase: float, moving: bool = false, shot_age: float = INF,
		death_age: float = -1.0, bank: float = 0.0) -> void:
	heading = facing
	_launch_heading = facing
	_phase = fposmod(phase,1.0)
	_drive = 1.0 if moving else 0.0
	_bank = clampf(bank,-MAX_BANK,MAX_BANK)
	_shot_age = shot_age
	_charge_age = shot_age
	_recharge_rate = 1.0
	wreck_age = death_age
	_death_charge = _charge()
	_pose()

func fire_at(mode: String, target_offset: Vector2, elapsed: float = 0.0, _side: int = 0) -> void:
	if wreck_age >= 0.0 or mode not in [GROUND,AIR]:
		return
	_shot_age = maxf(0.0,elapsed)
	_charge_age = _shot_age
	_recharge_rate = 1.0
	if not target_offset.is_zero_approx():
		_launch_heading = target_offset.angle()
	_pose()

# A native immediate air follow-up can arrive well inside a normal rearm cycle.
# Only the charge clock accelerates. The real shot and the hull impulse keep their time.
static func followup_recharge_rate(age: float, seconds_to_event: float) -> float:
	if age >= RECHARGE_DURATION or seconds_to_event <= 0.0:
		return 1.0
	return maxf(1.0,(RECHARGE_DURATION-age)/seconds_to_event)

func prepare_followup(seconds_to_event: float) -> void:
	if wreck_age < 0.0:
		_recharge_rate = followup_recharge_rate(_charge_age,seconds_to_event)

func recharge_age() -> float:
	return _charge_age

func muzzle_position() -> Vector3:
	return _socket.global_position

func muzzle_screen_offset(_mode: String = "", _side: int = 0) -> Vector2:
	var p := to_local(muzzle_position())
	return Vector2(p.x,p.z)

func muzzle_direction_world(_mode: String = "", _side: int = 0) -> Vector3:
	var direction := Vector2.from_angle(_launch_heading)
	return Vector3(direction.x,0,direction.y)

func destroy(elapsed: float = 0.0) -> void:
	if wreck_age >= 0.0:
		return
	_death_charge = _charge()
	wreck_age = maxf(elapsed,0.0)
	_pose()

func is_finished() -> bool:
	return wreck_age >= WRECK_DURATION

func _charge() -> float:
	return smoothstep(RECHARGE_START,RECHARGE_DURATION,_charge_age)

func _pose() -> void:
	_facing.rotation.y = -heading
	var wave := TAU*_phase
	_body.position.y = HOVER+lerpf(0.013,0.005,_drive)*sin(wave)
	_body.basis = Basis(Vector3.RIGHT,_bank+0.015*sin(wave)) * Basis(Vector3.BACK,-0.075*_drive)
	var dead := wreck_age >= 0.0
	var charge := _death_charge if dead else _charge()
	var erosion := smoothstep(0.01,0.19,wreck_age) if dead else 0.0
	var pulse := 0.5 + 0.5*sin(wave*2.0)
	_orb.visible = charge > 0.001 and erosion < 1.0
	var radius := maxf(0.001, pow(charge,0.71)*(1.0+0.018*pulse)*(1.0+0.17*erosion))
	_orb.scale = Vector3.ONE*radius
	_orb.rotation = Vector3(0.04*sin(wave),wave,0.08*sin(wave))
	_orb_material.set_shader_parameter("pulse",pulse)
	_orb_material.set_shader_parameter("erosion", erosion)
	_feed.visible = not dead or wreck_age < 0.11
	_feed.scale.x = lerpf(0.24,1.0,charge)
	var assembly := 0.0
	if not dead and _charge_age < RECHARGE_DURATION:
		assembly = smoothstep(0.12,0.32,_charge_age)*(1.0-smoothstep(0.87,RECHARGE_DURATION,_charge_age))
	_currents.visible = assembly > 0.001
	if _currents.visible:
		_current_material.set_shader_parameter("charge",assembly)
		_current_material.set_shader_parameter("flow",_charge_age*2.65)
	_jet_material.set_shader_parameter("charge",lerpf(0.22,0.86,_drive))
	_jet_material.set_shader_parameter("flow",wave*2.0)
	for i in _jets.size():
		var jet := _jets[i]
		jet.visible = not dead
		jet.scale.x = (0.25+0.80*_drive)*(1.0+0.07*sin(wave*2.0+i))
		jet.scale.z = 0.84+0.13*_drive
	_pose_sections(dead)

func _pose_sections(dead: bool) -> void:
	var kick := 0.0
	if not dead and is_finite(_shot_age):
		kick = (1.0-smoothstep(0.025,0.28,_shot_age))*smoothstep(0.0,0.025,_shot_age)
	for key in BREAKUP:
		var part: Node3D = _joint[key]
		var rest: Transform3D = _rest[key]
		if dead:
			var data: Array = BREAKUP[key]
			var t := maxf(0.0,wreck_age - float(data[0]))
			var velocity: Vector3 = data[1]
			var spin: Vector3 = data[2]
			rest.origin += velocity*t - Vector3.UP*0.67*t*t
			rest.basis = Basis(spin.normalized(),spin.length()*t)*rest.basis
		elif key == "CrescentL" or key == "CrescentR":
			var side := -1.0 if key == "CrescentL" else 1.0
			rest.basis = Basis(Vector3.UP,-side*0.067*kick)*rest.basis
		part.transform = rest
		part.visible = not is_finished()
	var opacity := 1.0-smoothstep(0.66,WRECK_DURATION,wreck_age) if dead else 1.0
	if opacity < 1.0 and _fade_materials.is_empty():
		for key in _joint:
			var mesh := model_root.find_child(String(key)+"Shell",true,false) as MeshInstance3D
			for i in mesh.mesh.get_surface_count():
				var source := mesh.mesh.surface_get_material(i) as BaseMaterial3D
				if not _fade_materials.has(source):
					var copy := source.duplicate() as BaseMaterial3D
					copy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					_fade_materials[source] = copy
				mesh.set_surface_override_material(i,_fade_materials[source])
	for copy: BaseMaterial3D in _fade_materials.values():
		copy.albedo_color.a = opacity
