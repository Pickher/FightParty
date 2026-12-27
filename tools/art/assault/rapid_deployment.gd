extends "res://tools/art/assault/airlift.gd"
## Independent visual timeline. Timing comes from the unit definition. The
## camera remains on the ground so the ship must physically clear the frame.
const Boarding = preload("res://scripts/visuals/assault/boarding.gd")
const Layer = preload("res://scripts/visuals/assault/transport_layer.gd")
const Flight = Layer.Flight
const SPEC = "res://data/forces/远征军/防卫运输机/unit.json"
const LEAD := .87
var actor := Boarding.new()
var renderer := Layer.new()
var members: Array[Drop] = []
var unit_data: Dictionary
var config: Dictionary
var cells: float
var phase: String
var progress := 0.
var route := 0.
var phase_label := ""
var time_scale := 1.

func _setup_actors() -> void:
	unit_data = JSON.parse_string(FileAccess.get_file_as_string(SPEC))
	config = unit_data.skills.airlift
	cells = unit_data.size[0]/Layer.LENGTH_METRES
	titles = ["快速部署","挂载飞行","战场视角"]
	notes = ["","",""]
	lengths = []
	for i in 3:
		var rate := .40 if i==1 else 1.
		var transit := .8 if i==1 else float(config.flight_seconds)
		var duration := LEAD+transit+(float(config.ascent_seconds)+float(config.descent_seconds))/rate
		lengths.append(duration+(1.34 if i==1 else 4.*float(config.transfer_seconds)+.98))
	last = 2
	add_child(actor)
	actor.setup(0)
	for i in 4:
		var body := Drop.new()
		add_child(body)
		body.setup(Heavy if i<2 else Scout,1.57 if i<2 else 1.)
		members.append(body)

func _sample() -> void:
	var loaded := index==1
	time_scale = .40 if loaded else 1.
	var takeoff := LEAD
	var depart := takeoff+float(config.ascent_seconds)/time_scale
	var enter := depart+(.8 if loaded else float(config.flight_seconds))
	var release := enter+float(config.descent_seconds)/time_scale
	var age := time-release
	var duration := 4.*float(config.transfer_seconds)
	route = clampf((time-depart)/(enter-depart),0.,1.)
	if time<takeoff:
		phase = "standby"
		progress = time/LEAD
		phase_label = "准备起飞"
	elif time<depart:
		phase = "takeoff"
		progress = (time-takeoff)/(depart-takeoff)
		phase_label = "加速离场"
	elif time<enter:
		phase = "transit"
		progress = route
		phase_label = "跨场空运"
	elif time<release:
		phase = "arrival"
		progress = (time-enter)/(release-enter)
		phase_label = "进场制动"
	else:
		phase = "dropping" if not loaded else "escort"
		progress = clampf(age/duration,0.,1.)
		phase_label = "挂载就位" if loaded else ("低空投放" if age<duration else "部署完成")
	notes[index] = phase_label+("   /   0.40 ×" if loaded else "   /   1.00 ×")
	for body in members: body.hide()
	var drift := smoothstep(0.,1.,route)
	field.set_shader_parameter("scroll",32.*drift)
	field.set_shader_parameter("destination",drift)
	var far_view := index==2
	var angle := -1.08 if index==0 else (-.945 if loaded else .09)
	var tilt := .27 if index==0 else (.236 if loaded else .852)
	var end := smoothstep(duration-.28,duration+.91,age) if not loaded else 0.
	var center := Vector3(0.,(5.35 if loaded else (1.6 if far_view else 2.6))-.58*end,0.)
	var size := 16.4 if far_view else (9.85 if loaded else 9.82)
	_view(center,size-end*1.12,angle,tilt)
	var dir := Vector2.UP if far_view else Vector2.DOWN
	var side := -1. if far_view else 1.
	var forward := Vector3(dir.x,0.,dir.y)
	var speed_m := float(unit_data.speed)/cells
	var track := maxf(0.,age)
	var position := Vector3.ZERO
	if not loaded:
		var run := track-.30*minf(track,duration)*minf(track,duration)/duration
		if track>duration: run += .65*(track-duration)*(track-duration)
		position = forward*(speed_m*run-2.41*drift)
	else:
		position = forward*(.58*maxf(0.,age))
	var bounds := get_viewport().get_visible_rect()
	var scale_factor := camera.size*cells/bounds.size.y
	var anchor := camera.unproject_position(position)*scale_factor
	var shift := Flight.offset(anchor,Rect2(Vector2.ZERO,bounds.size*scale_factor),phase,progress,side)/cells
	var look := Flight.bearing(dir,phase,progress,side)
	var spin := Basis(Vector3.UP,PI*.5-look.angle())
	actor.basis = spin*Flight.attitude(phase,progress,side,loaded)
	# Screen-space acceleration converted to a vertical rise and lateral travel.
	var right := camera.global_basis.x
	var vertical := camera.global_basis.y
	var up := -shift.y
	position += right*shift.x
	var rise := up*vertical.y
	position += Vector3.UP*rise+Vector3(vertical.x,0.,vertical.z)*up
	actor.position = position
	actor.visible = phase!="transit"
	if actor.visible:
		renderer.sample_aircraft(actor,{"airlift_phase":phase},time,progress,Vector3.ZERO,0.,loaded,config.ramp_distance/cells)
		var hover := .065*sin(6.*time)
		actor.position.y += hover*(1.-smoothstep(0.,LEAD,time))
	var boots := PackedVector3Array([EMPTY,EMPTY,EMPTY,EMPTY])
	if not loaded and age>=0.:
		_show_team(age,speed_m,forward,dir.angle(),boots)
	field.set_shader_parameter("boots",boots.slice(0,3))
	field.set_shader_parameter("fourth_boot",boots[3])
	field.set_shader_parameter("carrier",position)
	field.set_shader_parameter("opacity",.45*(1.-smoothstep(0.,7.,up)) if actor.visible else 0.)
	field.set_shader_parameter("cargo",actor.rack.vehicle.global_position if loaded and actor.visible else EMPTY)
	hud.queue_redraw()

