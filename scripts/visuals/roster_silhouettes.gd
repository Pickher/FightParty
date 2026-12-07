extends RefCounted
## 归一化俯视轮廓，战场、布阵和招募卡共用。外轮廓朝上，阵营色由调用方提供。
static var _bodies := {
	"raven": PackedVector2Array([
		Vector2(0,-1.15), Vector2(0.34,-0.57), Vector2(0.94,0.06), Vector2(1,0.52),
		Vector2(0.46,0.34), Vector2(0.39,0.92), Vector2(-0.39,0.92), Vector2(-0.46,0.34),
		Vector2(-1,0.52), Vector2(-0.94,0.06), Vector2(-0.34,-0.57)]),
	"observer": PackedVector2Array([
		Vector2(0,-0.95), Vector2(0.34,-0.39), Vector2(1.05,-0.1), Vector2(0.86,0.35),
		Vector2(0.33,0.41), Vector2(0,0.83), Vector2(-0.33,0.41), Vector2(-0.86,0.35),
		Vector2(-1.05,-0.1), Vector2(-0.34,-0.39)]),
	"overseer": PackedVector2Array([
		Vector2(0,-1.04), Vector2(0.53,-0.79), Vector2(0.84,-0.36), Vector2(0.76,0.16),
		Vector2(0.51,0.63), Vector2(0.22,0.86), Vector2(-0.22,0.86), Vector2(-0.51,0.63),
		Vector2(-0.76,0.16), Vector2(-0.84,-0.36), Vector2(-0.53,-0.79)]),
	"point_defense_drone": PackedVector2Array([
		Vector2(0,-0.92), Vector2(0.8,-0.4), Vector2(0.8,0.4),
		Vector2(0,0.92), Vector2(-0.8,0.4), Vector2(-0.8,-0.4)]),
	"cyclone": PackedVector2Array([
		Vector2(-0.88,-0.85), Vector2(-0.43,-0.85), Vector2(-0.43,-0.62), Vector2(0.43,-0.62),
		Vector2(0.43,-0.85), Vector2(0.88,-0.85), Vector2(0.88,0.88), Vector2(0.43,0.88),
		Vector2(0.43,0.63), Vector2(-0.43,0.63), Vector2(-0.43,0.88), Vector2(-0.88,0.88)]),
	"banshee": PackedVector2Array([
		Vector2(0,-1.19), Vector2(0.36,-0.65), Vector2(0.27,-0.18), Vector2(1,0.03),
		Vector2(1,0.33), Vector2(0.26,0.31), Vector2(0.4,0.98), Vector2(0,0.77),
		Vector2(-0.4,0.98), Vector2(-0.26,0.31), Vector2(-1,0.33), Vector2(-1,0.03),
		Vector2(-0.27,-0.18), Vector2(-0.36,-0.65)]),
	"herc": PackedVector2Array([
		Vector2(-0.38,-0.82), Vector2(0.38,-0.82), Vector2(0.53,-0.5), Vector2(0.86,-0.57),
		Vector2(0.98,0.18), Vector2(0.53,0.31), Vector2(0.57,0.88), Vector2(0.1,0.88),
		Vector2(0,0.5), Vector2(-0.1,0.88), Vector2(-0.57,0.88), Vector2(-0.53,0.31),
		Vector2(-0.94,0.2), Vector2(-0.85,-0.56), Vector2(-0.54,-0.5)]),
	"dark_templar": PackedVector2Array([
		Vector2(0,-1.08), Vector2(0.42,-0.6), Vector2(0.33,-0.31), Vector2(0.72,0.68),
		Vector2(0.17,0.54), Vector2(-0.51,1.06), Vector2(-0.89,0.9), Vector2(-0.5,-0.29),
		Vector2(-0.45,-0.63)]),
	"tempest": PackedVector2Array([
		Vector2(-0.92,-0.6), Vector2(-0.58,-1.02), Vector2(0.01,-1.14), Vector2(0.57,-0.94),
		Vector2(0.98,-0.42), Vector2(1.04,0.13), Vector2(0.75,0.72), Vector2(0.11,1.03),
		Vector2(-0.57,0.95), Vector2(-0.83,0.69), Vector2(-0.3,0.61), Vector2(0.13,0.41),
		Vector2(0.4,0.02), Vector2(0.26,-0.4), Vector2(-0.18,-0.64)]),
	"mothership": PackedVector2Array([
		Vector2(0,-1.25), Vector2(0.36,-0.52), Vector2(0.48,-0.03), Vector2(1.12,0.52),
		Vector2(0.83,0.84), Vector2(0,0.53), Vector2(-0.83,0.84), Vector2(-1.12,0.52),
		Vector2(-0.48,-0.03), Vector2(-0.36,-0.52)]),
	"oracle": PackedVector2Array([
		Vector2(0,-1.2), Vector2(0.49,-0.49), Vector2(0.65,0.04), Vector2(0.95,0.59),
		Vector2(0.33,0.41), Vector2(0,1.08), Vector2(-0.33,0.41), Vector2(-0.95,0.59),
		Vector2(-0.65,0.04), Vector2(-0.49,-0.49)]),
	"scourge": PackedVector2Array([
		Vector2(0,-1.17), Vector2(0.25,-0.33), Vector2(1.15,-0.86), Vector2(0.87,0.23),
		Vector2(0.41,0.32), Vector2(0.2,0.72), Vector2(0,1.01), Vector2(-0.2,0.72),
		Vector2(-0.41,0.32), Vector2(-0.87,0.23), Vector2(-1.15,-0.86), Vector2(-0.25,-0.33)]),
	"corruptor": PackedVector2Array([
		Vector2(0,-1.12), Vector2(0.49,-0.99), Vector2(0.78,-0.59), Vector2(0.83,-0.12),
		Vector2(0.67,0.36), Vector2(0.35,0.53), Vector2(0,0.47), Vector2(-0.35,0.53),
		Vector2(-0.67,0.36), Vector2(-0.83,-0.12), Vector2(-0.78,-0.59), Vector2(-0.49,-0.99)]),
	"queen": PackedVector2Array([
		Vector2(0,-1.05), Vector2(0.39,-0.65), Vector2(0.41,-0.27), Vector2(0.69,0.18),
		Vector2(0.58,0.73), Vector2(0,1.04), Vector2(-0.58,0.73), Vector2(-0.69,0.18),
		Vector2(-0.41,-0.27), Vector2(-0.39,-0.65)]),
	"viper": PackedVector2Array([
		Vector2(0.04,-1.19), Vector2(0.4,-0.77), Vector2(0.28,-0.29), Vector2(1.08,-0.7),
		Vector2(0.83,0.17), Vector2(0.29,0.34), Vector2(0.41,0.77), Vector2(0.08,1.12),
		Vector2(-0.45,1.02), Vector2(-0.03,0.75), Vector2(-0.19,0.33), Vector2(-0.79,0.2),
		Vector2(-1.03,-0.57), Vector2(-0.24,-0.3), Vector2(-0.33,-0.67)]),
}

