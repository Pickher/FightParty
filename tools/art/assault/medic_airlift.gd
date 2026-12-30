extends Node3D
## Two seekable close-ups. The ramp toe and the touchdown mark are both at
## the origin of the review stage. The transport supplies the actual poses.
const Boarding := preload("res://scripts/visuals/assault/boarding.gd")
const Transport := preload("res://scripts/visuals/assault/transport_layer.gd")
const KIND := Boarding.MedicLayer.KIND
const RANGE_M := 1.8*Transport.LENGTH_METRES/3.2
const LEAD := 1.4
const SECONDS := 2.5
var board := Boarding.new()
var feet := Vector3.UP*20.

func setup() -> void:
	add_child(board)
	board.setup(0)

func _board(t: float) -> void:
	board.position = -Boarding.TOE
	board.craft.position = Vector3.ZERO
	var distance := lerpf(-LEAD,Boarding.PASSAGE,t/2.02)
	var door := smoothstep(-.09,.46,t)*(1.-smoothstep(2.02,2.49,t))
	var passage := maxf(0.,distance/Boarding.PASSAGE) if t<2.02 else -1.
	board.sample_release(KIND,-1.,RANGE_M)
	board.sample_battle(t,door,0.,passage,true,Vector3.INF,0.,KIND)
	if passage<0. or not board.medic:
		feet = Vector3.UP*20.
		return
	if distance<0.:
		# Continue the same stride up to the foot of the ramp. Blend the
		# leading boot onto the deck before the pelvis reaches the incline.
		var z := Boarding.TOE.z+distance
		board.medic.position = Vector3(0.,0.,z)
		board.medic.pose_board(0.,distance,atan2(board._height(z+.23),.46))
	feet = board.medic.global_position

func _release(u: float) -> void:
	# The soldier carries a little forward momentum. After contact, keep the
	# mark fixed and continue the flyby on the aircraft alone.
	var flight := u/Boarding.CONTACT
	var run := RANGE_M+Boarding.RELEASE_Z+.58
	board.position = Vector3.BACK*(RANGE_M+run*minf(0.,flight-1.))
	board.craft.position = Vector3(0.,Transport.Flight.HOVER,run*maxf(0.,flight-1.))
	board.sample_battle(SECONDS*u,0.,1.,-1.,true,Vector3.INF,0.,KIND)
	board.sample_release(KIND,u,RANGE_M)
	var drop: Boarding.Drop = board.releases.get(KIND)
	feet = drop.offset.global_position if drop else Vector3.UP*20.

func sample(boarding: bool, u: float, camera: Camera3D, yaw: float, top: bool) -> void:
	var center: Vector3
	var size: float
	var azimuth: float
	var tilt: float
	if boarding:
		_board(SECONDS*u)
		var wide := smoothstep(.51,1.,u)
		center = Vector3(0.,1.04+.33*smoothstep(.2,.55,u)+.21*wide,lerpf(-1.05,3.25,u))
		size = 3.46+2.72*wide
		azimuth = 1.86+.63*smoothstep(0.,.95,u)
		tilt = .16+.17*wide
	else:
		_release(u)
		var follow := smoothstep(.19,.65,u)
		center = Vector3(0.,lerpf(3.53,1.04,follow),.1*(1.-follow))
		size = lerpf(5.66,3.26,smoothstep(.19,.84,u))
		azimuth = 2.05+.61*smoothstep(.05,1.,u)
		tilt = .13+.125*follow
	var a := azimuth+yaw
	var b := .852 if top else tilt
	camera.position = center+Vector3(sin(a)*cos(b),sin(b),cos(a)*cos(b))*16.
	camera.look_at(center)
	camera.size = size
