extends Node3D
## Guest actors for one conversion lane. t runs from the start of processing.
## Only a non-negative exit_age means the simulation found an open exit.
const INPUT := [
	"res://assets/models/expedition_assault/expedition_assault.glb",
	"res://assets/models/expedition_demolisher/expedition_demolisher.glb"
]
const OUTPUT := [
	"res://assets/models/assimilator_converted_assault/assimilator_converted_assault.glb",
	"res://assets/models/assimilator_converted_demolisher/assimilator_converted_demolisher.glb"
]
var fallen := Node3D.new()
var newborn := Node3D.new()
var silk := MultiMeshInstance3D.new()
var _models: Dictionary = {}
var _players: Dictionary = {}
var _count := 0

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

func sample(t: float, heavy: bool, exit_age: float, destination: Vector3, intake: Vector3) -> void:
	fallen.visible = t>=0. and t<.90 and exit_age<0.
	newborn.visible = t>=0. and exit_age>=0.
	_count = 0
	if fallen.visible: _consume(t,heavy,intake)
	if newborn.visible: _emerge(exit_age,heavy,destination)
	silk.multimesh.visible_instance_count = _count
	silk.visible = _count>0

func _consume(t: float, heavy: bool, intake: Vector3) -> void:
	_guest(fallen,INPUT[int(heavy)])
	var pull := smoothstep(.24,.90,t)
	var squeeze := smoothstep(.29,.78,t)
	var hook: Vector3
	if heavy:
		# Local +X is the breastplate normal and local +Y the long axis.
		var flat := Basis(Vector3.UP,Vector3.BACK,Vector3.RIGHT)
		var scale_suit := Vector3(1.-.49*squeeze,1.,1.-.61*squeeze)*.36
		fallen.transform = Transform3D(flat.scaled_local(scale_suit),
			Vector3(0.,.018+.635*scale_suit.x,lerpf(-2.09,-.43,pull)))
		hook = fallen.transform*Vector3(.23,2.13,0.)
	else:
		# Match the coroner's release frame exactly at the handoff.
		fallen.transform = Transform3D(Basis(Vector3.UP,PI*.5).scaled_local(
			Vector3(1.,1.,1.-.44*squeeze)*.475),
			Vector3(0.,.029+squeeze*.079,lerpf(-1.65,-.28,pull)))
		hook = fallen.transform*Vector3(-.606,.21,0.)
	if t<.085 or t>.53: return
	var reach := smoothstep(.085,.245,t)
	var radius := .012*reach*(1.-smoothstep(.35,.53,t))
	for i in 3:
		var spread := Vector3(.09*(i-1),.046 if i==1 else -.012,0.)
		var a := intake+spread
		var b := a.lerp(hook+spread*.6,reach)
		if b.z<a.z-.008: _strand(a,b,radius,.17-.126*reach)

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
