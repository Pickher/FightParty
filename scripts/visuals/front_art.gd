extends RefCounted
## 新版的俯视棋子。轮廓体现出身，武器及护板表示兵种；布阵与作战共用同一套图形。
## 局部原点是碰撞中心，+X 是瞄准方向，外廓半径约为 10。
const BREAKER := "expedition_breaker"
const FLAK := "expedition_flak"
const FRAME := Color("0b1b29")
const STEEL := Color("37475b")
const LAMP := Color("fff0af")
const FAMILIES := ["forge","shoal","prism","gale","expedition"]

static func _plate(c: CanvasItem, tr: Transform2D, xy: Array, ink: Color) -> void:
	var polygon := PackedVector2Array()
	for i in range(0,xy.size(),2):
		polygon.append(tr * Vector2(xy[i],xy[i+1]))
	c.draw_colored_polygon(polygon,ink)

## 三名炮手共用一个单位。架设时展开支腿和炮管，炮座和炮手不随瞄准转动。
static func draw_flak(c: CanvasItem, p: Vector2, color: Color, r: float, facing: float, aim: float, spread: float) -> void:
	var scale := r * 0.145
	var base := Transform2D(facing,Vector2.ONE * scale,0,p)
	var gun := Transform2D(aim,Vector2.ONE * scale,0,p)
	var dark := Color(FRAME,color.a)
	var hi := color.lightened(0.52)
	var light := Color(LAMP,color.a)
	c.draw_circle(p+Vector2.DOWN*scale,scale*(6.0+2.5*spread),Color(0.01,0.025,0.05,0.58*color.a))
	# 支脚向四角滑出，给炮手留出左右和后方三个位置。
	var reach := 3.5 + spread*3.0
	for axis in [Vector2(1,1),Vector2(1,-1),Vector2(-1,1),Vector2(-1,-1)]:
		var foot: Vector2 = base * (axis * reach)
		c.draw_line(p,foot,dark,scale*2.4)
		c.draw_line(p,foot,color,scale*1.2)
		c.draw_circle(foot,scale*1.3,dark)
	for offset in [Vector2(-6.1-spread,0),Vector2(0,-5.5-spread*1.8),Vector2(0,5.5+spread*1.8)]:
		var head: Vector2 = base * offset
		c.draw_circle(head,scale*2.9,dark)
		c.draw_circle(head,scale*2.1,color)
		c.draw_circle(base * (offset+Vector2(0.6,-0.45)),scale*1.2,hi)
	var muzzle := 6.0 + 4.0*spread
	c.draw_circle(p,scale*3.9,dark)
	c.draw_circle(p,scale*3.0,color)
	_plate(c,gun,[-2,-2,muzzle,-2,muzzle,2,-2,2],dark)
	_plate(c,gun,[0,-1,muzzle,-1,muzzle,1,0,1],hi)
	_plate(c,gun,[muzzle-2,-1.7,muzzle,-1.7,muzzle,1.7,muzzle-2,1.7],light)

