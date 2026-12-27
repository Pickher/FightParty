extends Node3D
## The cargo bay follows the original transport's Hull joint, including the VTOL flare.
## Local Y is up, +Z is the nose. Scale by 4 for the single-file gangway. The original aircraft mesh stays uniform.
const SHIP = preload("res://assets/models/expedition_transport/expedition_transport.glb")
const HINGE := Vector3(0,.1185,-.72)
const TOE := Vector3(0,0,-1.0785)
const DOOR_TOP := .548
const LIP := HINGE.y-.078
const HEADROOM := DOOR_TOP-.022-LIP
const CLEAR_WIDTH := .254
const BIND := Transform3D(Basis.IDENTITY,Vector3(0,.32,-.085))
const STROKE := .09
const DARK := Color("1a2330")
const FRAME := Color("424951")
const PLATE := Color("69737c")
const BONE := Color("d6c5aa")
const EDGE := Color("fbebca")
const BLUE := Color("3adbf8")
const SIGNAL := Color("ffac34")

var _plane: Node3D
var _player: AnimationPlayer
var _rig: Skeleton3D
var _hull: int
var _gimbal: int
var _gun: int
var _bore_offset: float
var _bay := Node3D.new()
var _ramp := Node3D.new()
var _slide := Node3D.new()
var _visor := Node3D.new()
var _gear := Node3D.new()
var _pistons: Array[Node3D] = []
var _shell := ShaderMaterial.new()
var _steel := ShaderMaterial.new()
var _builder: SurfaceTool
var _sockets: Dictionary = {}

func setup() -> void:
	_plane = SHIP.instantiate()
	add_child(_plane)
	_player = _plane.find_child("AnimationPlayer",true,false)
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_rig = _plane.find_child("Skeleton3D",true,false)
	_hull = _rig.find_bone("Hull")
	_gimbal = _rig.find_bone("Gimbal")
	_gun = _rig.find_bone("Cannon")
	for joint in _rig.get_children():
		if joint is BoneAttachment3D:
			for socket in joint.get_children():
				_sockets[String(socket.name)] = [joint.get_bone_idx(),socket.transform]
	# The bore runs below the gimbal pivot. Measure the offset in the bind pose.
	var muzzle_bind: Transform3D = _sockets.Muzzle[1]
	_bore_offset = (_rig.get_bone_rest(_gun)*muzzle_bind).origin.y
	_cut_bay(_rig.get_node("transport"))
	add_child(_bay)
	_bay.add_child(_ramp)
	_ramp.add_child(_slide)
	_bay.add_child(_visor)
	_bay.add_child(_gear)
	_ramp.position = Vector3(0,LIP,HINGE.z)
	_visor.position = Vector3(0,DOOR_TOP+.001,HINGE.z-.024)
	_steel.shader = Shader.new()
	_steel.shader.code = """
shader_type spatial;
render_mode cull_disabled;
uniform float burn = 0.;
void fragment(){
	ALBEDO = COLOR.rgb*mix(vec3(1.),vec3(.21,.16,.14),burn);
	EMISSION = COLOR.rgb * UV.x*(1.-burn);
	ROUGHNESS = .59;
	METALLIC = .21;
}"""
	_fuselage()
	_entry()
	_jacks()
	sample(0.)

## Frame of the cargo compartment, after sampling the hull animation.
func hull_frame() -> Transform3D:
	return _bay.transform

func mount(socket: String) -> Transform3D:
	var bind: Array = _sockets[socket]
	return _plane.transform * _rig.get_bone_global_pose(bind[0]) * bind[1]

## For a dedicated wreck instance with the bay already folded. The authored
## clip drives five separate rigid pieces, including their ground contacts.
func sample_breakup(seconds: float) -> void:
	if _player.assigned_animation != "death": _player.play("death")
	_player.seek(clampf(seconds,0.,_player.current_animation_length),true)
	var hull := _rig.get_bone_global_pose(_hull)*BIND.affine_inverse()
	_bay.transform = hull
	_shell.set_shader_parameter("hull_inv",hull.affine_inverse())
	_shell.set_shader_parameter("burn",smoothstep(.04,1.18,seconds))
	_steel.set_shader_parameter("burn",smoothstep(.22,1.08,seconds))

