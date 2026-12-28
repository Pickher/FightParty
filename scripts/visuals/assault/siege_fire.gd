extends Node3D
## The same time sample drives skin damage, flames and drifting embers.
## No particle history, shared material mutations or engine clock.
const IGNITE := [.02,.15,.08]
const STUMBLE := [1.86,2.26,2.06]
const Trails := preload("res://scripts/visuals/ground_trails.gd")
const BurnSurface := preload("res://scripts/visuals/assault/siege_fire_skin.gdshader")
const Plume := preload("res://scripts/visuals/assault/siege_fire_plume.gdshader")
const UP := Vector3.UP
const HOT := Color(1.,.31,.048)
const PATCHES := 10
const SMOKE := 6
static var _noise: Texture2D
var _crew: Array
var _bodies: Array[MeshInstance3D] = []
var _originals: Array[Material] = []
var _surfaces: Array[ShaderMaterial] = []
var _lights: Array[OmniLight3D] = []
var _sparks := Trails.new()
var _plumes := MultiMesh.new()
var _count := 0

func setup(crew: Array) -> void:
	_crew = crew
	if not _noise:
		var perlin := FastNoiseLite.new()
		perlin.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		perlin.frequency = .052
		perlin.fractal_octaves = 4
		var image := perlin.get_seamless_image(192,192)
		image.generate_mipmaps()
		_noise = ImageTexture.create_from_image(image)
	for person in crew:
		for body in person.root.find_children("*","MeshInstance3D",true,false):
			if body.skin:
				_bind(body)
				break
		var light := OmniLight3D.new()
		add_child(light)
		light.light_color = HOT
		light.omni_range = 1.73
		light.shadow_enabled = false
		_lights.append(light)
	var quad := QuadMesh.new()
	var dust := ShaderMaterial.new()
	dust.shader = Plume
	dust.set_shader_parameter("grain",_noise)
	quad.material = dust
	_plumes.transform_format = MultiMesh.TRANSFORM_3D
	_plumes.use_custom_data = true
	_plumes.mesh = quad
	_plumes.instance_count = (PATCHES+SMOKE)*crew.size()
	var batch := MultiMeshInstance3D.new()
	add_child(batch)
	batch.multimesh = _plumes
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	batch.custom_aabb = AABB(Vector3(-11,-1,-11),Vector3(22,7,22))
	add_child(_sparks)
	_sparks.setup(crew.size()*32)
	_sparks.custom_aabb = batch.custom_aabb
	sample(-1.)

func _bind(body: MeshInstance3D) -> void:
	_bodies.append(body)
	_originals.append(body.material_override)
	var base := body.mesh.surface_get_material(0) as StandardMaterial3D
	var skin := ShaderMaterial.new()
	skin.shader = BurnSurface
	skin.set_shader_parameter("paint",base.albedo_texture)
	skin.set_shader_parameter("panels",base.metallic_texture)
	skin.set_shader_parameter("relief",base.normal_texture)
	skin.set_shader_parameter("lamps",base.emission_texture)
	skin.set_shader_parameter("grain",_noise)
	_surfaces.append(skin)

func _puff(pos: Vector3, width: float, rise: Vector3, phase: float, seed_value: float, opacity: float, smoke: bool) -> void:
	if opacity<=.003: return
	# The second matrix column holds the full 3D path of the hot gas.
	var axes := Basis(Vector3.RIGHT*width,rise,Vector3.BACK)
	_plumes.set_instance_transform(_count,Transform3D(axes,pos))
	_plumes.set_instance_custom_data(_count,Color(phase,seed_value,float(smoke),opacity))
	_count += 1

