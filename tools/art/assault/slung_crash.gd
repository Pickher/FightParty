extends "res://tools/art/assault/airlift.gd"
## Visual preview only. Negative time denotes the incoming loaded pass.
const Crash := preload("res://scripts/visuals/assault/slung_crash.gd")
var wreck := Crash.new()

func _setup_actors() -> void:
	titles = ["吊挂坠毁","挂架断裂","战场视角"]
	notes = ["","",""]
	lengths = [4.93,6.8,4.76]
	last = 2
	add_child(wreck)
	wreck.setup()

func _sample() -> void:
	var slow := index==1
	var far := index==2
	var t := time*.4-.62 if slow else time-(1.08 if far else 1.32)
	var stage := "负重飞行"
	if t>=-.31: stage = "引擎失火"
	if t>=-.06: stage = "挂架断裂"
	if t>=.29: stage = "战车脱落"
	if t>=.7: stage = "战车撞地"
	if t>=1.12: stage = "运输机坠毁"
	notes[index] = stage+("   /   0.40 ×" if slow else "   /   1.00 ×")
	wreck.sample(t)
	var plane := wreck.plane
	var car := wreck.vehicle
	var air := clampf(t,0.,1.12)
	var drop := smoothstep(.01,1.49,t)
	var tail := smoothstep(1.44,3.58,t)
	var center := plane.position.lerp(car.position,.5)
	center.y = 4.43-3.49*drop+.43*air+.28*tail
	center.z -= 1.22*drop
	var angle := 1.06-.36*drop-.28*tail
	var tilt := .245+.34*drop+.21*tail
	var size := 10.4+3.21*drop-.19*tail
	if far:
		angle = .34
		tilt = .93
		size = 18.7
	elif slow:
		angle = .73+.25*drop
		tilt = .19+.14*drop
		size = 9.67+2.27*drop
		center.y += .64*(1.-drop)
	_view(center,size,angle,tilt)
	field.set_shader_parameter("carrier",plane.position)
	field.set_shader_parameter("cargo",car.position)
	field.set_shader_parameter("opacity",.31+.47*drop)
	field.set_shader_parameter("boots",PackedVector3Array([wreck.rack.position,EMPTY,EMPTY]))
	hud.queue_redraw()
