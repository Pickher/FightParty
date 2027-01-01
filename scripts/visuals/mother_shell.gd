extends Node3D
## One live round in the mother's preview space. The caller supplies the two
## event positions, so neither retreat nor the mother's death can steer it.
const Rat = preload("res://scripts/visuals/assimilator_blastrat.gd")
const RADIUS := .174
const BLAST_RADIUS := .33 # 0.6 cells at 0.55 model units per cell
const FADE := .72
const TRAIL := 26
const VENT := 26
const SHOCK := 24

var center := Vector3.ZERO
var airborne := false
var impacted := false
var rat := Rat.new()
var fluid := MultiMeshInstance3D.new()
var _count := 0

func setup() -> void:
	add_child(rat)
	rat.setup()
	rat.puddle.position.y = .05
	rat.flash.omni_range = 1.15
	var bead := SphereMesh.new()
	bead.radius = 1.
	bead.height = 2.
	bead.radial_segments = 7
	bead.rings = 4
	fluid.multimesh = MultiMesh.new()
	fluid.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	fluid.multimesh.use_colors = true
	fluid.multimesh.mesh = bead
	fluid.multimesh.instance_count = TRAIL+VENT+SHOCK
	fluid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var film := StandardMaterial3D.new()
	film.vertex_color_use_as_albedo = true
	film.emission_enabled = true
	film.emission = Color(.16,.21,.012)
	film.roughness = .14
	fluid.material_override = film
	add_child(fluid)
	sample(-1.,1.,Vector3.ZERO,Vector3.ZERO)

func sample(age: float, flight: float, origin: Vector3, target: Vector3) -> void:
	var after := age-maxf(0.,flight)
	airborne = age>=0. and after<0.
	impacted = age>=0. and after>=0. and after<FADE
	visible = airborne or impacted
	center = origin if age<0. else target
	_count = 0
	fluid.visible = false
	fluid.multimesh.visible_instance_count = 0
	if not visible: return
	var axis := target-origin
	axis.y = 0.
	var reach := axis.length()
	axis = axis/reach if reach>.0001 else Vector3.BACK
	# Arc height is independent of playback speed. Preserve a clear rise out
	# of the tube even for the shortest, steepest shots.
	var lift := 4.*(.76+.09*minf(reach,6.6))
	if airborne:
		var u := age/flight
		center = _arc(origin,target,lift,u)
		rat.position = center
		rat.rotation.y = atan2(axis.x,axis.z)
		rat.scale = Vector3.ONE*(RADIUS/Rat.RADIUS)
		rat.sample_ball((.6+reach*.33)*TAU*u)
		rat.skin.emission_energy_multiplier = 1.39+.31*cos(9.*u)
	else:
		# Use the same shell plates and phosphor as the ground unit. Skip its
		# fuse and body swelling: a fired round ruptures on first contact.
		rat.position = target
		rat.rotation.y = 0.
		rat.scale = Vector3.ONE*(BLAST_RADIUS/1.66)
		rat.sample("burst",lerpf(Rat.BREAK+.001,Rat.BURST_LENGTH,after/FADE))
		rat.body.visible = false
		rat.shade.visible = false
	if flight>0. and after<.085:
		_trail(age,flight,origin,target,lift)
	if age<.32: _vent(age,origin,axis)
	if impacted and after<.135: _shock(after,target,axis)
	fluid.multimesh.visible_instance_count = _count
	fluid.visible = _count>0

func _arc(a: Vector3,b: Vector3,lift: float,u: float) -> Vector3:
	return a.lerp(b,u)+Vector3.UP*(lift*u*(1.-u))

func _drop(p: Vector3,velocity: Vector3,r: float,length: float,tint: Color) -> void:
	if r<.001 or p.y<.002 or velocity.length_squared()<1.e-10: return
	var up := Vector3.RIGHT if absf(velocity.normalized().y)>.99 else Vector3.UP
	var axes := Basis.looking_at(velocity,up).scaled_local(Vector3(r,r,length))
	fluid.multimesh.set_instance_transform(_count,Transform3D(axes,p))
	fluid.multimesh.set_instance_color(_count,tint.srgb_to_linear())
	_count+=1

func _trail(age: float,flight: float,a: Vector3,b: Vector3,lift: float) -> void:
	# Sample the past ballistic path. A continuous neck breaks up into beads
	# with gravity and drag, rather than a streamer fixed to the spinning mesh.
	var span := minf(.085,flight*.33)
	for i in TRAIL:
		var q := (i+.5)/TRAIL
		var u := (age-q*span)/flight
		if u<0. or u>1.: continue
		var v := b-a+Vector3.UP*(lift*(1.-2.*u))
		var p := _arc(a,b,lift,u)
		p += Vector3(.073*sin(i*1.64),-.097,.057*cos(i*4.43))*q*q*q
		var r := (.052-.044*q)*(.91+.12*cos(i*.71))
		var streak := v.length()*span/flight*(2.12-1.81*smoothstep(.26,.86,q))/TRAIL
		_drop(p,v,r,maxf(streak,r),Color("d6f541").lerp(Color("647820"),q))

func _vent(t: float,origin: Vector3,axis: Vector3) -> void:
	for i in VENT:
		var seed := fposmod(i*.317,1.)
		var u := (t-.043*fposmod(i*.741,1.))/(.16+.11*seed)
		if u<0. or u>1.: continue
		var out := Vector3(cos(i*2.4),0.,sin(i*2.4))
		var drift := axis*(.30+.52*seed)+out*.32
		var rise := .58+.94*fposmod(i*.424,1.)
		var p := origin+out*.12+drift*u+Vector3.UP*u*(rise*(1.-u)-.44*u)
		var v := drift+Vector3.UP*(rise-2.*(rise+.44)*u)
		var r := (.011+.019*seed)*(1.-u)
		_drop(p,v,r,2.6*r,Color("819819").lerp(Color("dcf936"),seed))

func _shock(age: float,target: Vector3,axis: Vector3) -> void:
	# The short radial front terminates at the damage radius. The softer
	# droplets and individual pieces of armour continue under their own inertia.
	var u := age/.135
	var wave := 1.-pow(1.-u,3.)
	for i in SHOCK:
		var theta := i*TAU/SHOCK
		var out := Vector3(cos(theta),0.,sin(theta))
		var r := BLAST_RADIUS*(.25+.75*wave)
		var p := target+out*r+Vector3.UP*(.027+.065*(1.-wave))
		var width := (.04+.009*cos(2.4*i))*(1.-u)
		_drop(p,out.cross(Vector3.UP)+.04*axis,width,width+(.16*r),
				Color("f8ffc2").lerp(Color("bfd732"),wave))
