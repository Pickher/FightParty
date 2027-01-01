extends "res://scripts/visuals/assimilator_coroner.gd"
## Fixed example casts in the viewer. The battlefield supplies its own targets,
## impacts and persistent areas to the same actors.
const Medic = preload("res://assets/models/expedition_medic/expedition_medic.glb")
const Capture = preload("res://scripts/visuals/assault/medic_capture.gd")
const Fog = preload("res://scripts/visuals/coroner_fog.gd")
const CELL := .55
const DISTANCE := 8.
const LAND := 3.
const SECOND_SHOT := 1.54
var medic := Node3D.new()
var medic_pose: Capture
var shade := MeshInstance3D.new()
var cloud := Fog.new()
var skills: Dictionary
var tick_rate: float
var flecks := MultiMesh.new()
var _count := 0
var status := ""

func setup() -> void:
	skills = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/同化者/验尸官/unit.json")).skills
	tick_rate = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json")).tick_rate
	add_child(medic)
	var suit: Node3D = Medic.instantiate()
	medic.add_child(suit)
	suit.rotation.y = PI
	suit.scale = Vector3.ONE*.65
	suit.position.x = .047*.65
	medic_pose = Capture.new(suit.get_node("Skeleton3D"))
	# A soft contact shadow stays on the floor below the airborne rig.
	var falloff := GradientTexture2D.new()
	falloff.fill = GradientTexture2D.FILL_RADIAL
	falloff.fill_from = Vector2(.5,.5)
	falloff.fill_to = Vector2(.5,1.)
	falloff.gradient = Gradient.new()
	falloff.gradient.colors = PackedColorArray([Color(.0,.0,.0,.86),Color(.0,.0,.0,.0)])
	var shadow := StandardMaterial3D.new()
	shadow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow.albedo_texture = falloff
	shade.mesh = PlaneMesh.new()
	shade.material_override = shadow
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.position.y = .003
	medic.add_child(shade)
	add_child(cloud)
	cloud.setup()
	var bead := SphereMesh.new()
	bead.radius = 1.
	bead.height = 2.
	bead.radial_segments = 6
	bead.rings = 4
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bead.material = material
	flecks.transform_format = MultiMesh.TRANSFORM_3D
	flecks.use_colors = true
	flecks.mesh = bead
	flecks.instance_count = 96
	flecks.custom_aabb = AABB(Vector3(-2.,-.1,-1.),Vector3(4.,3.,6.))
	var fx := MultiMeshInstance3D.new()
	fx.multimesh = flecks
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fx)
	super.setup()

func flight(config: Dictionary) -> float:
	return ceilf(DISTANCE*tick_rate/config.tongue_speed)/tick_rate

func sample(clip: String, seconds: float) -> void:
	medic.visible = clip=="capture"
	cloud.hide()
	status = ""
	_count = 0
	var age := seconds-START
	match clip:
		"capture":
			_live(age)
		"retrieve":
			var rule: Dictionary = skills.corpse_carrier
			var hit := flight(rule)
			var stow: float = hit+rule.retract_seconds
			cast_corpse(age,hit,rule.retract_seconds,Vector3.BACK*DISTANCE*CELL)
			var fly := smoothstep(stow+.20,stow+1.2,age)
			var travel := Vector3(0.,.18,.95)*fly
			body.position += travel
			cargo.position += travel
			status = "远距回收    /    %d 能量"%rule.energy_cost
			if age>=hit: status = "锁定遗体    /    收舌 %.1f 秒"%rule.retract_seconds
			if age>=stow: status = "四爪接稳    /    载尸返航"
		"vent":
			_defend(age)
		_:
			super.sample(clip,seconds)
	flecks.visible_instance_count = _count

func _live(age: float) -> void:
	var rule: Dictionary = skills.capture_tongue
	var hit := flight(rule)
	var held := age-hit
	var u := clampf(held/rule.pull_duration,0.,1.)
	# The pull service covers equal distances on successive simulation steps.
	medic.position = Vector3.BACK*CELL*lerpf(DISTANCE,LAND,u)
	medic_pose.sample(held,rule.pull_duration,rule.stun_seconds)
	var lift := Motion.lift(u)
	shade.scale = Vector3(.31+.09*lift,1.,.40+.13*lift)
	shade.material_override.albedo_color = Color(1.,1.,1.,.91-.51*lift)
	cast_live(age,hit,rule.pull_duration,to_local(medic_pose.contact()),
		(global_basis.inverse()*medic_pose.normal()).normalized())
	status = "捕获之舌    /    %d 能量"%rule.energy_cost
	if held<0.: return
	var left: float = rule.stun_seconds-held
	status = "提离地面" if u<Motion.LET_GO else "松开吸盘"
	if u>=1.: status = "摔落"
	if left>0.:
		status += "    /    眩晕 %.1f 秒"%left
		_dizzy(held,left)
	else:
		status = "眩晕结束"
	_impact(held-rule.pull_duration)