## Turn just the chin mount to the ground target without changing the flight direction.
func aim_cannon(target: Vector3, recoil: float) -> Transform3D:
	var hull := _plane.transform * _rig.get_bone_global_pose(_hull)
	var aim := hull.affine_inverse() * target - _rig.get_bone_pose_position(_gimbal)
	var pitch := atan2(-aim.y,Vector2(aim.x,aim.z).length())
	pitch += asin(clampf(_bore_offset/maxf(.00001,aim.length()),-1.,1.))
	var yaw := atan2(aim.x,aim.z)
	_rig.set_bone_pose_rotation(_gimbal,Quaternion(Vector3.UP,yaw)*Quaternion(Vector3.RIGHT,pitch))
	_rig.set_bone_pose_position(_gun,_rig.get_bone_rest(_gun).origin - Vector3.BACK * (.035*recoil))
	return mount("Muzzle")

## After sampling the flight pose, deflect both engine pods and their
## attached nozzle sockets together. Do not accumulate rotation on pause.
func vector_thrust(power: float) -> void:
	for i in [0,1]:
		var name_suffix := "L" if i==0 else "R"
		var pod := _rig.find_bone("Pod"+name_suffix)
		var rudder := _rig.find_bone("Rudder"+name_suffix)
		_rig.set_bone_pose_rotation(pod,_rig.get_bone_pose_rotation(pod)*Quaternion(Vector3.RIGHT,.31*power))
		_rig.set_bone_pose_rotation(rudder,_rig.get_bone_pose_rotation(rudder)*Quaternion(Vector3.BACK,(.125 if i==0 else -.125)*power))

func sample(door: float, flight: float = 0.) -> void:
	var lift := clampf(flight,0.,1.)
	if _player.assigned_animation != "land": _player.play("land")
	_player.seek(_player.current_animation_length*(.5+.5*lift),true)
	var hull := _rig.get_bone_global_pose(_hull)*BIND.affine_inverse()
	# Remove the residual nose bob when the crew walks on the ramp.
	var parked := Transform3D(Basis.IDENTITY,Vector3(0,HINGE.y-LIP,0))
	_plane.transform = (parked*hull.affine_inverse()).interpolate_with(Transform3D.IDENTITY,smoothstep(0.,.48,lift))
	_bay.transform = _plane.transform*hull
	_shell.set_shader_parameter("hull_inv",hull.affine_inverse())
	_gear.position.y = .236*smoothstep(0.,.56,lift)
	_gear.visible = lift < .56
	var open := clampf(door,0.,1.)
	_visor.rotation.x = lerpf(-PI*.5,.16,smoothstep(0.,.23,open))
	_ramp.rotation.x = lerpf(PI*.5,-atan2(HINGE.y,HINGE.z-TOE.z),smoothstep(.145,.78,open))
	_slide.position.z = -STROKE*smoothstep(.62,1.,open)
	for i in 2:
		var ram := _pistons[i]
		var pivot := _ramp.transform * Vector3(ram.position.x,-.012,-.123)
		var span := pivot-ram.position
		ram.basis = Basis(Quaternion(Vector3.BACK,span.normalized()))
		ram.get_child(1).scale.z = span.length()