func _burn(i: int, t: float, age: float) -> void:
	var rig: Transform3D = _crew[i].root.transform
	var pose: Array[Transform3D] = _crew[i].pose
	var hip := rig*pose[0].origin
	var neck := rig*pose[2].origin
	var chest := hip.lerp(neck,.61)
	var forward := rig.basis.z.normalized()
	var side := rig.basis.x.normalized()
	# A gust on ignition and a smaller flare on contact, followed by low
	# tongues on the fallen torso as the smoke outlives the open flame.
	var hit: float = age-STUMBLE[i]
	var run := smoothstep(.15,.52,age)*(1.-smoothstep(.02,.66,hit))
	var contact := smoothstep(.39,.62,hit)*(1.-smoothstep(.63,.87,hit))
	var wind := Vector3(-.09,0.,.04)-forward.slide(UP)*run*.52
	var strength := smoothstep(0.,.15,age)*(1.-smoothstep(3.11,3.88,t))
	var hot := strength*(1.-.55*smoothstep(.32,.83,hit)+.51*contact)
	var light := _lights[i]
	light.visible = strength>.001
	light.position = chest+UP*.21+wind*.23
	light.light_energy = hot*(1.13+.24*sin(35.*age)+.12*cos(57.*age))
	var ash := smoothstep(.14,.58,age)*(1.-smoothstep(3.23,4.,t))
	for j in SMOKE:
		var seed_value := float(i*SMOKE+j)
		var u := fposmod(age*(.98+.05*j)+seed_value*.618,1.)
		var center := chest.lerp(hip,.27*(j%3))
		center += wind*(.57+1.42*u)+UP*(.21+1.25*u)
		center += side*(.13+.15*u)*sin(j*11.3+age*4.)
		var size := .36+u*.67
		_puff(center,size,UP*size,u,seed_value,ash*sin(PI*u)*.55,true)
	if hot<=.001: return
	# The two shoulders and forearms move independently of the back and
	# thighs, so the actor's flailing silhouette stays readable.
	var anchors := [
		chest-forward*.174, hip-forward*.14, chest+forward*.135, hip+side*.14,
		rig*pose[6].origin, rig*pose[12].origin,
		rig*pose[7].origin.lerp(pose[8].origin,.45),
		rig*pose[13].origin.lerp(pose[14].origin,.45),
		hip.lerp(rig*pose[4].origin,.65), hip.lerp(rig*pose[10].origin,.65)
	]
	for j in PATCHES:
		var k := i*PATCHES+j
		var core := j<4
		var p: Vector3 = anchors[j]
		var burn := hot*smoothstep(j*.043,j*.043+.137,age)
		var flicker := 1.+.147*sin(21.*age+1.3*k)+.115*cos(36.*age+5.*k)
		var height := (.895 if core else .564)*(.35+.65*burn)*flicker
		var rise := (UP+wind+side*.132*sin(age*12.+k))*height
		p.y = maxf(p.y,.1)
		var width := (.418 if core else .249)*(.4+.6*burn)
		_puff(p,width,rise,age*(.95+.042*(k%6)),k,burn*.94,false)
		_sparks.glow(p+rise*.12,Vector3.ONE*width*.84,Color(HOT,.39*burn))
		for n in 2:
			var seed_value := k*2+n
			var u := fposmod(age*(1.73+.128*(k%5))+seed_value*.618,1.)
			var drift := wind+Vector3(.37*cos(seed_value*2.4),.68+.216*sin(k),.37*sin(seed_value*2.4))
			var tip := p+drift*u+UP*.175*u*u
			_sparks.streak(tip,tip-drift*.078,.013,Color(1.,.66-.418*u,.087,sin(PI*u)*burn))

func sample(t: float) -> void:
	_count = 0
	_sparks.begin()
	visible = t>=0. and t<4.
	for i in _crew.size():
		var age: float = t-IGNITE[i]
		var burning := age>0.
		_bodies[i].material_override = _surfaces[i] if burning else _originals[i]
		_lights[i].hide()
		if not burning: continue
		_surfaces[i].set_shader_parameter("burn",smoothstep(.07,STUMBLE[i]+.91,age))
		_surfaces[i].set_shader_parameter("heat",1.-smoothstep(3.02,4.,t))
		if visible: _burn(i,t,age)
	_plumes.visible_instance_count = _count
	_sparks.finish()