# Two low sprays kick out from the landing point, with larger chips
# dropping back to the floor before the dust clears.
func _impact(age: float) -> void:
	if age<0. or age>.51: return
	for i in 36:
		var seed := fposmod(float(i)*.618034,1.)
		var t := (age-.047*seed)/(.22+.23*seed)
		if t<0. or t>=1.: continue
		var a := 2.40*i
		var outward := Vector3(cos(a),0.,sin(a))
		var p := medic.position+outward*(.095+(.36+.26*seed)*t*(1.73-.73*t))
		p.z -= .065+.13*t
		var grit := i%3==0
		p.y = .012+(.12+.10*seed if grit else .039)*4.*t*(1.-t)
		var size := (.014 if grit else .021)*(1.-t)
		var color := Color("dcc499") if grit else Color("8e8e87")
		_fleck(p,outward,size,size*(1.3 if grit else 3.3),color)

func _dizzy(age: float, left: float) -> void:
	var amount := smoothstep(0.,.09,age)*smoothstep(0.,.11,left)
	var rig := medic_pose.bones
	var head := rig.get_bone_global_pose(rig.find_bone("Head")).origin
	var center := to_local(rig.to_global(head))+Vector3.UP*.42
	for i in 3:
		var a := i*TAU/3.+age*4.7
		var p := center+Vector3(.235*cos(a),.072*sin(a+.49),.235*sin(a))
		for j in 3:
			var axis := [Vector3.UP,Vector3.RIGHT,Vector3.BACK][j] as Vector3
			_fleck(p,axis,.013*amount,.053*amount,Color("ffdd65"))
		for j in 7:
			var b := a-.12*(j+1)
			var q := center+Vector3(.235*cos(b),.072*sin(b+.49),.235*sin(b))
			_fleck(q,Vector3(-sin(b),.31*cos(b+.49),cos(b)),.006*amount*(1.-j/8.),.016,Color("ffc356"))

func _defend(age: float) -> void:
	var rule: Dictionary = skills.defensive_fog
	vent(age)
	cloud.sample(age,rule.radius*CELL,rule.duration)
	var leave := smoothstep(2.18,4.,age)
	body.position.z += 2.26*leave
	body.rotation.x += .19*sin(PI*leave)
	focus.z = 1.07*leave
	# One hit triggers the cloud. Only the following incoming shot is mitigated.
	_shot(age,1.)
	_shot(age-SECOND_SHOT,1.-rule.damage_reduction)
	status = "远程命中    /    防御毒雾"
	if age>=0.:
		status = "雾区半径 %d 格    /    剩余 %.1f 秒"%[rule.radius,maxf(0.,rule.duration-age)]
	if age>=SECOND_SHOT and age<2.55:
		status = "雾外射入    /    空军减伤 %d%%"%roundi(rule.damage_reduction*100.)
	if age>=rule.duration: status = "毒雾消散"

func _shot(t: float, strength: float) -> void:
	if t<-.28 or t>.28: return
	var end := Vector3(-.13,1.54,.31)
	var ray := Vector3(.03,-.09,1.).normalized()
	if t<0.:
		var p := end-ray*t*13.
		var size := strength if p.z<1.1 else 1.
		_fleck(p,ray,.034*size,.11,Color("fff0a6"))
		_fleck(p+ray*.25,ray,.015*size,.26,Color("ff9142"))
		return
	for i in 19:
		var u := t/.28
		var a := TAU*i/19.
		var direction := Vector3(cos(a),sin(a),.65+cos(a*6.)).normalized()
		var p := end+direction*u*(.34+.21*absf(sin(a*3.)))*strength
		p.y -= .21*u*u
		_fleck(p,direction,.022*(1.-u)*strength,.088*(1.-u)*strength,Color("ffc072"))

func _fleck(p: Vector3, along: Vector3, r: float, length: float, tint: Color) -> void:
	if r<.0001: return
	var up := Vector3.RIGHT if absf(along.y)>.95 else Vector3.UP
	var axes := Basis.looking_at(along,up).scaled_local(Vector3(r,r,length))
	flecks.set_instance_transform(_count,Transform3D(axes,p))
	flecks.set_instance_color(_count,tint)
	_count += 1
