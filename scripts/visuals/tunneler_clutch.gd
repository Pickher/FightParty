extends Node3D
## Six cysts released by a host. The first two tear open on the ground.
## All coordinates are relative to this node. Locusts are separate actors.
const Host = preload("res://scripts/visuals/tunneler_actor.gd")
const Membrane = preload("res://scripts/visuals/tunneler_clutch.gdshader")
const HATCH := [.83,.89]
const DURATION := 1.80
const FLIGHT := [.36,.36,.34,.375,.408,.386]
const RADII := [.156,.16,.073,.076,.095,.09]
const PIECES := 5
const COLUMNS := 5
const ROWS := 12
const DROPS := 12
static var _skin: ArrayMesh
static var _glob: SphereMesh
var _sacs: MultiMesh
var _fluid: MultiMesh
var _phase: float
var _count := 0
var _spots := 0


# The panels meet perfectly when closed, but do not share vertices.
# Each has a separate hinge, so the egg can peel outward without a mesh swap.
static func _envelope() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for panel in PIECES:
		for j in ROWS+1:
			var v := j / float(ROWS)
			var theta := PI*v
			for k in COLUMNS+1:
				var u := k / float(COLUMNS)
				var a := (panel+u)*TAU/PIECES
				var n := Vector3(cos(a)*sin(theta),-cos(theta),sin(a)*sin(theta))
				surface.set_normal(n)
				surface.set_uv(Vector2(u,v))
				surface.set_uv2(Vector2((panel+.5)*TAU/PIECES,PI/PIECES))
				surface.add_vertex(n)
				if j == 0 or k == 0:
					continue
				var i := (panel*(ROWS+1)+j)*(COLUMNS+1)+k
				for index in [i-COLUMNS-2,i-COLUMNS-1,i,i-COLUMNS-2,i,i-1]:
					surface.add_index(index)
	var coat := ShaderMaterial.new()
	coat.shader = Membrane
	surface.set_material(coat)
	return surface.commit()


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
		_skin = _envelope()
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
	_fluid = _batch(_glob,RADII.size()*(DROPS+6),false)


func _globule(at: Vector3, frame: Basis, color: Color) -> void:
	_fluid.set_instance_transform(_spots,Transform3D(frame,at))
	_fluid.set_instance_color(_spots,color)
	_spots += 1


# Wet contact spreads in a radial splash, followed by the torn membranes.
func _splash(at: Vector3, radius: float, phase: float, age: float, fade: float, large: bool) -> void:
	if age < 0. or fade <= .001:
		return
	var size := radius*fade
	var stain := smoothstep(.0,.084,age)+.27*smoothstep(.26,.42,age)
	var hue := Color(.45,.083,.118).lerp(Color(.16,.032,.053),smoothstep(.07,.93,age))
	# Several overlapping blisters leave an uneven wet ring under the husk.
	for j in 6:
		var a := phase+2.4*j
		var spread := stain*(1.06 if j == 0 else .48+.19*sin(2.73*a))
		var bleed := Vector3(cos(a),0.,sin(a))*stain*size*(.71+.25*cos(a*1.4))
		var scales := Vector3(1.12*spread+.01,.033+.007*cos(a),.88*spread+.01)*size
		_globule(at if j == 0 else at+bleed,Basis(Vector3.UP,a).scaled_local(scales),hue)
	for k in DROPS:
		var split := k >= 6
		var t := age-(.27 if large else .39) if split else age
		if t <= .0:
			continue
		var a := k*2.4+phase
		var dir := Vector3(cos(a),0.,sin(a))
		var speed := .88+.34*sin(a*5.)
		var span := (.17+.06*cos(a*3.))*(1.18 if split and large else .76)
		var u := clampf(t/span,0.,1.)
		var base := .65 if split else .89
		var vector := dir*(base+u*1.35*speed)
		vector.y = u*(1.-u)*(4.3 if split and large else 1.65)
		vector.y += (.98 if split else .26)*(1.-u)
		var spread := smoothstep(span,span+.059,t)
		var width := size*(.092+.027*sin(k*3.7+phase))
		var shape := Vector3(.84+1.58*spread,1.25-.97*spread,.87+.61*spread)*width
		var mat := Basis(Vector3.UP,-a).scaled_local(shape)
		var color := Color(.84,.2,.26).lerp(hue,spread)
		_globule(at+vector*radius,mat,color)


func _cyst(i: int, age: float, start: Vector3, goal: Vector3) -> void:
	var local_time := age-float(Host.RELEASE[i])
	if local_time < .0:
		return
	var large := i < 2
	var phase := _phase+i*2.4
	var r: float = RADII[i]
	var u := clampf(local_time/FLIGHT[i],.0,1.)
	var t: float = local_time-FLIGHT[i]
	var fade := 1.-smoothstep(1.07+.12*sin(phase),DURATION-.04,age)
	_splash(goal,r,phase,t,fade,large)
	var decay := smoothstep(.47,.95,t) if large else smoothstep(.34+.052*cos(phase),.69+.13*sin(phase),t)
	if decay >= .999:
		return
	var release := age-float(HATCH[i]) if large else -INF
	var open := smoothstep(-.05,.171,release)
	var beat := smoothstep(.068,.23,t)*(1.-open) if large else .0
	var spring := .0
	if t >= .0:
		spring = .34*sin(40.*t)*exp(-13.9*t)
	var swell := (.23+.052*cos(49.*t))*beat
	var fraction := lerpf(.72,1.,smoothstep(.0,.21,u))
	var width := r*fraction*(1.+swell+.68*spring)*(1.-.83*decay)
	var height := r*fraction*(1.17+swell-spring)*(1.-.975*sqrt(decay))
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
	_sacs.set_instance_transform(_count,Transform3D(frame,p))
	_sacs.set_instance_custom_data(_count,Color(open,beat,phase,decay))
	_count += 1


func sample(age: float, origins: Array[Vector3], landings: Array[Vector3]) -> void:
	_count = 0
	_spots = 0
	if age >= .0 and age < DURATION:
		for i in RADII.size():
			_cyst(i,age,origins[i],landings[i])
	_sacs.visible_instance_count = _count
	_fluid.visible_instance_count = _spots
