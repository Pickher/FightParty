extends Node3D
## Seekable spray and twin reservoir rupture, in actor-local coordinates.
const GEL = preload("res://scripts/visuals/infector_gel.gdshader")
const GROUND = preload("res://scripts/visuals/infector_ground.gdshader")
const RELEASE := .72
const STOP := 2.32
const TRAVEL := .66
# For each parcel, linear interpolation supplies the start and end heights.
# The gravity term lifts the arc above the front rank without changing range.
const ARC := .5*28.*TRAVEL*TRAVEL
const TARGET := Vector3(0.,0.,4.60)
const BURST := .56
const RADIUS := 1.65
const SIDES := 9
const COUNT := 128

var gel := ShaderMaterial.new()
var patch := MeshInstance3D.new()
var drops := MultiMeshInstance3D.new()
var jet := MeshInstance3D.new()
var surface := ArrayMesh.new()
var flash := OmniLight3D.new()
var tanks := PackedVector3Array()
var muzzle: Animation
var mouth_track := -1
var count := 0
## 独立预览沿用固定靶位，实战由光束端点提供模型局部坐标。
var aim_point := TARGET

func setup(player: AnimationPlayer, origins: PackedVector3Array) -> void:
	tanks = origins
	muzzle = player.get_animation("spit")
	for i in muzzle.get_track_count():
		if muzzle.track_get_type(i) == Animation.TYPE_POSITION_3D and \
				muzzle.track_get_path(i).get_name(0) == &"Mouth":
			mouth_track = i
	assert(mouth_track >= 0)
	gel.shader = GEL
	var bead := SphereMesh.new()
	bead.radial_segments = 10
	bead.rings = 5
	bead.radius = 1.
	bead.height = 2.
	drops.multimesh = MultiMesh.new()
	drops.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	drops.multimesh.mesh = bead
	drops.multimesh.instance_count = COUNT
	drops.multimesh.custom_aabb = AABB(Vector3(-2.,-.5,-2.),Vector3(4.,3.5,8.))
	drops.material_override = gel
	add_child(drops)
	jet.mesh = surface
	jet.material_override = gel.duplicate()
	jet.material_override.set_shader_parameter("stream",true)
	add_child(jet)
	var plane := PlaneMesh.new()
	plane.size = Vector2(4.,4.)
	patch.mesh = plane
	patch.material_override = ShaderMaterial.new()
	patch.material_override.shader = GROUND
	patch.material_override.set_shader_parameter("radius",RADIUS)
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(patch)
	flash.light_color = Color("caff48")
	flash.omni_range = 2.55
	add_child(flash)

func sample(clip: String, t: float, mouth: Vector3) -> void:
	jet.hide()
	patch.hide()
	flash.hide()
	count = 0
	if clip == "spit" and t > .49:
		_spray(t, mouth)
	elif clip == "death" and t >= BURST:
		_burst(t-BURST)
	gel.set_shader_parameter("age",t)
	drops.multimesh.visible_instance_count = count
	drops.visible = count > 0

func _drop(point: Vector3, radius: float, axis := Vector3.FORWARD, stretch := 1.) -> void:
	if radius < .001: return
	var basis := Basis.looking_at(axis,Vector3.UP if absf(axis.normalized().y)<.99 else Vector3.RIGHT)
	basis = basis.scaled_local(Vector3(1.,1.,stretch)*radius)
	drops.multimesh.set_instance_transform(count,Transform3D(basis,point))
	count += 1

# Every cross section flies from the mouth position at its own departure time.
# The head can recoil while the last part of the column is still in flight.
func stream_point(t: float, u: float) -> Vector3:
	var departure := clampf(t-u*TRAVEL,RELEASE,STOP)
	var origin := muzzle.position_track_interpolate(mouth_track,departure)
	var target := aim_point + Vector3(.21*sin(departure*7.)+.037*sin(29.*departure),0.,.14*cos(departure*9.))
	var p := origin.lerp(target,u)
	p.y += ARC*u*(1.-u)
	return p