# The source is a single skinned surface. Cut only the hidden belly inside the
# new bulkhead, while preserving the supplied paint, normal, ORM and lamp maps.
func _cut_bay(mesh: MeshInstance3D) -> void:
	var paint: StandardMaterial3D = mesh.get_active_material(0)
	_shell.shader = Shader.new()
	_shell.shader.code = """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D paint_map : source_color;
uniform sampler2D panel_map;
uniform sampler2D relief : hint_normal;
uniform sampler2D lamps : source_color;
uniform mat4 hull_inv;
uniform float cut_height;
uniform float burn = 0.;
varying vec3 hull;
void vertex(){ hull=(hull_inv*vec4(VERTEX,1.)).xyz; }
void fragment(){
	if(hull.z < -.137 && abs(hull.x)<.15 && hull.y<cut_height) discard;
	ALBEDO=texture(paint_map,UV).rgb;
	vec3 p=texture(panel_map,UV).rgb;
	ROUGHNESS=p.g;
	METALLIC=p.b;
	NORMAL_MAP=texture(relief,UV).rgb;
	EMISSION=texture(lamps,UV).rgb;
	if (burn>0.) {
		float scorch = smoothstep(.0,.98,burn*(1.36-.54*p.g)+.1*sin(UV.x*48.+UV.y*22.));
		ALBEDO*=mix(vec3(1.),vec3(.22,.16,.135),scorch);
		ROUGHNESS=mix(ROUGHNESS,.94,scorch);
		EMISSION*=1.-smoothstep(.0,.26,burn);
	}
}"""
	_shell.set_shader_parameter("cut_height",DOOR_TOP+.007)
	_shell.set_shader_parameter("paint_map",paint.albedo_texture)
	_shell.set_shader_parameter("panel_map",paint.metallic_texture)
	_shell.set_shader_parameter("relief",paint.normal_texture)
	_shell.set_shader_parameter("lamps",paint.emission_texture)
	mesh.set_surface_override_material(0,_shell)

# Static panel geometry is batched by moving link. All coordinates are metres.
func _begin() -> void:
	_builder = SurfaceTool.new()
	_builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	_builder.set_material(_steel)

func _finish(parent: Node3D) -> void:
	var panel := MeshInstance3D.new()
	panel.mesh = _builder.commit()
	parent.add_child(panel)
	_builder = null

func _face(a: Vector3,b: Vector3,c: Vector3,d: Vector3,color: Color) -> void:
	var normal := (b-a).cross(c-a).normalized()
	_builder.set_color(color)
	_builder.set_normal(normal)
	_builder.set_uv(Vector2(.95 if color==BLUE or color==SIGNAL else 0.,0.))
	for point in [a,c,b]:
		_builder.add_vertex(point)
	if d != c:
		for point in [a,d,c]:
			_builder.add_vertex(point)

func _plate(center: Vector3, dimensions: Vector3, color: Color, rotation := Basis.IDENTITY) -> void:
	var x := rotation.x*dimensions.x*.5
	var y := rotation.y*dimensions.y*.5
	var z := rotation.z*dimensions.z*.5
	for s in [-1.,1.]:
		var v := center+z*float(s)
		_face(v-x-y*s,v+x-y*s,v+x+y*s,v-x+y*s,color)
		v = center+y*float(s)
		_face(v-x-z*s,v-x+z*s,v+x+z*s,v+x-z*s,color)
		v = center+x*float(s)
		_face(v-y-z*s,v+y-z*s,v+y+z*s,v-y+z*s,color)

func _loop(z: float,x: float,y0: float,y1: float,corner: float) -> PackedVector3Array:
	var d := x-corner
	return PackedVector3Array([Vector3(-d,y0,z),Vector3(d,y0,z),Vector3(x,y0+corner,z),Vector3(x,y1-corner,z),
		Vector3(d,y1,z),Vector3(-d,y1,z),Vector3(-x,y1-corner,z),Vector3(-x,y0+corner,z)])

func _join(a: PackedVector3Array,b: PackedVector3Array,color: Color,paint := false) -> void:
	for i in 8:
		var j := (i+1)%8
		_face(a[i],a[j],b[j],b[i],Color("736856") if paint and i in [3,4,5] else color)

