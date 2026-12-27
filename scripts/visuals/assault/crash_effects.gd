extends Node3D
## Time-addressable particles. Use fixed directions and times, so scrubbing
## through a detach or collision does not fire a second burst.
const Trails := preload("res://scripts/visuals/ground_trails.gd")
const PLUME := preload("res://scripts/visuals/assault/crash_cloud.gdshader")
const GOLD := Color(1.,.43,.064)
const BLUE := Color(.31,.86,1.)
const UP := Vector3.UP
const G := UP*4.905
static var _noise: Texture2D
var jets := Trails.new()
var clouds := MultiMeshInstance3D.new()
var lamps: Array[OmniLight3D] = []
var scars := ShaderMaterial.new()
var count := 0
var lit := 0

func setup() -> void:
	add_child(jets)
	jets.setup(320)
	add_child(clouds)
	if not _noise:
		var perlin := FastNoiseLite.new()
		perlin.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		perlin.frequency = .066
		perlin.fractal_octaves = 4
		var image := perlin.get_image(224,224)
		image.generate_mipmaps()
		_noise = ImageTexture.create_from_image(image)
	var marks := MeshInstance3D.new()
	var floor_patch := PlaneMesh.new()
	floor_patch.size = Vector2(25.,25.)
	scars.shader = preload("res://scripts/visuals/assault/crash_marks.gdshader")
	scars.set_shader_parameter("grain",_noise)
	floor_patch.material = scars
	marks.mesh = floor_patch
	marks.position.y = .012
	marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marks)
	var smoke := ShaderMaterial.new()
	smoke.shader = PLUME
	smoke.set_shader_parameter("turbulence",_noise)
	var quad := QuadMesh.new()
	quad.size = Vector2(2.,2.)
	quad.material = smoke
	var group := MultiMesh.new()
	group.transform_format = MultiMesh.TRANSFORM_3D
	group.use_custom_data = true
	group.mesh = quad
	group.instance_count = 160
	group.visible_instance_count = 0
	clouds.multimesh = group
	clouds.custom_aabb = AABB(Vector3(-18,-3,-15),Vector3(36,18,36))
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in 3:
		var lamp := OmniLight3D.new()
		lamp.omni_range = 6.
		lamp.shadow_enabled = false
		add_child(lamp)
		lamps.append(lamp)

func begin(tank_age: float, hull_age: float, scar: Vector3) -> void:
	scars.set_shader_parameter("tank_age",tank_age)
	scars.set_shader_parameter("hull_age",hull_age)
	scars.set_shader_parameter("scar",Vector2(scar.x,scar.z))
	count = 0
	lit = 0
	jets.begin()

func finish() -> void:
	clouds.multimesh.visible_instance_count = count
	for i in range(lit,lamps.size()): lamps[i].hide()
	jets.finish()

func _puff(p: Vector3, r: float, angle: float, age: float, heat: float, alpha: float) -> void:
	if alpha<.005 or r<=0.: return
	clouds.multimesh.set_instance_transform(count,Transform3D(Basis.from_scale(Vector3.ONE*r),p))
	clouds.multimesh.set_instance_custom_data(count,Color(angle,age,heat,alpha))
	count += 1

func _flash(p: Vector3, radius: float, strength: float, color: Color) -> void:
	if strength<.005: return
	jets.glow(p, Vector3.ONE*radius*1.85,Color(color,.76*strength))
	jets.glow(p, Vector3.ONE*radius*.81,Color(1.,.95,.75,strength))
	if lit>=lamps.size(): return
	var lamp := lamps[lit]
	lamp.show()
	lamp.position = p
	lamp.light_color = color
	lamp.light_energy = 5.6*strength
	lit += 1

func _shower(t: float, p: Vector3, amount: int, speed: float, drift: Vector3, color: Color) -> void:
	if t<0. or t>.78: return
	for i in amount:
		var a := i*2.39996
		var elapsed := t-.019*(i%5)
		var life := .28+.075*(i%6)
		if elapsed<0. or elapsed>life: continue
		var velocity := Vector3(cos(a),.19+.44*sin(a*4.65),sin(a))*speed*(.74+.23*cos(a*3.7))+drift
		var q := p+velocity*elapsed-G*elapsed*elapsed
		if q.y<.01: continue
		var b := q-(velocity-2.*G*elapsed)*minf(elapsed,.047)
		var burn := 1.-elapsed/life
		jets.streak(q,b,.038+.025*burn,Color(color,burn))
		jets.glow(q,Vector3.ONE*.069,Color(1.,.84,.50,burn))