func _sweep(t: float, lo: float, hi: float) -> void:
	var steps := maxi(2,ceili((hi-lo)*48.))
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	var tangent := Vector3.FORWARD
	for i in steps+1:
		var u := lerpf(lo,hi,float(i)/steps)
		var p := stream_point(t,u)
		if i<steps: tangent = (stream_point(t,u+(hi-lo)/steps)-p).normalized()
		var side := tangent.cross(Vector3.UP).normalized()
		var up := side.cross(tangent)
		var departure := t-u*TRAVEL
		var pressure := .85+.13*sin(departure*42.)+.08*cos(departure*79.)
		var width := (.066+.032*u)*pressure
		width *= .38+.62*smoothstep(0.,.062,minf(departure-RELEASE,STOP-departure))
		for j in SIDES:
			var a := TAU*j/SIDES
			var n := side*cos(a)+up*sin(a)
			vertices.append(p+n*width*(1.+.17*cos(a*3.-departure*47.)))
			normals.append(n)
			uv.append(Vector2(u-t/TRAVEL,sin(a)))
			if i>0:
				var k := i*SIDES+j
				var l := i*SIDES+(j+1)%SIDES
				indices.append_array(PackedInt32Array([k-SIDES,l,k,l,k-SIDES,l-SIDES]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	surface.clear_surfaces()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	jet.show()

func _spray(t: float, mouth: Vector3) -> void:
	var lo := maxf(0.,(t-STOP)/TRAVEL)
	var hi := minf(1.,(t-RELEASE)/TRAVEL)
	if t <= STOP:
		_drop(mouth,.065*smoothstep(.49,.72,t))
	if hi-lo > .00001:
		_sweep(t,lo,hi)
		if hi < 1.: _drop(stream_point(t,hi),.082)
		if lo > 0.: _drop(stream_point(t,lo),.044)
		# Small torn-off filaments share the stream's flight time.
		for i in 46:
			var u := fposmod(t/TRAVEL+i*.618034,1.)
			if u < lo or u > hi: continue
			var a := 1.87*i+.89*sin(5.3*i)
			var spread := (.07+.23*u)*sin(PI*u)
			var center := stream_point(t,u)
			var p := center+Vector3(sin(a)*spread,cos(a)*spread-.15*u*u,0.)
			if p.y>0.:
				# Follow the velocity of this droplet, even on the steep descent.
				var velocity := stream_point(t+.01*TRAVEL,u+.01)-center
				_drop(p,.012+.017*fposmod(i*.4142,1.),velocity,2.7)
	var age := t-(RELEASE+TRAVEL)
	if age<0.: return
	_pool(aim_point,age,1.)
	patch.material_override.set_shader_parameter("fade",smoothstep(STOP+TRAVEL,3.4,t))
	for i in 54:
		var seed := fposmod(.619*i+.21,1.)
		var arc := (age-.007*i)/.38
		var launch := age-fposmod(arc,1.)*.38
		if launch<0. or launch>STOP-RELEASE: continue
		arc = fposmod(arc,1.)
		var a := 3.885*i+launch*3.
		var extent := .21+.56*fposmod(.4142*i+.13,1.)
		var point := stream_point(RELEASE+TRAVEL+launch,1.)
		point += Vector3(sin(a)*extent*arc,(.10+.38*seed)*4.*arc*(1.-arc),cos(a)*extent*arc)
		_drop(point,(.012+.031*seed)*(1.-smoothstep(.75,1.,arc)),Vector3(sin(a),3.-6.*arc,cos(a)),1.8)

func _pool(point: Vector3, age: float, mode: float) -> void:
	patch.position = point+Vector3.UP*.007
	patch.material_override.set_shader_parameter("wet",mode)
	patch.material_override.set_shader_parameter("life",age)
	patch.show()

func _burst(age: float) -> void:
	var center := (tanks[0]+tanks[1])*.5
	if age < .34:
		flash.position = center+Vector3.UP*.21
		flash.light_energy = 4.7*pow(1.-age/.34,2.)
		flash.show()
	for tank in tanks:
		var size := (.125+.14*smoothstep(0.,.044,age))*(1.-smoothstep(.045,.135,age))
		_drop(tank,size)
	# A crown of lances fans out from each broken collar and breaks into rain.
	for i in 24:
		var which := i%2
		var a := 2.4*floori(i/2.)+.41*which
		var seed := fposmod(.619*i+.23,1.)
		var distance := .86+.76*fposmod(i*.4142,1.)
		var dir := Vector3(absf(sin(a))*(-1. if which==0 else 1.),0.,cos(a))
		for j in 5:
			var u := (age-.012*j)/(.395+.30*seed)
			if u<0. or u>1.: continue
			var lift := (.15+1.14*seed)*(1.-.081*j+.12*sin(i*1.31+j*2.12))
			var reach := distance*(1.-.056*j-.08*absf(sin(i+j*.91)))
			# Expand rapidly with the pressure wave, slowing in the air.
			var travel := 1.-pow(1.-u,2.4)
			var p := tanks[which].lerp(dir*reach,travel)
			p += Vector3(dir.z,0.,-dir.x)*(.028*j*sin(13.*i+4.*j)*travel)
			p.y = tanks[which].y*(1.-u)+4.*lift*u*(1.-u)
			var axis := (dir*reach-tanks[which])*2.4*pow(1.-u,1.4)
			axis.y = 4.*lift*(1.-2.*u)-tanks[which].y
			var r := (.062+.024*seed-.008*j)*(1.-.61*u)
			_drop(p,r,axis,1.+(2.71-.27*j)*(1.-smoothstep(.05,.68,u)))
	_pool(Vector3.ZERO,age,2.)
