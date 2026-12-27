extends Node3D
## Flight actor. Parent coordinates are metres, +Z forward, +Y up. A single
## rigid reference carries both the closed aircraft and its optional payload.
const Ship := preload("res://scripts/visuals/assault_transport.gd")
const Rack := preload("res://scripts/visuals/assault/cargo_rack.gd")
const Glow := preload("res://scripts/visuals/ground_trails.gd")
const SIZE := 4.
const RELEASE_Z := -1.42
const LOAD_TIME := 2.64
var craft := Ship.new()
var jets := Glow.new()
var rack: Rack

func setup(with_vehicle := false) -> void:
	add_child(craft)
	craft.setup()
	craft.sample(0.,1.)
	# Cancel the authored hover offset. The parent origin stays on the belly.
	craft.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*SIZE),Vector3.ZERO)*craft.hull_frame().affine_inverse()
	add_child(jets)
	jets.setup(24)
	if with_vehicle:
		rack = Rack.new()
		add_child(rack)
		rack.setup()

func fly(frame: Transform3D, t: float, thrust := 1.) -> void:
	transform = frame
	jets.begin()
	for socket in ["EngineL","EngineR"]:
		var nozzle := craft.transform*craft.mount(socket)
		var down := -nozzle.basis.y.normalized()
		var end := nozzle.origin+down*(1.14+.48*thrust+.076*sin(45.*t+nozzle.origin.x))
		jets.glow(nozzle.origin,Vector3(.43,.28,.43),Color(.14,.60,1.,.97))
		jets.streak(nozzle.origin,end,.27,Color(.077,.50,1.,.76))
		jets.streak(nozzle.origin,nozzle.origin.lerp(end,.68),.156,Color(.62,.96,1.,.95))
		var ground := frame*nozzle.origin
		ground.y = .01
		jets.glow(frame.affine_inverse()*ground,Vector3(1.53,.12,1.53),Color(.12,.56,1.,.29*thrust))
	jets.finish()

## While engaging, the tank rests on the pad. The arms first descend past
## the shoulders of the vehicle, then close horizontally on the four pins.
func pickup(t: float) -> void:
	var settle := 1.-smoothstep(.0,1.35,t)
	var extension := smoothstep(.68,1.94,t)
	var lock := smoothstep(1.97,2.46,t)
	var rise := smoothstep(LOAD_TIME,4.82,t)
	var forward := maxf(t-3.64,0.)
	var lean := smoothstep(3.65,5.,t)
	var height := -Rack.VEHICLE_Y+1.42*settle+2.41*rise
	var frame := Transform3D(Basis(Vector3.RIGHT,.092*lean),Vector3(0,height,.71*forward*forward))
	fly(frame,t,.64+.65*sin(PI*rise)+.31*rise)
	rack.sample(extension,lock)
	rack.vehicle.position.y = -height if t<LOAD_TIME else Rack.VEHICLE_Y

## The four clamps are rigid. Pitch and roll are applied exactly once to both
## models so the treads do not lag behind or swing through the fuselage.
func carry(frame: Transform3D, t: float) -> void:
	rack.sample(1.,1.)
	rack.vehicle.position.y = Rack.VEHICLE_Y
	fly(frame,t)