static func draw(c: CanvasItem, p: Vector2, kind: String, color: Color, r: float, angle: float, salvo_side := 0) -> void:
	if kind == FLAK:
		draw_flak(c,p,color,r,angle,angle,0.0)
		return
	var family := kind.get_slice("_",0)
	var role := kind.get_slice("_",1)
	var scale := r * 0.145
	var t := Transform2D(angle,Vector2.ONE * scale,0,p)
	var dark := Color(FRAME,color.a)
	var low := color.darkened(0.48)
	var hi := color.lightened(0.47)
	var light := Color(LAMP,color.a)
	c.draw_circle(p+Vector2.DOWN*scale*1.6,scale*8.0,Color(0.01,0.025,0.05,0.58*color.a))
	# 破阵战车的车体长宽约 1.24∶1。落地和吊挂都沿用同一个局部坐标系。
	if kind == BREAKER:
		var cyan := Color(Color("6ee8fb"),color.a)
		_plate(c,t,[-12.4,-5,-9,-7,7,-7,12.4,-3,12.4,3,7,7,-9,7,-12.4,5],dark)
		_plate(c,t,[-11,-4,-8,-6,6,-6,11,-2,11,2,6,6,-8,6,-11,4],color)
		for sign_y in [-1,1]:
			var side := t.scaled_local(Vector2(1,sign_y))
			# 前后分离的轮组，后肩装甲上各有一座前向武器。
			for x in [-11.5,1.5]:
				var wheel := side.translated_local(Vector2(x,0))
				_plate(c,wheel,[0,6,10,6,10,9,9,10,1,10,0,9],dark)
				_plate(c,wheel,[1,7,9,7,9,9,1,9],low)
			_plate(c,side,[-10,3,1,3,1,4,7,4,7,7,1,7,1,9,-8,9,-10,7],dark)
			# 局部 -Y 是左舱。整轮点亮同一侧，另一侧保留待机灯。
			var firing: bool = salvo_side == sign_y
			var housing := Color(Color("fa6729"),color.a) if firing else color
			_plate(c,side,[-9,4,0,4,0,8,-7,8,-9,7],housing)
			_plate(c,side,[-7,6,-2,6,-2,8,-7,8],light if firing else cyan)
			_plate(c,side,[0,4.8,6,4.8,6,6.2,0,6.2],light if firing else low)
			# 1.5 格车宽下，(6.07, ±5.52) 对应世界炮口 (0.44, ±0.40)。
			_plate(c,side,[5,4.5,7.14,4.5,7.14,6.54,5,6.54],light if firing else hi)
		# 楔形车头和驾驶舱前缘的青色灯带。
		_plate(c,t,[-9,-3,4,-3,8,-1.5,8,1.5,4,3,-9,3],dark)
		_plate(c,t,[-7,-2,3,-2,6,0,3,2,-7,2],low)
		_plate(c,t,[3,-2,6,-1.3,6,1.3,3,2,4,0],cyan)
		_plate(c,t,[10,-2,11,-2,11,2,10,2],hi)
		return
	# 镜像绘制两侧部件，保证武器和载具始终沿同一方向转动。
	for sign_y in [-1,1]:
		var half := t.scaled_local(Vector2(1,sign_y))
		var shell := color if sign_y < 0 else color.darkened(0.18)
		match family:
			"expedition":
				_plate(c,half,[-8,0,-8,4,-5,5,-5,7,-2,9,3,8,5,4,3,0],dark)
				_plate(c,half,[-4,0,-4,6,-2,8,2,7,4,4,2,0],shell)
				_plate(c,half,[-3,4,-3,6,1,6,2,4],hi)
				_plate(c,half,[-7,0,-7,3,-5,4,-5,0],low)
			"forge":
				_plate(c,half,[-8,1,7,1,8,6,5,8,-7,8,-9,6],dark)
				_plate(c,half,[-7,2,5,2,6,6,4,7,-6,7],shell)
				_plate(c,half,[-4,3,-2,3,-3,7,-5,7],low)
				_plate(c,half,[2,3,4,3,4,6,3,6],hi)
			"shoal":
				_plate(c,half,[-10,0,-4,5,-6,9,1,6,6,8,4,3,9,0],dark)
				_plate(c,half,[-8,0,-3,4,0,2,4,6,3,2,8,0],shell)
				_plate(c,half,[-3,1,-4,7,0,4,2,1],shell)
				_plate(c,half,[-5,0,-3,3,-1,2,1,0],hi)
			"prism":
				_plate(c,half,[-10,0,-4,4,-7,10,5,6,10,0],dark)
				_plate(c,half,[-9,0,-3,3,6,0],hi)
				_plate(c,half,[-5,9,-1,3,8,1,4,5],shell)
				_plate(c,half,[-5,9,4,5,2,4],low)
			"gale":
				_plate(c,half,[-10,9,-7,2,-10,0,10,0,4,5],dark)
				_plate(c,half,[-8,8,-5,3,7,1,2,5],shell)
				_plate(c,half,[-7,7,1,4,2,5],hi)
				_plate(c,half,[-8,0,-4,2,9,0],hi)
	match role:
		"guard":
			_plate(c,t,[2,-9,7,-8,10,0,7,8,2,9,4,0],dark)
			_plate(c,t,[3,-8,6,-7,9,0,6,7,3,8,5,0],hi)
			_plate(c,t,[6,-7,9,0,6,7,6,0],color)
		"gunner","assault":
			_plate(c,t,[1,-2,11,-2,11,2,1,2],dark)
			_plate(c,t,[4,-1,10,-1,10,0.6,4,0.6],hi)
		"medic":
			# 药箱跟随机体转动，中央的白色医疗标志保持正向。
			_plate(c,t,[-10,-5,-4,-5,-4,5,-10,5],dark)
			_plate(c,t,[-9,-4,-6,-4,-6,4,-9,4],hi)
			_plate(c,t,[4,-2,9,-2,9,2,4,2],dark)
			_plate(c,t,[5,-1,8,-1,8,1,5,1],color)
			c.draw_circle(p,scale*5.8,dark)
			var ink := Color(Color("dcfff6"),color.a)
			c.draw_rect(Rect2(p-Vector2(4.5,1.5)*scale,Vector2(9,3)*scale),ink)
			c.draw_rect(Rect2(p-Vector2(1.5,4.5)*scale,Vector2(3,9)*scale),ink)
			return
		"transport":
			for sign_y in [-1,1]:
				var side := t.scaled_local(Vector2(1,sign_y))
				_plate(c,side,[-9,0,-9,4,-5,4,-5,8,5,8,5,4,8,4,10,1,10,0],dark)
				_plate(c,side,[-8,0,-8,3,6,3,9,1,9,0],color)
				_plate(c,side,[-4,4,-4,7,4,7,4,4],low)
				_plate(c,side,[-4,5,-4,6,-2,6,-2,5],light)
				_plate(c,side,[5,0,5,2,7,1,7,0],hi)
		"demolisher":
			# 加宽肩甲，中央是带金色箍环的短粗榴弹发射器。
			for sign_y in [-1,1]:
				var side := t.scaled_local(Vector2(1,sign_y))
				_plate(c,side,[-7,3,5,3,7,7,3,10,-5,10,-8,7],dark)
				_plate(c,side,[-6,4,4,4,5,7,2,9,-4,9,-7,7],color)
				_plate(c,side,[-4,5,-2,5,-3,8,-5,8],hi)
			_plate(c,t,[1,-3.5,10,-3.5,10,3.5,1,3.5],dark)
			_plate(c,t,[3,-2.5,9,-2.5,9,2.5,3,2.5],low)
			_plate(c,t,[6,-2.5,8,-2.5,8,2.5,6,2.5],light)
		"raider":
			_plate(c,t,[-4,-5,11,0,-4,5,1,0],dark)
			_plate(c,t,[-1,-3,10,0,-1,3,2,0],light)
		"special":
			c.draw_circle(p,scale*5.6,dark)
			c.draw_arc(p,scale*5,angle-2.55,angle+2.55,16,hi,maxf(0.8,scale*1.15))
			_plate(c,t,[4,-2,10,-4,7,0,10,4,4,2],hi)
		"elite":
			for sign_y in [-1,1]:
				var side := t.scaled_local(Vector2(1,sign_y))
				_plate(c,side,[-5,1,10,1,10,5,-3,5],dark)
				_plate(c,side,[-3,2,9,2,9,3.5,-2,3.5],hi)
				_plate(c,side,[-6,1,-3,2,-3,5,-6,4],light)
	c.draw_circle(p,scale*3.65,dark)
	_plate(c,t,[-3,0,-1,-2.7,3,0,-1,2.7],hi)
	c.draw_circle(t * Vector2(0.7,-0.55),scale*1.3,light)

static func site(c: CanvasItem, p: Vector2, kind: String, color: Color, r: float) -> void:
	var t := Transform2D(0,Vector2.ONE*(r/10.0),0,p)
	_plate(c,t,[-10,-5,-5,-10,5,-10,10,-5,10,5,5,10,-5,10,-10,5],Color(FRAME,color.a))
	_plate(c,t,[-8,-4,-4,-8,4,-8,8,-4,8,4,4,8,-4,8,-8,4],color)
	c.draw_circle(p,r*0.65,Color(STEEL,color.a))
	if kind == "treasury":
		_plate(c,t,[-5,0,0,-7,5,0,0,7],color.lightened(.42))
		_plate(c,t,[0,-7,5,0,0,7],color.darkened(.24))
	else:
		for sign_y in [-1,1]:
			var half := t.scaled_local(Vector2(1,sign_y))
			_plate(c,half,[-6,1,10,1,10,4,-4,4],Color(FRAME,color.a))
			_plate(c,half,[0,2,10,2,10,3.2,0,3.2],color.lightened(.55))
		c.draw_circle(p,r*.35,color)
