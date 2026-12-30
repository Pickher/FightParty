extends Node3D
## Guest actors for one conversion lane. t runs from the start of processing.
## Only a non-negative exit_age means the simulation found an open exit.
const Carrier = preload("res://scripts/visuals/assimilator_coroner.gd")
const CARRIER_SCALE := .475/.62
const STAGING := Vector3(0.,.025,-2.09)
const INPUT := [
	"res://assets/models/expedition_assault/expedition_assault.glb",
	"res://assets/models/expedition_demolisher/expedition_demolisher.glb"
]
const OUTPUT := [
	"res://assets/models/assimilator_converted_assault/assimilator_converted_assault.glb",
	"res://assets/models/assimilator_converted_demolisher/assimilator_converted_demolisher.glb"
]
var _carrier: Carrier
var fallen := Node3D.new()
var newborn := Node3D.new()
var silk := MultiMeshInstance3D.new()
var _models: Dictionary = {}
var _players: Dictionary = {}
var _count := 0
var _shoulders := {}

func setup() -> void:
	add_child(fallen)
	add_child(newborn)
	add_child(silk)
	fallen.hide()
	newborn.hide()
	silk.hide()
	var bead := SphereMesh.new()
	bead.radius = 1.
	bead.height = 2.
	bead.radial_segments = 8
	bead.rings = 4
	var gel := StandardMaterial3D.new()
	gel.vertex_color_use_as_albedo = true
	gel.roughness = .21
	gel.emission_enabled = true
	gel.emission = Color(.105,.135,.014)
	bead.material = gel
	silk.multimesh = MultiMesh.new()
	silk.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	silk.multimesh.use_colors = true
	silk.multimesh.mesh = bead
	silk.multimesh.instance_count = 48
	silk.multimesh.custom_aabb = AABB(Vector3(-2.,-.1,-2.5),Vector3(4.,2.,5.))

func _guest(holder: Node3D, path: String) -> AnimationPlayer:
	if not _models.has(path):
		var source: PackedScene = load(path)
		var guest := source.instantiate()
		holder.add_child(guest)
		var motor: AnimationPlayer = guest.get_node("AnimationPlayer")
		motor.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_models[path] = guest
		_players[path] = motor
		if path==INPUT[0]:
			guest.get_node("Skeleton3D/Carbine").hide()
			motor.play("death")
			motor.seek(motor.current_animation_length,true)
		elif path==INPUT[1]:
			# The original unconverted suit has only a drop clip. Rest it on
			# its backpack, allowing the gauntlets to fall to the floor.
			motor.play("drop")
			motor.seek(motor.current_animation_length,true)
			var bones: Skeleton3D = guest.get_node("Skeleton3D")
			for side in ["L","R"]:
				var s := 1. if side=="L" else -1.
				_bend(bones,"Upper"+side,Vector3.RIGHT,.19*s)
				_bend(bones,"Upper"+side,Vector3.BACK,-.68 if s>0 else -.56)
				_bend(bones,"Thigh"+side,Vector3.BACK,-.27 if s>0 else -.46)
				_bend(bones,"Shin"+side,Vector3.BACK,.18 if s>0 else .41)
				_bend(bones,"Gauntlet"+side,Vector3.UP,.23*s)
				_bend(bones,"Gauntlet"+side,Vector3.BACK,-.62 if s>0 else -.79)
		else:
			motor.play("idle")
	for node in holder.get_children(): node.visible = node==_models[path]
	return _players[path]

func _bend(skeleton: Skeleton3D, joint: String, axis: Vector3, angle: float) -> void:
	var i := skeleton.find_bone(joint)
	skeleton.set_bone_pose_rotation(i,Quaternion(axis,angle)*skeleton.get_bone_pose_rotation(i))

# The relay and the solo studies share one carrier. Both switch the
# passenger at the same transform, before the carrier opens its claws.
func get_carrier() -> Carrier:
	if not _carrier:
		_carrier = Carrier.new()
		add_child(_carrier)
		_carrier.setup()
		_carrier.scale = Vector3.ONE*CARRIER_SCALE
	return _carrier

