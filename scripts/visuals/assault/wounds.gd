extends Node3D
## Deterministic bone-attached effects, including when seeking backwards or baking a sprite.
const Trails := preload("res://scripts/visuals/ground_trails.gd")
const Surface := preload("res://scripts/visuals/assault/scorch.gdshader")
const Plume := preload("res://scripts/visuals/assault/plume.gdshader")
const ANCHORS := ["Chest","Hips","UpperL","UpperR","ThighL","ThighR","ForeL","ForeR","ShinR","ShinL","Head"]
const ORANGE := Color("ff7724")
const ACID := Color("9af52c")
var mesh: MeshInstance3D
var skeleton: Skeleton3D
var surface := ShaderMaterial.new()
var flare := Trails.new()
var plumes := MultiMeshInstance3D.new()
var drops := MultiMeshInstance3D.new()
var light := OmniLight3D.new()
var used := 0
var liquid := 0
var pivot: Dictionary = {}

func setup(rig: Skeleton3D) -> void:
	skeleton = rig
	for bone in ANCHORS:
		pivot[bone] = rig.find_bone(bone)
	for part in rig.find_children("*","MeshInstance3D",true,false):
		if part.skin: mesh = part
	surface.shader = Surface
	surface.set_shader_parameter("original",mesh.mesh.surface_get_material(0).albedo_texture)
	add_child(flare)
	flare.setup(96)
	flare.custom_aabb = AABB(Vector3(-2,-.2,-2),Vector3(4,3.5,4))
	var quad := QuadMesh.new()
	var shader := ShaderMaterial.new()
	shader.shader = Plume
	quad.material = shader
	_batch(plumes,quad,36)
	var sphere := SphereMesh.new()
	sphere.radial_segments = 12
	sphere.rings = 6
	var slime := StandardMaterial3D.new()
	slime.albedo_color = Color("71ac27")
	slime.roughness = .21
	slime.metallic = .36
	sphere.material = slime
	_batch(drops,sphere,80)
	add_child(light)
	light.omni_range = 1.35
	light.light_energy = 0.

func _batch(layer: MultiMeshInstance3D, primitive: Mesh, capacity: int) -> void:
	add_child(layer)
	layer.multimesh = MultiMesh.new()
	layer.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	layer.multimesh.use_custom_data = true
	layer.multimesh.mesh = primitive
	layer.multimesh.instance_count = capacity
	layer.multimesh.visible_instance_count = 0
	layer.custom_aabb = flare.custom_aabb
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _joint(name_key: String) -> Vector3:
	return skeleton.get_bone_global_pose(pivot[name_key]).origin

func _puff(p: Vector3, size: Vector2, t: float, seed_value: float, smoke: bool, alpha: float) -> void:
	if alpha <= .001: return
	plumes.multimesh.set_instance_transform(used,Transform3D(Basis.from_scale(Vector3(size.x,size.y,1.)),p))
	plumes.multimesh.set_instance_custom_data(used,Color(t,seed_value,1. if smoke else 0.,alpha))
	used += 1

func _burn(u: float) -> void:
	var chest := _joint("Chest")
	var strength := smoothstep(.016,.18,u)*(1.-smoothstep(.635,.959,u))
	light.position = chest+.26*Vector3.RIGHT
	light.light_color = ORANGE
	light.light_energy = strength*(1.82+.3*sin(68.*u))
	var t := u*3.3
	for i in ANCHORS.size():
		var p := _joint(ANCHORS[i])
		var delay := i*.027 if i < 10 else .48
		var life := smoothstep(delay,delay+.143,u)*(1.-smoothstep(.68-.049*cos(i),.96-.054*sin(i),u))
		var side := Vector3(cos(i*9.2),0,sin(i*9.2))
		var span := (.48+.125*cos(i*6.+t*11.))*(1. if i<2 else .76)
		var height := span*(.51+.81*life)
		p += side*.092
		p.y = maxf(.04,p.y)
		_puff(p+Vector3.UP*(height*.32),Vector2(height*.52,height),t,i,false,.85*life)
		_puff(p-side*.218+Vector3.UP*(height*.26),Vector2(height*.36,height*.88),t*1.16,i+.28,false,.71*life)
		flare.glow(p,Vector3(.22,.34,.22)*life,Color(ORANGE,.41*life))
		var age := fposmod(t*1.16+i*.618,1.)
		var cloud := p+side*.091+Vector3(-age*.19,.16+age*.58,0.)
		_puff(cloud,Vector2.ONE*(.37+age*.48),t*.38,i,true,.76*sin(PI*age)*smoothstep(.13,.4,u)*(1.-smoothstep(.82,1.,u)))
	for i in 31:
		var age := fposmod(t*1.73+i*.618,1.)
		var p := _joint(ANCHORS[i%10])+Vector3(.295*cos(i*2.4)-age*.14,age*.68,.28*sin(i*2.4))
		flare.streak(p,p+Vector3(-.006,.025+.025*sin(i),.011),.012*strength,Color(1.,.45+.36*sin(i),.08,1.-age))