func _show_team(age: float, v: float, forward: Vector3, heading: float, boots: PackedVector3Array) -> void:
	var step_time := float(config.transfer_seconds)
	var duration := step_time*4.
	var fall := Drop.fall_time(HEIGHT)
	for i in members.size():
		var tick := (age-i*step_time)/step_time
		if tick<0.: continue
		var body := members[i]
		var z := v*(i*step_time-.3*pow(i*step_time,2.)/duration)-2.41+Carrier.RELEASE_Z
		var side := (1. if i%2==0 else -1.) * (.75 if i<2 else .45)
		var delta := forward*.55 +Vector3.RIGHT*side
		body.position = forward*z+delta
		var t := fall*(tick/Boarding.CONTACT-1.) if tick<Boarding.CONTACT else (tick-Boarding.CONTACT)*step_time*1.7
		body.sample(t,HEIGHT,delta/fall,heading)
		boots[i] = body.position+body.offset.position

func _draw_hud() -> void:
	super._draw_hud()
	if phase!="transit" or index==1: return
	var mid := hud.size*.5
	var fade := smoothstep(0.,.12,route)*(1.-smoothstep(.82,1.,route))
	var bg := Color("081729")
	bg.a = .82*fade
	hud.draw_rect(Rect2(mid-Vector2(253,62),Vector2(506,124)),bg)
	var a := mid+Vector2(-197,22)
	var b := mid+Vector2(197,22)
	var blue := Color(ICE,fade)
	var warm := Color(GOLD,fade)
	hud.draw_line(a,b,Color(.4,.62,.72,.55*fade),2.,true)
	hud.draw_line(a,a.lerp(b,route),warm,3.,true)
	for point in [a,b]:
		hud.draw_arc(point,7.,0.,TAU,24,blue,2.,true)
	hud.draw_circle(a.lerp(b,route),5.,warm)
	hud.draw_string(FontFace,mid+Vector2(-204,-14),"跨场空运",HORIZONTAL_ALIGNMENT_LEFT,-1,23,Color(INK,fade))
	hud.draw_string(FontFace,mid+Vector2(78,-14),"%.2f / %.1f s"%[route*config.flight_seconds,config.flight_seconds],HORIZONTAL_ALIGNMENT_RIGHT,128,18,blue)
