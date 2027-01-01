extends "res://scripts/visuals/assimilator_blastrat.gd"
## Reconstruct a roll, a contact attack and a failed charge at any frame.
## The battle layer supplies these distances and events directly.
const Soldier = preload("res://assets/models/expedition_assault/expedition_assault.glb")
const Trail = preload("res://scripts/visuals/mother_trail.gd")
const MUD_AT := 1.07
const CHARGE := .90
var mud := Trail.new()
var cell: float
var speed: float
var fast: float
var windup: float
var impact_radius: float
var mud_until: float
var status := ""
var soldiers: Array[Node3D] = []

func setup() -> void:
	var rat: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/同化者/爆鼠/unit.json"))
	var front: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/front_rules.json"))
	var mother: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/同化者/同化之母/unit.json"))
	var infantry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/forces/远征军/突击部队/unit.json"))
	cell = RADIUS/float(rat.collision_radius)
	speed = cell*float(rat.speed)
	fast = speed*float(front.sludge_speed_multiplier)
	windup = rat.attack_modes[0].attack_duration
	impact_radius = rat.attack_modes[0].splash
	var radius: float = mother.skills.sludge_trail.radius*cell
	mud_until = MUD_AT+2.*radius/fast
	add_child(mud)
	mud.setup()
	mud.scale = Vector3.ONE*(cell/.55)
	mud.position.z = MUD_AT*speed+radius
	var reach := RADIUS+cell*float(infantry.collision_radius)
	for i in 2:
		var soldier: Node3D = Soldier.instantiate()
		soldiers.append(soldier)
		add_child(soldier)
		soldier.position = Vector3.BACK*reach if i==0 else Vector3(1.81,0.,.71)
		soldier.rotation.y = atan2(soldier.position.z,-soldier.position.x)
		soldier.scale = Vector3.ONE*cell/1.95
		var mixer: AnimationPlayer = soldier.get_node("AnimationPlayer")
		mixer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		mixer.play("idle")
	super.setup()

func _travel(z: float) -> void:
	body.position.z += z
	shade.position.z += z
	spray.position.z += z
	focus.z += z

func sample(clip: String, seconds: float) -> void:
	var t := maxf(0.,seconds)
	status = ""
	mud.visible = clip=="roll"
	for actor in soldiers: actor.visible = clip=="burst"
	match clip:
		"roll":
			var reach := t*speed+(fast-speed)*clampf(t-MUD_AT,0.,mud_until-MUD_AT)
			mud.sample(t+2.,0.,0.,0.,-1.)
			play_state("roll",t,reach,true)
			_travel(reach)
			if t>=MUD_AT and t<mud_until:
				status = "淤泥加速    /    %.1f 格每秒"%(fast/cell)
			else:
				status = "滚动    /    %.1f 格每秒"%(speed/cell)
		"guard":
			var run := maxf(0.,t-CHARGE)
			play_state("guard",t,run*speed,run>0.)
			_travel(run*speed)
			status = "警戒    /    收爪" if run<=0. else "护卫    /    迎击地面敌军"
		"burst":
			var contact := BREAK-windup
			var age := t-BREAK
			if t<contact:
				var distance := (t-contact)*speed
				play_state("roll",t,distance,true)
				_travel(distance)
				status = "贴近敌军"
			elif age<0.:
				play_state("fuse",t-contact,0.,false,windup)
				status = "接触点燃    /    %.2f 秒"%windup
			else:
				super.sample("burst",t)
				status = "自爆    /    半径 %.1f 格"%impact_radius
			_react(age)
		"release":
			play_state("release",t,0.,false,LAND,1)
			_travel((minf(t,LAND)-LAND)*4.1)
			status = "破仓脱出" if t<LAND else "落地    /    无伤害"
		"death":
			super.sample(clip,t)
			status = "途中阵亡    /    不引爆"
		"standby":
			super.sample(clip,t)
			status = "满仓待命"
		_: super.sample(clip,t)

func _react(age: float) -> void:
	# A full-health light infantryman survives one blast. Keep the stance
	# planted and take the impact through the chest, helmet and gun.
	for i in soldiers.size():
		var suit := soldiers[i]
		var t := age-.024*i
		var mixer: AnimationPlayer = suit.get_node("AnimationPlayer")
		mixer.seek(fposmod(.31*i+age,1.),true)
		var bones: Skeleton3D = suit.get_node("Skeleton3D")
		var hit := _pulse(t,.0,.094,.41)
		var back := _pulse(t,.19,.37,.67)
		var chest := bones.find_bone("Chest")
		var head := bones.find_bone("Head")
		# Both hands follow Chest, while Carbine is parented directly to
		# Root. Rotate the animated bones about the same pivot in rig space.
		var weapon := bones.find_bone("Carbine")
		var pivot := bones.get_bone_global_pose(chest).origin
		var tilt := Basis(Vector3.BACK,.41*hit-.14*back)
		var recoil := Transform3D(tilt,pivot-tilt*pivot)
		bones.set_bone_global_pose(weapon,recoil*bones.get_bone_global_pose(weapon))
		bones.set_bone_global_pose(chest,recoil*bones.get_bone_global_pose(chest))
		bones.set_bone_pose_rotation(head,Quaternion(Vector3.BACK,.29*_pulse(t,.041,.15,.36)-.14*back)*bones.get_bone_pose_rotation(head))

func _pulse(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start,peak,t)*(1.-smoothstep(peak,end,t))
