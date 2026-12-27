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

func begin(tank_age: float, hull_age: float, scar: Vector3, contact: Vector3, airburst: bool) -> void:
	scars.set_shader_parameter("contact",Vector2(contact.x,contact.z))
	scars.set_shader_parameter("roof",not airburst)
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

func chain_snap(t: float, p: Vector3, side: float) -> void:
	_shower(t,p,12,4.7,Vector3(side*.8,.62,1.54),GOLD)
	var k := 1.-smoothstep(.014,.124,t)
	jets.glow(p,Vector3.ONE*.81,Color(1.,.49,.17,.79*k))
	jets.streak(p-Vector3.RIGHT*.45,p+Vector3.RIGHT*.45,.105,Color(.95,.98,1.,k))

## The incoming shot and the centre of the fireball share the strike point.
## Keep the leading edge short enough for the vehicle to emerge in pieces.
func air_hit(t: float, p: Vector3) -> void:
	if t<-.43 or t>1.37: return
	var speed := Vector3(33.,10.,-4.)
	if t<0.:
		var head := p+speed*t
		jets.glow(head,Vector3.ONE*.39,Color(1.,.95,.7,.96))
		jets.streak(head,head-speed*.082,.19,Color(1.,.33,.065,.88))
		jets.streak(head,head-speed*.057,.084,Color(1.,.95,.61,.98))
		return
	_flash(p,1.58,1.-smoothstep(.025,.19,t),GOLD)
	_shower(t,p,33,8.4,Vector3(2.2,.12,1.62),GOLD)
	_shower(t-.06,p+Vector3(.75,.41,.38),22,6.2,Vector3(.7,.52,2.),BLUE)
	for i in 26:
		var a := 2.4*i
		var u := (t-.022*(i%5))/(.74+.21*cos(2.7*a))
		if u<0. or u>=1.: continue
		var spread := (1.-pow(1.-u,4.))*(1.13+.56*cos(4.1*a))
		var dir := Vector3(cos(a),sin(a),.64*sin(5.1*a))
		var at := p+dir*spread+Vector3(.87*u,1.38*u*u,.96*u)
		var life := 1.-smoothstep(.34,1.,u)
		_puff(at,.38+.56*smoothstep(0.,.37,u)+.31*u,a,u,1.14-smoothstep(.11,.49,u),life*.96)

func roof_skid(age: float, frame: Transform3D) -> void:
	if age<0. or age>.92: return
	for side in [-1.,1.]:
		var p := frame*Vector3(1.01*side,2.46,-.91)
		p.y = .135
		_shower(age-(.048 if side>0. else 0.),p,14,5.,Vector3(-1.,.82,-1.94),GOLD)
		for i in 8:
			var u := fposmod(age*5.+i*.125,1.)
			var glow := 1.-smoothstep(.05,.57,age)
			var edge := p+Vector3(side*.45*u,.1*sin(u*PI),-.61*u)
			jets.streak(edge,edge+Vector3(-.27,.025,-.18),.055,Color(1.,.52,.08,glow*(1.-u)))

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
