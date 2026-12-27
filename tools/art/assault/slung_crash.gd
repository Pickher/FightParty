extends "res://tools/art/assault/airlift.gd"
## Camera study of both payload losses. Times are relative to the first
## arm release in the rollover, or to the first flash of the airburst.
const Crash := preload("res://scripts/visuals/assault/slung_crash.gd")
var wreck := Crash.new()
var tracer := Carrier.Glow.new()

func _setup_actors() -> void:
	titles = ["脱扣翻覆","单侧悬挂","空中爆炸","来弹演示"]
	notes = ["","","",""]
	lengths = [5.36,6.24,4.83,5.24]
	last = 3
	add_child(wreck)
	wreck.setup()
	add_child(tracer)
	tracer.setup(3)

# Only the fourth studio shot supplies a stand-in projectile.
func _demo_round(t: float) -> void:
	tracer.begin()
	if index==3 and t>=-.43 and t<0.:
		var speed := Vector3(33.,10.,-4.)
		var head := Crash.STRIKE+speed*t
		tracer.glow(head,Vector3.ONE*.39,Color(1.,.95,.7,.96))
		tracer.streak(head,head-speed*.082,.19,Color(1.,.33,.065,.88))
		tracer.streak(head,head-speed*.057,.084,Color(1.,.95,.61,.98))
	tracer.finish()

func _sample() -> void:
	var blast := index>=2
	var slow := index%2==1
	var t := time*.4-.37 if slow else time-1.69
	var stage := "吊挂飞行"
	if t>=Crash.STALL: stage = "运输机失速"
	if blast:
		if slow and t>=-.29: stage = "来弹"
		if t>=0.: stage = "战车爆炸"
		if t>=.37: stage = "空中解体"
	else:
		if t>=0.: stage = "一侧脱扣"
		if t>=.31: stage = "单侧受力"
		if t>=Crash.Roll.RELEASE: stage = "另一侧脱扣"
		if t>=.87: stage = "惯性翻转"
		if t>=wreck.roll.hit: stage = "车顶着地"
	var release := 0. if blast else Crash.Roll.RELEASE
	if t>=release+Crash.IMPACT: stage = "坠毁"
	notes[index] = stage+("   /   0.40 ×" if slow else "   /   1.00 ×")
	wreck.sample(t,blast)
	_demo_round(t)
	var plane := wreck.plane
	var car := wreck.vehicle
	var a := t-release
	var drop := smoothstep(-.25,1.54,a)
	var steer := smoothstep(-1.45,.04,t)
	var tail := smoothstep(1.24,2.65,a)
	var center := plane.position.lerp(car.position,.5)
	center.y = lerpf(6.31,1.37,drop)-.56*steer*(1.-drop)
	center.z -= .38*drop
	var angle := lerpf(-.88,-.39,steer)+.77*drop
	var tilt := .22+.35*drop+.19*tail
	var size := 11.33+2.69*drop+.14*tail
	if slow and not blast:
		angle = -.10+.27*drop
		tilt = .112+.24*drop
		size = 10.32+3.26*drop
		center.y += .21
	if slow and blast:
		angle = .48-.24*drop
		tilt = .46+.38*drop
		size = 12.36+3.31*drop
		center.y += .31
	# During the tumble the debris spans the full height of the shot.
	var span := smoothstep(-.23,.43,a)*(1.-smoothstep(.68,1.29,a))
	center.y += .22+.86*span
	size += .66+2.04*span-.86*(1.-drop)
	_view(center,size,angle,tilt)
	field.set_shader_parameter("carrier",plane.position)
	var contact := car.position
	if not blast: contact.y = maxf(0.,wreck.roll.hit-t)*5.8
	field.set_shader_parameter("cargo",contact)
	field.set_shader_parameter("opacity",.26+.56*drop)
	field.set_shader_parameter("boots",PackedVector3Array([EMPTY,EMPTY,EMPTY]))
	hud.queue_redraw()
