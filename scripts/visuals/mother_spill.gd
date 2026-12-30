extends Node3D
## Rupture clock starts when the body parts separate. One growing patch and
## a batch of deterministic droplets, so seeking needs no particle history.
const POOL = preload("res://scripts/visuals/mudbeast_pool.gdshader")
const HOLD := 30.
const STREAMS := 28
const BEADS := 9
const BUBBLES := 32
const MUD := Color("1e3533")
const FILM := Color("5f7644")
const SAP := Color("bce746")

var patch := MeshInstance3D.new()
var pool := ShaderMaterial.new()
var spray := MultiMeshInstance3D.new()
var _count := 0

func setup() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE*5.
	patch.mesh = plane
	patch.position.y = .012
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pool.shader = POOL
	pool.render_priority = -8 # Above the mother's crawling trail.
	pool.set_shader_parameter("shadow_width",.001)
	pool.set_shader_parameter("shadow_length",.001)
	patch.material_override = pool
	add_child(patch)
	var bead := SphereMesh.new()
	bead.radial_segments = 9
	bead.rings = 5
	bead.radius = 1.
	bead.height = 2.
	var gel := StandardMaterial3D.new()
	gel.vertex_color_use_as_albedo = true
	gel.roughness = .19
	bead.material = gel
	spray.multimesh = MultiMesh.new()
	spray.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	spray.multimesh.use_colors = true
	spray.multimesh.mesh = bead
	spray.multimesh.instance_count = STREAMS*(BEADS+1)+BUBBLES*3
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spray)
	sample(-1.,1.)

func sample(age: float, radius: float) -> void:
	visible = age>=0. and age<HOLD and radius>0.
	_count = 0
	if visible:
		# The liquid front decelerates while the leading drops overshoot.
		var u := clampf(age/.76,0.,1.)
		var front := lerpf(minf(.95,radius),radius,1.-pow(1.-u,3.))
		var stretch := maxf(1.,radius/2.1)
		patch.scale = Vector3(stretch,1.,stretch)
		pool.set_shader_parameter("radius",front/stretch)
		pool.set_shader_parameter("opacity",smoothstep(0.,.12,age)*(1.-smoothstep(HOLD-.7,HOLD,age)))
		pool.set_shader_parameter("flow",age)
		pool.set_shader_parameter("sink",smoothstep(.08,.64,age))
		pool.set_shader_parameter("decay",smoothstep(.54,2.17,age))
		if age<1.22:
			for i in STREAMS: _jet(i,age,radius,front)
		if age>.4 and age<3.3:
			for i in BUBBLES: _bubble(i,age,radius)
	spray.multimesh.visible_instance_count = _count
	spray.visible = _count>0

func _drop(p: Vector3, axis: Vector3, size: Vector3, color: Color) -> void:
	if minf(size.x,minf(size.y,size.z))<.001 or axis.is_zero_approx(): return
	var up := Vector3.RIGHT if absf(axis.normalized().y)>.99 else Vector3.UP
	var basis := Basis.looking_at(axis,up).scaled_local(size)
	spray.multimesh.set_instance_transform(_count,Transform3D(basis,p))
	spray.multimesh.set_instance_color(_count,color.lerp(color.srgb_to_linear(),.76))
	_count += 1

func _jet(i: int, age: float, radius: float, front: float) -> void:
	var seed := fposmod(sin(i*7.43+.56)*97.31,1.)
	var t := age-.065*seed
	if t<=0.: return
	var reach := fposmod(i*.417+.13,1.)
	var angle := 2.39996*i+.28*seed
	var ray := Vector3(sin(angle),0.,cos(angle))
	var side := Vector3(ray.z,0.,-ray.x)
	var fluid := MUD.lerp(FILM,.34+.66*reach)
	# A low scalloped ridge sweeps out from under the broken shell.
	var swell := smoothstep(0.,.1,t)*(1.-smoothstep(.13,.36+.22*reach,t))
	var crest := ray*(front-.42+.48*seed)+Vector3.UP*.013
	if seed>.28: _drop(crest,ray,Vector3(.076+.10*reach,(.035+.057*reach)*swell,.15+.14*seed),MUD.lerp(fluid,.41))
	if i%6==1: fluid = FILM.lerp(SAP,.36+.31*seed)
	var start := .32+.48*reach
	var lift := .21+.55*seed
	# Leave the high front arc clear for the separating eyes.
	var flight := (.39+.35*reach)*(1.-.24*maxf(0.,ray.z))
	var last := Vector3.ZERO
	for j in BEADS:
		# Drag builds up first in the thin tail of each filament.
		var tail := j/float(BEADS)
		var jitter := sin(7.41*j+4.7*i)
		var span := flight*(1.-.33*tail+.097*tail*jitter)
		var u := (t-.114*tail)/span
		if u<=0. or u>=1.49: continue
		var size := (.034+.031*seed)*(1.-.86*tail)*(.86+.27*jitter)
		var end := radius*(.94+.32*seed+(.19*jitter-.46)*tail)
		var a := clampf(u,0.,1.)
		var release := smoothstep(.12,.56,t)
		var drift := side*tail*sin(i+2.1*j)*(.10+.76*release)
		var delta := ray*(end-start)+drift
		var rise := 8.*span*span
		var p := ray*start+delta*(1.-pow(1.-a,1.57))+Vector3.UP*(.015+(lift+rise*a)*(1.-a))
		var v := delta*1.57*pow(1.-a,.57)+Vector3.UP*(rise*(1.-2.*a)-lift)
		var stretch := 1.+1.64*(1.-a)+.32*reach
		# The leading bulb pulls a continuous thread until surface tension
		# breaks it into beads. Flatten each bead separately on impact.
		var next := p
		if j>0 and j<6 and not last.is_zero_approx():
			var cling := 1.-smoothstep(.17+.072*reach,.35+.09*reach,t)
			v = v.lerp((last-p)*18.,cling)
			stretch = lerpf(stretch,.69*p.distance_to(last)/size+.44,cling)
			p = p.lerp(last,.5*cling)
		last = next
		var impact := smoothstep(.96,1.055,u)
		var shape := Vector3(1.,1.,stretch).lerp(Vector3(1.42,.20,2.07),impact)
		var fade := smoothstep(0.,.052,u)*(1.-smoothstep(1.06,1.49,u))
		_drop(p,v.lerp(ray,impact),shape*size*fade,fluid.lerp(MUD,.85*impact))

func _bubble(i: int, age: float, radius: float) -> void:
	var seed := fposmod(i*.387+.29,1.)
	var burst := fposmod(sin(6.74*i+.49)*137.,1.)
	var t := age-(.41+2.10*burst)
	if t<=0. or t>.74: return
	var ray := Vector3(sin(2.4*i),0.,cos(2.4*i))
	var origin := ray*radius*(.12+.72*seed)
	for j in 3:
		var u := (t-.066*j)/(.27+.32*seed)
		if u<=0. or u>=1.: continue
		var p := origin+Vector3(.069*j,.013,.077*j*sin(i*4.25))
		var size := (.046+.055*seed)*(1.-.28*j)
		var swell := smoothstep(0.,.74,u)*(1.-smoothstep(.84,1.,u))
		_drop(p,ray,Vector3(1.,.77,1.)*size*swell,MUD.lerp(FILM,burst*.58))
