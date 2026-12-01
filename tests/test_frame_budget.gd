extends SceneTree
const Budget = preload("res://scripts/simulation_frame_budget.gd")
var failures := 0
var checks := 0

func check(ok: bool, message: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL: "+message)

func _initialize() -> void:
	_normal_cadence()
	_bounded_backlog()
	_slow_and_fast_steps()
	print("Frame budget checks: ",checks,", failures: ",failures)
	quit(1 if failures else 0)

## 正常帧率下与原累计器逐帧相同，不人为降低20Hz节拍。
func _normal_cadence() -> void:
	var budget=Budget.new()
	var actual := 0.0
	var original := 0.0
	var actual_ticks := 0
	var original_ticks := 0
	var deltas := [0.016,0.019,0.033,0.012,0.025,0.02]
	for i in range(600):
		var delta: float=deltas[i%deltas.size()]
		original+=delta
		while original>=0.05:
			original-=0.05
			original_ticks+=1
		actual=budget.begin_frame(actual,delta,i*100000)
		var now := i*100000
		while budget.take_step(actual,now):
			actual-=0.05
			actual_ticks+=1
			now+=1000
		check(actual_ticks==original_ticks and is_equal_approx(actual,original),"normal cadence and fractional phase match on frame %d" % i)

func _bounded_backlog() -> void:
	var budget=Budget.new()
	for pair in [[0.0,0.0],[0.025,0.025],[0.05,0.05],[0.1,0.1],[0.15,0.1],[0.25,0.1],[0.375,0.125],[1.025,0.125]]:
		var value: float=pair[0]
		var result: float=budget.begin_frame(value,0,0)
		check(result<0.15 and result>=0,"backlog remains bounded for %s" % value)
		check(is_equal_approx(result,float(pair[1])),"backlog preserves fractional phase for %s" % value)
	var huge_delta: float=budget.begin_frame(0.025,10.0,0)
	check(is_equal_approx(huge_delta,0.125),"long frame clamps wall time and retains phase")
	check(is_zero_approx(budget.begin_frame(0,-1,0)),"negative delta cannot create negative pending time")

func _slow_and_fast_steps() -> void:
	var budget=Budget.new()
	var pending: float=budget.begin_frame(0.025,0.25,100)
	check(budget.take_step(pending,100),"first overdue step can advance")
	pending-=0.05
	check(not budget.take_step(pending,100+8000),"soft budget stops at exact elapsed boundary")
	check(pending>=0.05,"stopping retains pending step and prevents interpolation rewind")
	# 新帧重置计时；即使首步本身超过预算，也不饿死模拟。
	pending=budget.begin_frame(pending,0,100000)
	check(budget.take_step(pending,100000+9000),"new frame always admits its first due step")
	pending-=0.05
	check(not budget.take_step(pending,100000+16000),"slow step cannot trigger a second catch-up")
	pending=budget.begin_frame(0,0.25,0)
	check(budget.take_step(pending,0),"fast frame first step")
	pending-=0.05
	check(budget.take_step(pending,2000),"fast frame can catch up once")
	pending-=0.05
	check(not budget.take_step(pending+0.05,4000),"step count caps catch-up even when time remains")
	pending=budget.begin_frame(0.025,0,0)
	check(not budget.take_step(pending,0),"fractional time never runs a premature tick")