# A chamfered cheek follows the side taper instead of intersecting the engine pylons.
func _cheek(side: float,outline: Array,rise: float,top: Color) -> void:
	var base: Array[Vector3] = []
	var rim: Array[Vector3] = []
	var center := Vector3.ZERO
	for pair in outline:
		var x: float = .192+.103*(pair[0]+.681)
		var q := Vector3(x*side,pair[1],pair[0])
		base.append(q)
		center += q/outline.size()
	var axis := Vector3(side*rise,0.,0.)
	for v in base:
		rim.append(v.lerp(center,.071)+axis)
	for i in base.size():
		var j := (i+1)%base.size()
		_face(base[i],base[j],rim[j],rim[i],PLATE)
		if side>0.:
			_face(rim[i],rim[j],center+axis,center+axis,top)
		else:
			_face(rim[j],rim[i],center+axis,center+axis,top)

# Follow the roof taper between the tail fins. Recessed grilles and separate
# spine panels break up the raised hatch housing without widening the body.
func _roof() -> void:
	var spine := Color("837562")
	var rim := Color("605b54")
	var fore := Basis(Vector3.RIGHT,.097)
	var aft := Basis(Vector3.RIGHT,.037)
	for side in [-1.,1.]:
		var s := float(side)
		_plate(Vector3(s*.108,.610,-.553),Vector3(.045,.011,.239),rim,aft)
		_plate(Vector3(s*.107,.616,-.552),Vector3(.022,.004,.187),spine,aft)
		_plate(Vector3(s*.113,.589,-.273),Vector3(.063,.012,.257),spine,fore)
		_plate(Vector3(s*.061,.613,-.54),Vector3(.041,.016,.213),FRAME,aft)
		_plate(Vector3(s*.061,.622,-.55),Vector3(.025,.004,.152),DARK,aft)
		for i in 6:
			_plate(Vector3(s*.061,.627-.0009*i,-.612+.024*i),Vector3(.023,.006,.011),PLATE,aft)
		_plate(Vector3(s*.061,.631,-.652),Vector3(.024,.004,.01),BLUE,aft)
	_plate(Vector3(0,.602,-.27),Vector3(.146,.024,.247),rim,fore)
	_plate(Vector3(0,.616,-.27),Vector3(.129,.006,.213),spine,fore)
	_plate(Vector3(0,.621,-.48),Vector3(.072,.026,.268),spine,aft)
	_plate(Vector3(0,.636,-.493),Vector3(.039,.006,.168),FRAME,aft)
	_plate(Vector3(0,.64,-.5),Vector3(.014,.004,.1),BLUE,aft)
	_plate(Vector3(0,.621,-.656),Vector3(.081,.027,.054),PLATE,aft)

