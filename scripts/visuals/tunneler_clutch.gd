extends Node3D
## Six cysts released by a host. The two large sacs burst at HATCH, when their occupants appear.
## All coordinates are relative to this node. Locusts are separate actors.
const Host = preload("res://scripts/visuals/tunneler_actor.gd")
const Membrane = preload("res://scripts/visuals/tunneler_clutch.gdshader")
const HATCH := [.83,.89]
const DURATION := 1.80
const FLIGHT := [.31,.31,.34,.375,.408,.386]
const RADII := [.156,.16,.073,.076,.095,.09]
const DROPS := 12
const BURST_DROPS := 9
# Semi-axes in cells, along width, spine and height of the braced locust.
const FULL := Vector3(.208,.302,.165)
const RUPTURE := .082
const ROLL_DISTANCE := .12
static var _skin: SphereMesh
static var _glob: SphereMesh
var _sacs: MultiMesh
var _fluid: MultiMesh
var _phase: float
var _count := 0
var _spots := 0


func _batch(mesh: Mesh, capacity: int, custom: bool) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = custom
	batch.use_colors = not custom
	batch.mesh = mesh
	batch.instance_count = capacity
	batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.extra_cull_margin = .48
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return batch


func setup(seed_value: int = 0) -> void:
	if _sacs:
		return
	_phase = fposmod(seed_value*2.399963,TAU)
	if not _skin:
		_skin = SphereMesh.new()
		_skin.radius = 1.
		_skin.height = 2.
		_skin.radial_segments = 26
		_skin.rings = 13
		var coat := ShaderMaterial.new()
		coat.shader = Membrane
		_skin.material = coat
		_glob = SphereMesh.new()
		_glob.radius = 1.
		_glob.height = 2.
		_glob.radial_segments = 8
		_glob.rings = 3
		var wet := StandardMaterial3D.new()
		wet.vertex_color_use_as_albedo = true
		wet.roughness = .26
		_glob.material = wet
	_sacs = _batch(_skin,RADII.size(),true)
	_fluid = _batch(_glob,RADII.size()*(DROPS+6)+HATCH.size()*BURST_DROPS,false)


func _globule(at: Vector3, frame: Basis, color: Color) -> void:
	_fluid.set_instance_transform(_spots,Transform3D(frame,at))
	_fluid.set_instance_color(_spots,color)
	_spots += 1


# Droplets start at the former surface. Their different speeds and angles give
# the break a ragged outline without leaving a hinged shell around the insect.
func _burst(at: Vector3, facing: Basis, radius: float, phase: float, age: float) -> void:
	if age < .0 or age >= .23:
		return
	for k in BURST_DROPS:
		var a := phase+2.4*k+.49*sin(phase+4.7*k)
		var life := .163+.053*sin(3.6*a)
		var u := age/life
		if u >= 1.:
			continue
		var dir := Vector3(cos(a),0.,sin(a))
		var rim := Vector3(FULL.x*dir.x,0.,FULL.y*dir.z)
		var reach := u*(1.64+.7*sin(a*5.))
		var h := (1.-u)*(1.03+.56*cos(2.7*a)+u*(3.+2.9*sin(4.3*a)))
		var size := radius*(.18+.07*sin(k*3.7+phase))*(1.-smoothstep(.12,1.,u))
		var shape := Vector3(1.91-.92*u,.84,.75)*size
		var axis := facing*Basis(Vector3.UP,-a)*Basis(Vector3.BACK,.43*cos(a*5.)-u)
		_globule(at+facing*(rim+(dir*reach+Vector3.UP*h)*radius),axis.scaled_local(shape),Color(.74,.086,.146))


# Keep the wet contact marks from the initial landing.
func _splash(at: Vector3, radius: float, phase: float, age: float, fade: float, large: bool) -> void:
	if age < 0. or fade <= .001:
		return
	var size := radius*fade
	var stain := smoothstep(.0,.084,age)+.27*smoothstep(.26,.42,age)
	var hue := Color(.45,.083,.118).lerp(Color(.16,.032,.053),smoothstep(.07,.93,age))
	# Several overlapping blisters leave an uneven wet ring under the sac.
	for j in 6:
		var a := phase+2.4*j
		var spread := stain*(1.06 if j == 0 else .48+.19*sin(2.73*a))
		var bleed := Vector3(cos(a),0.,sin(a))*stain*size*(.71+.25*cos(a*1.4))
		var scales := Vector3(1.12*spread+.01,.033+.007*cos(a),.88*spread+.01)*size
		_globule(at if j == 0 else at+bleed,Basis(Vector3.UP,a).scaled_local(scales),hue)
	for k in range(6 if large else DROPS):
		var split := k >= 6
		var t := age-.39 if split else age
		if t <= .0:
			continue
		var a := k*2.4+phase
		var dir := Vector3(cos(a),0.,sin(a))
		var speed := .88+.34*sin(a*5.)
		var span := (.17+.06*cos(a*3.))*.76
		var u := clampf(t/span,0.,1.)
		var base := .65 if split else .89
		var vector := dir*(base+u*1.35*speed)
		vector.y = u*(1.-u)*1.65
		vector.y += (.98 if split else .26)*(1.-u)
		var spread := smoothstep(span,span+.059,t)
		var width := size*(.092+.027*sin(k*3.7+phase))
		var shape := Vector3(.84+1.58*spread,1.25-.97*spread,.87+.61*spread)*width
		var mat := Basis(Vector3.UP,-a).scaled_local(shape)
		var color := Color(.84,.2,.26).lerp(hue,spread)
		_globule(at+vector*radius,mat,color)