static func handoff() -> Transform3D:
	# The assault pose lies along local -X. Turn the helmet towards +Z.
	return Transform3D(Basis(Vector3.UP,PI*.5)*.475,Vector3(0.,.163,-1.025))

# Fold both arms against the suit before the shoulders cross the valve.
# Both instances start from the same last frame of the assault death clip.
func _tuck_arms(guest: Node3D, weight: float) -> void:
	var bones: Skeleton3D = guest.get_node("Skeleton3D")
	for side in ["UpperL","UpperR"]:
		var joint := bones.find_bone(side)
		if not _shoulders.has(side):
			_shoulders[side] = bones.get_bone_global_pose(joint)
		var rest: Transform3D = _shoulders[side]
		var angle := -.56 if side=="UpperL" else .67
		rest.basis = Basis(Vector3.UP,weight*angle)*rest.basis
		bones.set_bone_global_pose(joint,rest)

func deliver(age: float) -> void:
	var c := get_carrier()
	c.show()
	c.sample("release",.94+age)
	var approach := smoothstep(-.94,-.25,age)
	var press := smoothstep(-.35,0.,age)
	var back := smoothstep(0.,.49,age)
	var climb := smoothstep(.09,1.1,age)
	c.position = STAGING+Vector3(0.,-.08*approach,.33*approach+.379*press)
	c.position += Vector3(.44*climb,.06*back+1.97*climb,-.37*back-1.29*climb)
	c.rotation.y = -.42*climb
	c.body.rotation.x = -.18*press+.29*back
	c.cargo.visible = age<0.
	if age<=0.:
		# Slide the load forward through the cradle as the rear gate opens.
		_tuck_arms(c.cargo,smoothstep(-.44,-.13,age))
		var grip := c.transform*c.cargo.transform
		grip.basis = handoff().basis
		var pushed := grip.interpolate_with(handoff(),press)
		c.cargo.transform = c.transform.affine_inverse()*pushed

func sample(t: float, heavy: bool, exit_age: float, destination: Vector3, intake: Vector3) -> void:
	if t>=0. and t<1.1 and exit_age<0.:
		deliver(t)
	elif _carrier:
		if _carrier.visible: _tuck_arms(_carrier.cargo,0.)
		_carrier.hide()
		_carrier.cargo.hide()
	fallen.visible = t>=0. and t<.42 and exit_age<0.
	newborn.visible = t>=0. and exit_age>=0.
	_count = 0
	if fallen.visible: _consume(t,heavy,intake)
	if newborn.visible: _emerge(exit_age,heavy,destination)
	silk.multimesh.visible_instance_count = _count
	silk.visible = _count>0

func _consume(t: float, heavy: bool, intake: Vector3) -> void:
	_guest(fallen,INPUT[int(heavy)])
	# The leading half is across the lip at t=0. Continue through the
	# opening on the mother's longitudinal axis, without a floor drop.
	var feed := smoothstep(0.,.42,t)
	var tuck := smoothstep(0.,.34,t)
	if heavy:
		# The bulky suit lies on its back, boots trailing the open gate.
		var flat := Basis(Vector3.UP,Vector3.BACK,Vector3.RIGHT)
		var size := Vector3(.29-.08*tuck,.36,.29-.06*tuck)
		fallen.transform = Transform3D(flat.scaled_local(size),Vector3(0.,.26,-1.44))
	else:
		_tuck_arms(_models[INPUT[0]],1.)
		fallen.transform = handoff()
		fallen.scale.z *= 1.-.1*tuck
	var center := intake+Vector3.UP*(.024 if heavy else -.033)
	center.z = -.36 if heavy else -.06
	fallen.position = fallen.position.lerp(center,feed)