func _fuselage() -> void:
	_begin()
	# A lowered sill and a raised lintel preserve helmet clearance. Only the
	# enclosed passage rises between the fins, not the wings or the hull.
	var mouth := _loop(-.72,.14,LIP,DOOR_TOP,.019)
	var sides := _loop(-.72,.164,.017,.571,.033)
	_join(mouth,sides,PLATE)
	_join(_loop(-.719,.17,.012,.59,.042),sides,DARK)
	var stern := _loop(-.681,.192,.008,.61,.055)
	_join(_loop(-.719,.17,.012,.59,.042),stern,BONE)
	var middle := _loop(-.41,.22,.009,.6,.061)
	_join(stern,middle,FRAME,true)
	_join(middle,_loop(-.122,.209,.015,.572,.043),FRAME,true)
	_join(_loop(-.122,.209,.015,.572,.043),_loop(.15,.164,.12,.39,.056),FRAME,true)
	_roof()
	_join(_loop(-.152,.14,LIP,DOOR_TOP,.019),mouth,DARK)
	_plate(Vector3(0,.29,-.139),Vector3(.301,.535,.031),DARK)
	_plate(Vector3(0,.29,-.159),Vector3(.206,.412,.013),FRAME)
	_plate(Vector3(0,.29,-.167),Vector3(.186,.395,.012),DARK)
	_plate(Vector3(0,.29,-.174),Vector3(.004,.39,.004),FRAME)
	_plate(Vector3(0,DOOR_TOP+.012,-.718),Vector3(.113,.009,.012),BLUE)
	for i in 4:
		var z := -.688+i*.129
		var outer := _loop(z,.141,LIP-.001,DOOR_TOP,.018)
		var inner := _loop(z,.131,LIP,DOOR_TOP-.014,.031)
		_join(inner,outer,FRAME)
		_join(_loop(z+.011,.131,LIP,DOOR_TOP-.014,.031),inner,PLATE)
		_join(_loop(z+.011,.141,LIP-.001,DOOR_TOP,.018),_loop(z+.011,.131,LIP,DOOR_TOP-.014,.031),FRAME)
		_plate(Vector3(0,DOOR_TOP-.02,z),Vector3(.12,.004,.01),BLUE)
		for sign_x in [-1.,1.]:
			_plate(Vector3((CLEAR_WIDTH*.5+.002)*sign_x,.32,z),Vector3(.004,.08,.006),BLUE)
	for s in [-1.,1.]:
		var side := float(s)
		var sweep := Basis(Vector3.UP,.103*side)
		var forward := Basis(Vector3.UP,-.038*side)
		_plate(Vector3(.219*side,.207,-.275),Vector3(.012,.255,.241),DARK,forward)
		_plate(Vector3(.226*side,.217,-.275),Vector3(.008,.21,.213),PLATE,forward)
		_plate(Vector3(.232*side,.217,-.275),Vector3(.01,.178,.195),FRAME,forward)
		_plate(Vector3(.239*side,.196,-.276),Vector3(.006,.048,.155),DARK,forward)
		for j in 3:
			_plate(Vector3(.245*side,.196,-.318+.04*j),Vector3(.008,.035,.018),BONE,forward*Basis(Vector3.RIGHT,-.42))
		_plate(Vector3(.235*side,.097,-.275),Vector3(.01,.015,.18),PLATE,forward)
		_cheek(side,[[-.68,.345],[-.627,.386],[-.409,.386],[-.409,.146],[-.572,.128],[-.68,.194]],.01,DARK)
		_cheek(side,[[-.68,.343],[-.615,.379],[-.418,.379],[-.418,.322],[-.63,.302],[-.68,.318]],.024,BONE)
		_cheek(side,[[-.666,.291],[-.413,.307],[-.413,.155],[-.574,.141],[-.666,.204]],.019,FRAME)
		_plate(Vector3(.229*side,.252,-.547),Vector3(.009,.025,.167),DARK,sweep)
		_plate(Vector3(.234*side,.252,-.547),Vector3(.004,.009,.145),BLUE,sweep)
		for i in 4:
			_plate(Vector3((.225+i*.003)*side,.193,-.569+.027*i),Vector3(.006,.038,.014),DARK,sweep*Basis(Vector3.RIGHT,-.42))
		_plate(Vector3(.154*side,.312,-.722),Vector3(.009,.18,.005),BLUE)
		_plate(Vector3(.105*side,LIP+.001,-.441),Vector3(.007,.003,.55),SIGNAL)
	_finish(_bay)

