extends Node3D
## Shared deterministic preview for the two converted soldiers, local +Z forward.
var body: Node3D
var player: AnimationPlayer
var skeleton: Skeleton3D
var _heavy: bool
var _stride: float
var _triggers: Array
var _launches: Array[Transform3D] = []
var _sockets: Array[int] = []
var _light := OmniLight3D.new()
var _flecks := MultiMeshInstance3D.new()
var _next := 0
var _materials: Array[StandardMaterial3D] = []
var _emission: Array[float] = []

func _bind(model: PackedScene, heavy: bool, stride: float, triggers: Array) -> void:
	_heavy = heavy
	_stride = stride
	_triggers = triggers
	body = model.instantiate()
	add_child(body)
	skeleton = body.get_node("Skeleton3D")
	player = body.get_node("AnimationPlayer")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var mesh: MeshInstance3D = skeleton.get_node("Converted")
	for i in mesh.mesh.get_surface_count():
		var mat: StandardMaterial3D = mesh.get_active_material(i).duplicate()
		mesh.set_surface_override_material(i,mat)
		_materials.append(mat)
		_emission.append(mat.emission_energy_multiplier)
	# Cache each launch before the arm recoils. Seeking backwards or skipping
	# a frame cannot drag an already airborne round along with the barrel.
	player.play("attack")
	for i in triggers.size():
		player.seek(triggers[i],true)
		var socket := skeleton.find_bone("MuzzleL" if heavy and i==1 else "MuzzleR")
		_sockets.append(socket)
		_launches.append(skeleton.get_bone_global_pose(socket))
	var bead := SphereMesh.new()
	bead.radial_segments = 12
	bead.rings = 6
	bead.radius = 1.
	bead.height = 2.
	# Fade each ellipsoid at grazing angles. Sparks have a white-hot core,
	# while the lower-alpha motes are dust settling on the floor.
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never;
void fragment() {
	float facing = max(0.,dot(NORMAL,VIEW));
	float hot = smoothstep(.6,.95,COLOR.a);
	ALBEDO = COLOR.rgb;
	EMISSION = hot*pow(facing,7.)*(vec3(.78)+.62*COLOR.rgb);
	ALPHA = COLOR.a*pow(facing,2.4);
}
"""
	_flecks.multimesh = MultiMesh.new()
	_flecks.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_flecks.multimesh.use_colors = true
	_flecks.multimesh.mesh = bead
	_flecks.multimesh.instance_count = 64
	_flecks.multimesh.custom_aabb = AABB(Vector3(-2.,-.1,-2.),Vector3(4.,3.5,6.7))
	_flecks.material_override = mat
	_flecks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flecks)
	_light.omni_range = 1.63 if heavy else 1.2
	_light.light_color = Color("9ef3ff") if heavy else Color("ffb755")
	add_child(_light)
	sample("idle",0.)

func sample(clip: String, seconds: float) -> void:
	if player.assigned_animation!=clip: player.play(clip)
	var t := clampf(seconds,0.,player.current_animation_length)
	player.seek(t,true)
	var u := t/player.current_animation_length
	body.position.z = _stride*u if clip=="move" else 0.
	var glow := 1.+.17*sin(TAU*u)
	if clip=="death": glow *= 1.-smoothstep(.25,.73,u)
	if clip=="hit": glow += 1.7*(1.-smoothstep(.12,.34,u))*smoothstep(.0,.12,u)
	for i in _materials.size():
		_materials[i].emission_energy_multiplier = _emission[i]*glow
	_next = 0
	_light.visible = false
	match clip:
		"attack":
			for i in _triggers.size(): _fire(i,t-_triggers[i])
		"hit":
			var chest := skeleton.get_bone_global_pose(skeleton.find_bone("Chest"))
			_sparks(chest.origin+Vector3(-.17,.19,.43 if _heavy else .31),Vector3.FORWARD,t-.016,.38)
		"death":
			_dust(Vector3(0.,0.,-.76),(u-.583)*player.current_animation_length)
	_flecks.multimesh.visible_instance_count = _next
	_flecks.visible = _next>0

func _bead(p: Vector3, axis: Vector3, radius: float, extent: float, tint: Color) -> void:
	if radius<.001 or tint.a<.01: return
	var up := Vector3.UP if absf(axis.normalized().y)<.998 else Vector3.RIGHT
	var matrix := Basis.looking_at(axis,up).scaled_local(Vector3(radius,radius,extent))
	_flecks.multimesh.set_instance_transform(_next,Transform3D(matrix,p))
	_flecks.multimesh.set_instance_color(_next,tint)
	_next+=1

func _fire(index: int, age: float) -> void:
	if age<0. or age>.37: return
	var socket := skeleton.get_bone_global_pose(_sockets[index])
	var launch := _launches[index]
	var direction := launch.basis.z.normalized()
	var bright := Color("baffff") if _heavy else Color("ffdf8c")
	var flame := Color("36bcff") if _heavy else Color("ff8f24")
	var flash := 1.-smoothstep(.012,.121 if _heavy else .075,age)
	if flash>0.:
		_light.visible = true
		_light.position = socket.origin+socket.basis.z*.19
		_light.light_energy = (3.3 if _heavy else 1.95)*flash
		var reach := (.46 if _heavy else .27)*flash
		_bead(socket.origin+socket.basis.z*reach*.65,socket.basis.z,reach*.305,reach*.81,bright)
		for i in 5:
			var a := TAU*i/5.+index+.36+age*8.
			var ray := socket.basis*Vector3(.44*sin(a),.44*cos(a),1.)
			_bead(socket.origin+ray*reach*.43,ray,reach*.128,reach*(.59+.17*cos(i*4.42+index)),flame)
	var flight := age/(.27 if _heavy else .101)
	if flight<1.:
		var p := launch.origin+direction*(.065+1.97*flight)
		if _heavy:
			p.y += .47*flight-.53*flight*flight
			direction.y += (.47-1.06*flight)/1.97
		var fade := 1.-smoothstep(.63,1.,flight)
		var size := (.105 if _heavy else .030)*fade
		_bead(p,direction,size,.144*fade,bright)
		_bead(p-.18*direction,direction,size*.61,.221*fade,flame)
	if _heavy: _sparks(launch.origin,direction,age,.29)

func _sparks(origin: Vector3, direction: Vector3, age: float, duration: float) -> void:
	var f := age/duration
	if f<=0. or f>=1.: return
	for i in 11:
		var angle := 2.4*i
		var ray := direction*(.37+.23*sin(i*9.13))+Vector3(.48*sin(angle),.62*cos(angle)+.29,0.)
		var p := origin+f*ray-Vector3.UP*.51*f*f
		var tint := Color("83ebff") if duration<.3 else Color("ffbe6f")
		_bead(p,ray-Vector3.UP*1.02*f,.013*(1.-f),.066*(1.-f),tint)

func _dust(origin: Vector3, age: float) -> void:
	if age<=0.: return
	for i in 32:
		var f := (age-.027*(i%4))/(.46+.19*sin(1.32*i))
		if f<=0. or f>=1.: continue
		var ray := Vector3(cos(2.4*i),0.,sin(2.4*i))
		var p := origin+ray*(.31+.61*f)
		p.y = .047+(.74+.41*sin(2.8*i))*f*(1.-f)
		var tint := Color("898276").lerp(Color("55553f"),.5+.46*cos(3.7*i))
		tint.a = .37*sin(PI*f)
		_bead(p,ray,.062+.053*f,.106+.074*f,tint)
