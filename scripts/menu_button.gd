## BaseButton 负责鼠标、触屏、键盘焦点和按下/松开，外观由这里统一绘制。
extends BaseButton

const FONT = preload("res://assets/NotoSansSC.ttf")
const ICE := Color("ecf8ff")
const CYAN := Color("67e3ff")
const GOLD := Color("ffbc54")
const DARK := Color("081829")

var caption: String
var action: String
var selected := false
var primary := false
var highlight_focus := false
var accent := CYAN

func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)

func mark_taken() -> void:
	disabled = true
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if disabled:return
	if event is InputEventMouseMotion and not has_focus() and event.relative != Vector2.ZERO:
		grab_focus()

## 切角轮廓也用于退出确认框。
static func outline(rect: Rect2, cut: float) -> PackedVector2Array:
	var a := rect.position
	var b := rect.end
	return PackedVector2Array([a, Vector2(b.x-cut,a.y), Vector2(b.x,a.y+cut),
		b, Vector2(a.x+cut,b.y), Vector2(a.x,b.y-cut), a])

func _draw() -> void:
	var home := action in ["menu_start", "menu_options", "menu_exit"]
	var focus := has_focus()
	var bright := focus if highlight_focus else primary
	var border := Color("63879f") if home else Color("3f617b")
	var ink := ICE
	var left := Color("153048e0")
	var right := Color("0a1c31ce")
	if bright:
		ink = DARK
		left = Color("ffe194")
		right = Color("ffa632")
		border = Color("ffe6a2")
	elif disabled:
		border = Color("33485a")
		left = Color("111f2c")
		right = Color("0b1621")
		ink = Color("8ea5b7")
	elif selected:
		ink = accent
		left = Color("0a1c31").lerp(accent,0.23)
		right = Color("0a1c31").lerp(accent,0.11)
		border = accent
	if focus and not bright:
		border = GOLD
	if button_pressed:
		left = left.darkened(0.18)
		right = right.darkened(0.18)
	var shape := outline(Rect2(Vector2.ONE,size-Vector2(2,2)), 16 if home else 9)
	if bright or focus:
		draw_polyline(shape,Color(border,0.12),7,true)
	var colors := PackedColorArray([left,right,right,right,left,left,left])
	draw_polygon(shape,colors)
	draw_polyline(shape,border,1.8 if bright or focus else 1.25,true)
	if home:
		var y := size.y * 0.5
		var accent := DARK if bright else CYAN
		draw_rect(Rect2(1,y-17,4,34),accent)
		_icon(Vector2(53,y),accent)
		draw_line(Vector2(99,y-15),Vector2(99,y+15),Color(ink,0.3),1.5)
		for i in caption.length():
			var pos := Vector2(129 + i*35,y+10)
			draw_string_outline(FONT,pos,caption[i],HORIZONTAL_ALIGNMENT_LEFT,-1,28,1,ink)
			draw_string(FONT,pos,caption[i],HORIZONTAL_ALIGNMENT_LEFT,-1,28,ink)
		if focus:
			for i in 3:
				var x := size.x-62+i*12
				draw_polyline(PackedVector2Array([Vector2(x,y-10), Vector2(x+8,y),Vector2(x,y+10)]),Color(ink,0.35+i*0.3),3.5,true)
	else:
		if focus and not highlight_focus:
			draw_rect(Rect2(12,4,size.x-24,2), DARK if primary else GOLD)
		if disabled:
			draw_string(FONT,Vector2(0,size.y*0.5-4),caption,HORIZONTAL_ALIGNMENT_CENTER,size.x,18,ink)
			draw_string(FONT,Vector2(0,size.y*0.5+19),"已占用",HORIZONTAL_ALIGNMENT_CENTER,size.x,16,ink)
			return
		if selected:
			draw_rect(Rect2(size.x*0.5-14,size.y-4,28,3),accent)
		draw_string(FONT,Vector2(0,size.y*0.5+7),caption,HORIZONTAL_ALIGNMENT_CENTER,size.x,21,ink)

func _icon(center: Vector2, ink: Color) -> void:
	match action:
		"menu_start":
			draw_colored_polygon(PackedVector2Array([center+Vector2(-9,-15),center+Vector2(15,0),center+Vector2(-9,15)]),ink)
		"menu_options":
			var gear := PackedVector2Array()
			for tooth in 8:
				for point in [Vector2(-0.36,12),Vector2(-0.22,16),Vector2(0.22,16),Vector2(0.36,12)]:
					gear.append(center+Vector2.UP.rotated((tooth+point.x)*TAU/8)*point.y)
			gear.append(gear[0])
			draw_polyline(gear,ink,2.6,true)
			draw_circle(center,5.5,ink,false,2.5,true)
		"menu_exit":
			draw_arc(center,14,-PI*0.3,PI*1.3,40,ink,3.2,true)
			draw_line(center-Vector2(0,17),center+Vector2(0,1),ink,3.2,true)