static func draw(canvas: CanvasItem, p: Vector2, kind: String, tint: Color, radius: float) -> bool:
	if not _bodies.has(kind):
		return false
	var transform := Transform2D(Vector2.RIGHT*radius, Vector2.DOWN*radius, p)
	var dark := Color(Color("162334"),tint.a)
	var light := Color(Color("e4edf8"),tint.a)
	var stroke := maxf(1.0, radius*0.17)
	canvas.draw_colored_polygon(transform * _bodies[kind], tint)
	match kind:
		"raven":
			canvas.draw_circle(p+Vector2.UP*radius*0.35, radius*0.22, dark)
			canvas.draw_line(p+Vector2(-0.49,0.37)*radius,p+Vector2(0.49,0.37)*radius,light,stroke)
		"observer", "point_defense_drone":
			canvas.draw_circle(p,radius*0.42,dark)
			canvas.draw_arc(p,radius*0.3,0.0,TAU,16,light,stroke)
			canvas.draw_circle(p,radius*0.12,light)
		"overseer":
			for side in [-1,1]:
				canvas.draw_polyline(transform * PackedVector2Array([Vector2(side*0.52,0.25),Vector2(side*0.76,0.81),Vector2(side*0.56,1.08)]),tint,stroke)
				canvas.draw_circle(p+Vector2(side*0.37,-0.3)*radius,radius*0.18,light)
			canvas.draw_arc(p,radius*0.43,0.1,PI-0.1,12,dark,stroke)
		"cyclone":
			canvas.draw_rect(Rect2(p+Vector2(-0.31,-0.46)*radius, Vector2(0.64,0.85)*radius),dark)
			for x in [-0.16,0.16]:
				canvas.draw_line(p+Vector2(x,-0.94)*radius,p+Vector2(x,-0.2)*radius,light,stroke)
		"banshee":
			for side in [-1,1]:
				var rotor := p+Vector2(side*0.82,0.10)*radius
				canvas.draw_circle(rotor,0.39*radius,tint)
				canvas.draw_circle(rotor,0.23*radius,dark)
		"herc":
			canvas.draw_line(p+Vector2(-0.27,-0.51)*radius,p+Vector2(0.27,-0.51)*radius,dark,stroke)
			canvas.draw_polyline(transform * PackedVector2Array([Vector2(0.62,0.06),Vector2(0.89,-0.27),Vector2(0.92,-0.87),Vector2(0.64,-0.69)]),light,stroke)
		"dark_templar":
			canvas.draw_polyline(transform * PackedVector2Array([Vector2(0.23,0.24),Vector2(0.66,-0.03),Vector2(0.86,-0.87)]),light,stroke)
			canvas.draw_circle(p+Vector2(-0.03,-0.49)*radius,0.18*radius,dark)
		"tempest":
			var core := p+Vector2(-0.18,0.02)*radius
			canvas.draw_circle(core,0.34*radius,tint)
			canvas.draw_circle(core,0.18*radius,light)
		"mothership":
			canvas.draw_circle(p,0.43*radius,dark)
			canvas.draw_arc(p,0.31*radius,0.0,TAU,12,light,stroke)
		"oracle":
			canvas.draw_arc(p,0.44*radius,0.0,TAU,12,dark,stroke)
			canvas.draw_circle(p,0.17*radius,light)
		"scourge":
			canvas.draw_circle(p+Vector2.DOWN*0.23*radius,0.24*radius,light)
		"corruptor":
			for side in [-1,1]:
				canvas.draw_polyline(transform * PackedVector2Array([Vector2(side*0.61,0.08),Vector2(side*0.79,0.56),Vector2(side*1.03,0.86)]),tint,stroke)
				canvas.draw_polyline(transform * PackedVector2Array([Vector2(side*0.24,0.35),Vector2(side*0.37,0.77),Vector2(side*0.23,1.11)]),tint,stroke)
			canvas.draw_arc(p+Vector2.UP*0.23*radius,0.38*radius,PI,TAU,8,dark,stroke)
		"queen":
			for side in [-1,1]:
				canvas.draw_polyline(transform * PackedVector2Array([Vector2(side*0.22,-0.41),Vector2(side*0.91,-0.14),Vector2(side*1.12,-0.67)]),tint,stroke)
				canvas.draw_line(p+Vector2(side*0.4,0.36)*radius,p+Vector2(side,0.82)*radius,tint,stroke)
			canvas.draw_circle(p+Vector2.DOWN*0.29*radius,0.23*radius,dark)
		"viper":
			canvas.draw_polyline(transform * PackedVector2Array([Vector2(0,-0.76),Vector2(-0.08,-0.13),Vector2(0.18,0.55)]),dark,stroke)
	return true