func _entry() -> void:
	_begin()
	_plate(Vector3(0,-.018,-.16),Vector3(.268,.027,.322),FRAME)
	_plate(Vector3(0,-.032,-.16),Vector3(.238,.009,.286),BONE)
	_plate(Vector3(0,-.039,-.17),Vector3(.183,.008,.208),PLATE)
	_plate(Vector3(0,-.044,-.218),Vector3(.119,.005,.016),DARK)
	_plate(Vector3(0,-.047,-.218),Vector3(.089,.005,.006),BLUE)
	for s in [-1.,1.]:
		var side := float(s)
		_plate(Vector3(side*.136,.003,-.16),Vector3(.015,.037,.318),PLATE)
		_plate(Vector3(side*.131,.023,-.162),Vector3(.014,.006,.265),SIGNAL)
		for i in 9:
			_plate(Vector3(.064*side,-.003,-.024-.021*i),Vector3(.1,.004,.009),DARK)
		_plate(Vector3(side*.136,-.019,-.126),Vector3(.031,.026,.04),DARK)
		_plate(Vector3(side*.065,-.046,-.143),Vector3(.029,.006,.139),BONE,Basis(Vector3.UP,.26*side))
	_finish(_ramp)
	_begin()
	# The telescopic floor rides above the back of the door.
	var length := (TOE-HINGE).length()-STROKE
	_plate(Vector3(0,-.006,-.5*length),Vector3(.252,.012,length),DARK)
	for i in 13:
		var z := -.021-.021*i
		_plate(Vector3(0,.0002,z),Vector3(.216,.002,.015),FRAME)
	for s in [-1.,1.]:
		var side := float(s)
		_plate(Vector3(.123*side,0,-.5*length),Vector3(.012,.017,length),PLATE)
		_plate(Vector3(.116*side,.009,-.5*length),Vector3(.007,.004,length-.015),BLUE)
		for i in 3:
			_plate(Vector3(.018*side,.002,-.075-.09*i),Vector3(.043,.001,.008),SIGNAL,Basis(Vector3.UP,.46*side))
	_plate(Vector3(0,0,-length+.007),Vector3(.236,.005,.012),SIGNAL)
	_finish(_slide)
	_begin()
	# The upper leaf closes over the shorter ramp, then lifts into an awning.
	var span := DOOR_TOP-LIP-.316
	_plate(Vector3(0,.001,-span*.5),Vector3(.273,.016,span),FRAME)
	_plate(Vector3(0,.01,-span*.5),Vector3(.247,.012,span-.018),BONE)
	_plate(Vector3(0,.018,-span*.52),Vector3(.138,.007,.056),PLATE)
	_plate(Vector3(0,.023,-span*.52),Vector3(.094,.004,.012),BLUE)
	_plate(Vector3(0,-.009,-span+.01),Vector3(.178,.006,.006),BLUE)
	_finish(_visor)

func _jacks() -> void:
	_begin()
	for s in [-1.,1.]:
		var side := float(s)
		for pivot in [Vector3(.16*side,-.078,-.456),Vector3(.126*side,-.078,.092)]:
			_plate(pivot+Vector3.UP*.013,Vector3(.069,.026,.132),DARK)
			_plate(pivot+Vector3.UP*.029,Vector3(.055,.013,.107),PLATE)
			_plate(pivot+Vector3.UP*.089,Vector3(.029,.119,.035),FRAME)
			_plate(pivot+Vector3.UP*.101,Vector3(.037,.076,.05),PLATE)
			_plate(pivot+Vector3(.019*side,.083,0),Vector3(.004,.013,.046),SIGNAL)
			if pivot.z>0.:
				_plate(pivot+Vector3.UP*.173,Vector3(.034,.176,.044),PLATE)
				_plate(pivot+Vector3.UP*.201,Vector3(.05,.091,.07),DARK)
				_plate(pivot+Vector3(0,.13,-.056),Vector3(.022,.21,.023),FRAME,Basis(Vector3.RIGHT,-.57))
	_finish(_gear)
	for s in [-1.,1.]:
		var ram := Node3D.new()
		ram.position = Vector3(.152*s,.303,-.726)
		_bay.add_child(ram)
		_pistons.append(ram)
		_begin()
		_plate(Vector3(0,0,.062),Vector3(.019,.019,.124),DARK)
		_plate(Vector3(0,0,.063),Vector3(.021,.021,.085),PLATE)
		_plate(Vector3(0,0,.111),Vector3(.021,.021,.01),SIGNAL)
		_finish(ram)
		_begin()
		_plate(Vector3(0,0,.5),Vector3(.011,.011,1.),EDGE)
		_finish(ram)
