extends RefCounted
## 只调度主线程工作，不改变战斗步长或跳过模拟 tick。
## 一个 step 无法中途打断；预算只决定本帧是否开始下一步。
const STEP_SECONDS := 0.05
const MAX_FRAME_DELTA := 0.25
const MAX_STEPS_PER_FRAME := 2
const MAX_PENDING_STEPS := 2
const TIME_BUDGET_USEC := 8000

var _started_usec := 0
var _steps := 0

func begin_frame(accumulator: float, delta: float, now_usec: int) -> float:
	_started_usec = now_usec
	_steps = 0
	var available := maxf(0.0,accumulator)+clampf(delta,0.0,MAX_FRAME_DELTA)
	# 0.15/0.05 等整数边界可能略低于3；仅用于欠账裁剪的计数加1ns容差。
	var pending := floori((available+0.000000001)/STEP_SECONDS)
	if pending>MAX_PENDING_STEPS:
		# 超载时舍弃多余的墙钟欠账，保留不足一步的小数相位。
		# 实际 tick 仍只由 advance_tick() 顺序推进，战斗整体暂时变慢。
		var fraction := maxf(0.0,available-float(pending)*STEP_SECONDS)
		available=float(MAX_PENDING_STEPS)*STEP_SECONDS+fraction
	return available

func take_step(accumulator: float, now_usec: int) -> bool:
	if accumulator<STEP_SECONDS or _steps>=MAX_STEPS_PER_FRAME:return false
	# 至少允许一个到期步；否则单步较慢时可能永远无法推进。
	if _steps>0 and now_usec-_started_usec>=TIME_BUDGET_USEC:return false
	_steps+=1
	return true