func _shell(at: Vector3, frame: Basis, state: Color) -> void:
	_sacs.set_instance_transform(_count,Transform3D(frame,at))
	_sacs.set_instance_custom_data(_count,state)
	_count += 1


# Local Y runs from the round base to the tip. On contact the base squashes,
# the tip falls forward, then the membrane stretches along the insect's back.
func _brood_sac(i: int, age: float, start: Vector3, site: Vector3, facing: Basis,
		r: float, phase: float, u: float, t: float, fade: float) -> void:
	var release := age-float(HATCH[i])
	var fall := smoothstep(.03,.204,t)
	var fill := smoothstep(.14,.317,t)
	var pressure := smoothstep(-.116,.0,release)
	var contact := site-facing.z*ROLL_DISTANCE
	_splash(contact.lerp(site,.54*fall),r,phase,t,fade,true)
	if release >= .0:
		_burst(site,facing,r,phase,release)
		if release >= RUPTURE:
			return

	# A short compression and rebound give the otherwise soft sac weight.
	var squash := .31*sin(54.*maxf(t,0.))*exp(-17.*maxf(t,0.))
	var fraction := lerpf(.72,1.,smoothstep(.0,.21,u))
	var radii := Vector3(1.+.5*squash,1.36-squash,.93+.53*squash)*r*fraction
	radii = radii.lerp(FULL,fill)
	var arc := 4.*u*(1.-u)
	var tip := PI*.5*fall + arc*.86 + .071*sin(phase)*sin(PI*fall)
	var frame := (facing*Basis(Vector3.RIGHT,tip)).scaled_local(radii)
	var p := start.lerp(contact,u)+facing.z*ROLL_DISTANCE*fall
	# Support radius of the tilted ellipsoid, so its base stays on the soil.
	var support := Vector3(frame.x.y,frame.y.y,frame.z.y).length()
	p.y += support*u + arc*(.389+.048*cos(phase))
	var tear := -.01-release/RUPTURE if release >= .0 else .0
	_shell(p,frame,Color(pressure,fall,phase,tear))


func _cyst(i: int, age: float, start: Vector3, goal: Vector3, headings: Vector2) -> void:
	var local_time := age-float(Host.RELEASE[i])
	if local_time < .0:
		return
	var phase := _phase+i*2.4
	var r: float = RADII[i]
	var u := clampf(local_time/FLIGHT[i],.0,1.)
	var t: float = local_time-FLIGHT[i]
	var fade := 1.-smoothstep(1.07+.12*sin(phase),DURATION-.04,age)
	if i < HATCH.size():
		var facing := Basis(Vector3.UP,PI*.5-headings[i])
		_brood_sac(i,age,start,goal,facing,r,phase,u,t,fade)
		return
	_splash(goal,r,phase,t,fade,false)
	var decay := smoothstep(.34+.052*cos(phase),.69+.13*sin(phase),t)
	if decay >= .999:
		return
	var spring := .0
	if t >= .0:
		spring = .34*sin(40.*t)*exp(-13.9*t)
	var fraction := lerpf(.72,1.,smoothstep(.0,.21,u))
	var width := r*fraction*(1.+.68*spring)*(1.-.83*decay)
	var height := r*fraction*(1.17-spring)*(1.-.975*sqrt(decay))
	var arc := 4.*u*(1.-u)
	var p := start.lerp(goal,u)
	var path := goal-start
	var sway := Vector3(-path.z,.0,path.x)
	p += sway*.108*sin(phase)*arc
	p.y += height*u+arc*(.389+.048*cos(phase))
	var axis := Basis(Vector3.UP,phase+u*2.4)
	axis *= Basis(Vector3.RIGHT,arc*(1.4+.45*sin(phase))+.43*spring)
	axis *= Basis(Vector3.BACK,.15*sin(phase)*arc+.44*spring)
	var frame := axis.scaled_local(Vector3(width,height,width))
	_shell(p,frame,Color(.0,.0,phase,decay))


func sample(age: float, origins: Array[Vector3], landings: Array[Vector3], headings: Vector2) -> void:
	_count = 0
	_spots = 0
	if age >= .0 and age < DURATION:
		for i in RADII.size():
			_cyst(i,age,origins[i],landings[i],headings)
	_sacs.visible_instance_count = _count
	_fluid.visible_instance_count = _spots