func failure(t: float, p: Vector3, engine: Vector3) -> void:
	var age := t+.31
	if age<0. or age>1.54: return
	_shower(age,p,22,6.,Vector3(.2,.5,2.),BLUE)
	_flash(p,1.20,1.-smoothstep(.021,.19,age),BLUE)
	var fade := 1.-smoothstep(.01,.93,t)
	for i in 14:
		var u := i/14.
		if u*.39>age: continue
		var phase := i*2.4
		var offset := Vector3(.25*sin(phase)+.93*u,u*(.57+.23*cos(phase)), -u*3.46)
		_puff(engine+offset,.31+.49*u,phase,u,1.16-1.55*u,.88*fade*(1.-u))
	jets.glow(engine,Vector3.ONE*.84,Color(1.,.27,.055,fade))

func clamps(t: float, p: Vector3) -> void:
	for i in 2:
		var a := t+(.082 if i==0 else 0.)
		for z in [-1.12,.78]:
			var joint := p+Vector3(-1.52 if i==0 else 1.52,0.,z-4.7*(t-a))
			_shower(a,joint,10,4.,Vector3(0.,-.74,1.6),GOLD)
			if a>=0.: jets.glow(joint,Vector3.ONE*.61,Color(1.,.57,.14,1.-smoothstep(.01,.16,a)))
	_shower(t-.19,Vector3(-.39,5.15,.64),20,4.9,Vector3(0.,-1.,0.),GOLD)

func blast(t: float, p: Vector3, r: float) -> void:
	if t<0. or t>1.7: return
	_flash(p,r*1.25,1.-smoothstep(.048,.31,t),GOLD)
	_shower(t,p,27,4.5*r,Vector3(0.,.8,0.),GOLD)
	for i in 18:
		var a := i*2.4
		var u := (t-.042*(i%5))/(.93+.32*cos(a*3.3))
		if u<0. or u>1.: continue
		var spread := (1.-pow(1.-u,4.))*(.67+.27*cos(a*5.))
		var offset := Vector3(cos(a)*spread,u*(1.28+.6*sin(a*3.)),sin(a)*spread)
		var size := (.25+.44*smoothstep(0.,.3,u)+.24*u)*r
		_puff(p+offset*r,size,a,u,1.-smoothstep(.12,.56,u),.97*(1.-smoothstep(.29,1.,u)))

func impact(t: float, p: Vector3, v: Vector3, r: float) -> void:
	if t<0. or t>1.21: return
	_shower(t,p,23,6.2,v*.64,GOLD)
	for i in 24:
		var a := i*2.4
		var u := (t-.015*(i%5))/(.83+.25*cos(a*1.7))
		if u<0. or u>1.: continue
		var reach := (.18+2.72*(1.-pow(1.-u,3.)))*r
		var spot := p+Vector3(cos(a)*reach,u*(.53+.24*sin(a*3.)),sin(a)*reach)+.17*v
		_puff(spot,r*(.12+.72*sqrt(u)),a,u,-1.,.70*(1.-smoothstep(.16,1.,u)))

func scrape(t: float, p: Vector3, r: float) -> void:
	_shower(t,Vector3(p.x,.11,p.z),12,4.5*r,Vector3(-.5,.9,.45),GOLD)

func embers(t: float, p: Vector3, r: float) -> void:
	if t<0.: return
	var fade := smoothstep(.0,.37,t)*(1.-smoothstep(1.12,2.16,t))
	for i in 15:
		var u := fposmod(t*.89+i/15.,1.)
		var a := i*2.4
		var offset := Vector3(.4*sin(a)+u*u,3.*u,.5*cos(a))
		_puff(p+r*offset,r*(.39+.62*u),a,u,1.-smoothstep(.06,.35,u),fade*(1.-u))
	jets.glow(p,Vector3.ONE*r*1.27,Color(1.,.23,.02,fade*(.68+.18*sin(32.*t))))