func _emerge(age: float, heavy: bool, destination: Vector3) -> void:
	var motor := _guest(newborn,OUTPUT[int(heavy)])
	var bones: Skeleton3D = _models[OUTPUT[int(heavy)]].get_node("Skeleton3D")
	bones.reset_bone_poses()
	motor.seek(fposmod(maxf(age-.48,0.),motor.current_animation_length),true)
	# Unfold head first, plant the boots, then let the armour settle.
	var outward := Vector3(destination.x,0.,destination.z).normalized()
	if outward.is_zero_approx(): outward = Vector3.BACK
	var facing := Basis(Vector3.UP,atan2(outward.x,outward.z))
	var bend := 1.-smoothstep(.07,.47,age)
	var land := smoothstep(.32,.45,age)*(1.-smoothstep(.45,.65,age))
	var reach := smoothstep(0.,.47,age)
	var size := .39 if heavy else .45
	var grow := .48+.52*smoothstep(.025,.412,age)
	var lean := Basis(Vector3.RIGHT,bend*.89)
	if age<.65:
		# The arms peel clear of the membrane in succession. Brace on impact.
		_bend(bones,"Head",Vector3.RIGHT,-.43*bend+.11*land)
		_bend(bones,"Chest",Vector3.RIGHT,.14*land)
		_bend(bones,"UpperL",Vector3.RIGHT,-.56*bend+.09*land)
		_bend(bones,"UpperR",Vector3.RIGHT,-.27*bend+.13*land)
	var orient := facing*lean*Basis(Vector3.BACK,-.21*bend)
	var p := (outward*.35).lerp(destination,reach)
	p.y += bend*.18+.068*sin(PI*reach)
	newborn.transform = Transform3D(orient.scaled_local(
		Vector3(1.-.21*bend,1.-.09*land,1.)*size*grow),p)
	if age>.74: return
	var opening := outward*.874+Vector3.UP*.17
	var side := facing.x
	if age>.135 and age<.39:
		var radius := .011*smoothstep(.135,.19,age)*(1.-smoothstep(.29,.39,age))
		for i in 3:
			var delta := (i-1)*(.94 if heavy else .44)
			var from := opening+side*delta*.25
			var to := newborn.transform*Vector3(delta,1.04,.32 if heavy else .14)
			if to.dot(outward)>.9: _strand(from,to,radius,.15)
	for i in 18:
		var f := fposmod(sin(6.74*i+1.1)*123.45,1.)
		var scatter := fposmod(2.39*i+.07,1.)
		var u := (age-.145-.084*scatter)/(.24+.25*f)
		if u<=0. or u>=1.: continue
		var drift := side*((.28 if heavy else .16)+.33*scatter)*(-1. if i%2==0 else 1.)
		var start := opening+drift*.49
		var end := destination+outward*(.46*f-.053)+drift
		end.y = .03
		var lift := .22+.64*f
		var position_local := start.lerp(end,u)+Vector3.UP*lift*u*(1.-u)
		var velocity := end-start+Vector3.UP*lift*(1.-2.*u)
		var radius := (.010+.011*f)*(1.-.56*u)
		_blob(position_local,velocity,radius,radius*(1.+1.4*absf(1.-2.*u)),f)

func _strand(a: Vector3,b: Vector3,radius: float,sag: float) -> void:
	var last := a
	for j in range(1,8):
		var u := j/7.
		var p := a.lerp(b,u)-Vector3.UP*sag*u*(1.-u)
		_blob((last+p)*.5,p-last,radius,.69*p.distance_to(last),.57)
		last = p

func _blob(p: Vector3,axis: Vector3,radius: float,length: float,tint: float) -> void:
	if radius<.001 or axis.length_squared()<1.e-10: return
	var up := Vector3.UP if absf(axis.normalized().y)<.99 else Vector3.RIGHT
	var bead_basis := Basis.looking_at(axis,up).scaled_local(Vector3(radius,radius,length))
	silk.multimesh.set_instance_transform(_count,Transform3D(bead_basis,p))
	silk.multimesh.set_instance_color(_count,Color("72972d").lerp(Color("c2df69"),tint))
	_count+=1