func _drop(p: Vector3, shape: Vector3) -> void:
	drops.multimesh.set_instance_transform(liquid,Transform3D(Basis.from_scale(shape),p))
	liquid += 1

func _corrode(u: float, dissolve: float) -> void:
	var chest := _joint("Chest")
	var active := smoothstep(.018,.141,u)*(1.-smoothstep(.678,.993,u))
	light.position = chest+.21*Vector3.RIGHT
	light.light_color = ACID
	light.light_energy = .98*active
	# Splash sticks to the armour first, then drips while the metal darkens.
	for i in 27:
		var origin := _joint(ANCHORS[i%10])
		var f := fposmod(u*4.2+i*.618,1.)
		var p := origin+Vector3(cos(i*2.4),0,sin(i*2.4))*(.122+.11*f)
		p.y = maxf(.015,p.y+.086-.68*f*f)
		var gain := active*sin(PI*f)
		var w := gain*(.043+.023*sin(i))
		if w>.001:
			_drop(p,Vector3(w,w*(1.4+f),w))
			flare.glow(p,Vector3.ONE*w*1.52,Color(ACID,gain))
	# Pool and corrosion marks remain stationary on the final frame.
	var pool := smoothstep(.45,.89,u)*(1.-dissolve)
	if pool<=0.: return
	var center := Vector3(chest.x,.012,chest.z)
	for i in 19:
		var d := Vector3(sin(i*2.4),0.,cos(i*2.4))
		var q := center+d*(.18+.23*absf(cos(i)))*pool
		var radius := (.23+.124*cos(i*7.3))*pool
		_drop(q,Vector3(radius*1.18,.024,radius))
		var age := fposmod(4.*u+i*.382,1.)
		if active>.01:
			_drop(q+Vector3.UP*.14*age,Vector3.ONE*.064*active*sin(PI*age))
		flare.glow(q,Vector3(.114,.067,.11),Color(ACID,.25*pool))
	for i in 7:
		var age := fposmod(u*2.71+i*.618,1.)
		var mist := center+Vector3(cos(i*2.4)*.34,.076+age*.46,sin(i*2.4)*.34)
		_puff(mist,Vector2(.21,.41),u,i,true,.75*sin(age*PI)*active*pool)
		flare.glow(mist,Vector3(.105,.29,.095),Color(ACID,.38*active*pool*sin(age*PI)))

func display(state: String, u: float, dissolve := 0.) -> void:
	visible = state in ["burn","corrode","death"]
	var weathered := state in ["burn","corrode"]
	mesh.material_override = surface if weathered or dissolve>0. else null
	if not visible: return
	used = 0
	liquid = 0
	flare.begin()
	light.light_energy = 0.
	var t := clampf(u,0.,1.)
	if weathered or dissolve>0.:
		surface.set_shader_parameter("dissolve",dissolve)
		surface.set_shader_parameter("clean",not weathered)
		surface.set_shader_parameter("acid",state=="corrode")
		surface.set_shader_parameter("progress",t)
	if state=="burn":
		_burn(t)
		if dissolve>0. and dissolve<1.:
			for i in 35:
				var f := clampf(1.63*dissolve-.63*fposmod(i*.618,1.),0.,1.)
				var p := _joint(ANCHORS[i%11])+Vector3(.135*cos(i*2.4)-.37*f,.06+.53*f,.135*sin(i*2.4))
				flare.streak(p,p+Vector3(-.023,.035,.009),.018,Color(1.,.56,.17,sin(PI*f)))
	elif state=="corrode":
		_corrode(t,dissolve)
	elif t>.62:
		var f := clampf((t-.62)/.38,0.,1.)
		for i in 8:
			var p := _joint("Chest")
			p.y = .064+f*.096
			p += Vector3(sin(i*2.4),0.,cos(i*2.4))*(.14+.38*f)
			_puff(p,Vector2(.45,.21),t*.73,i,true,.53*sin(PI*f))
	plumes.multimesh.visible_instance_count = used
	drops.multimesh.visible_instance_count = liquid
	flare.finish()
