extends Node3D
## Model-local effects. Timing comes from the animation, never a gameplay clock.
const Trails = preload("res://scripts/visuals/ground_trails.gd")
const ICE := Color("53dfff")
const HOT := Color("ff862c")
const MINT := Color("49ffc3")
const FORWARD := Vector3.BACK
var glow := Trails.new()
var solids := MultiMeshInstance3D.new()
var rounds := MultiMeshInstance3D.new()
var ammunition := 0
var lamp := OmniLight3D.new()
var count := 0

# [clip, release phase, attachment, shot number]
static func salvos(key: String) -> Array:
	var out := []
	match key:
		"demolisher":
			out = [["fire_r",1./3.,"MuzzleR",0],["fire_l",1./3.,"MuzzleL",1]]
		"tank":
			for i in 8:
				out.append(["fire",.20+.07*i,"Muzzle"+str(i),i])
		"transport":
			for i in 4:
				out.append(["fire",.24+.12*i,"Muzzle",i])
		"star":
			for i in 6:
				for side in 2:
					out.append(["fire",.25+.1*i,"Muzzle"+str(i%3)+("L" if side==0 else "R"),2*i+side])
	return out

func setup() -> void:
	add_child(glow)
	glow.setup(320)
	# Empty batches may be culled for a frame after seeking straight into an attack.
	glow.custom_aabb = AABB(Vector3(-3,-2,-3),Vector3(6,6,10))
	var mesh := BoxMesh.new()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = .65
	mesh.material = material
	add_child(solids)
	solids.multimesh = MultiMesh.new()
	solids.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	solids.multimesh.use_colors = true
	solids.multimesh.mesh = mesh
	solids.multimesh.instance_count = 60
	solids.custom_aabb = glow.custom_aabb
	solids.multimesh.visible_instance_count = 0
	solids.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Three stepped sections per projectile, plus four little stabilizers on rockets.
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 10
	cylinder.top_radius = .36
	cylinder.bottom_radius = .5
	cylinder.height = 1.
	cylinder.material = material
	add_child(rounds)
	rounds.multimesh = MultiMesh.new()
	rounds.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	rounds.multimesh.use_colors = true
	rounds.multimesh.mesh = cylinder
	rounds.multimesh.instance_count = 32
	rounds.multimesh.visible_instance_count = 0
	rounds.custom_aabb = glow.custom_aabb
	rounds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lamp)
	lamp.omni_range = 1.65
	lamp.light_energy = 0.

func _box(p: Vector3, basis_at: Basis, size: Vector3, color: Color) -> void:
	solids.multimesh.set_instance_transform(count,Transform3D(basis_at.scaled_local(size),p))
	solids.multimesh.set_instance_color(count,color)
	count += 1

func _shell(p: Vector3, axis: Basis, size: Vector3, c: Color) -> void:
	rounds.multimesh.set_instance_transform(ammunition,Transform3D(axis.scaled_local(size),p))
	rounds.multimesh.set_instance_color(ammunition,c)
	ammunition += 1

func _light(p: Vector3, c: Color, energy: float) -> void:
	if energy > lamp.light_energy:
		lamp.position = p
		lamp.light_color = c
		lamp.light_energy = energy

func _pulse(p: Vector3, radius: float, color: Color, strength := 1.) -> void:
	glow.glow(p,Vector3.ONE*radius,Color(color,strength*.71))
	glow.glow(p,Vector3.ONE*radius*.39,Color(Color.WHITE,strength))

func _ring(p: Vector3, r: float, c: Color, width: float, axis := Basis.IDENTITY) -> void:
	for i in 24:
		var a := TAU*i/24.
		var b := TAU*(i+1)/24.
		glow.streak(p+axis*Vector3(cos(a),0,sin(a))*r,p+axis*Vector3(cos(b),0,sin(b))*r,width,c)

func _shots(actor, state: String, u: float) -> void:
	var mech: bool = actor.key == "demolisher"
	var rocket: bool = actor.key == "tank"
	var color := HOT if mech or rocket else ICE
	var scale := 1. if mech else (.63 if rocket else .43)
	for shot in salvos(actor.key):
		if state != shot[0]: continue
		var seconds: float = (u-shot[1])*actor.player.current_animation_length
		var t := seconds / (.39 if mech else (.42 if rocket else .21))
		if t < 0. or t > 1.18: continue
		var start: Vector3 = actor.origins[shot[3]]
		var hit := Vector3(start.x*.38,.39 if mech or rocket else start.y*.72,2.38)
		if actor.key == "star": hit.y = start.y + .22
		if seconds < .126:
			var muzzle: Vector3 = actor.mount(shot[2]).origin
			var gain := 1.-seconds/.126
			_pulse(muzzle,.51*scale*gain,color)
			glow.streak(muzzle,muzzle+FORWARD*.54*gain*scale,.17*gain*scale,Color("fff4c5"))
			_light(muzzle,color,1.5*gain)
		if t >= 1.:
			_pulse(hit,(1.18-t)*1.95*scale,color)
			continue
		var loft := .34 if rocket else (.18 if mech else 0.)
		if actor.key == "star": loft = .105
		var d := clampf(t*(.57+.43*t) if rocket else t,0.,1.)
		var arc := Vector3.UP * loft
		var p := start.lerp(hit,d)+arc*4.*d*(1.-d)
		var v := (hit-start+arc*4.*(1.-2.*d)).normalized()
		var tail := p-v*minf(.47,p.distance_to(start))
		if mech or rocket:
			var axis := Basis(Quaternion(Vector3.UP,v))
			_shell(p,axis,Vector3(.104,.196,.104)*scale,Color("414b58"))
			_shell(p+v*.105*scale,axis,Vector3(.082,.061,.082)*scale,Color("f09529"))
			_shell(p-v*.097*scale,axis,Vector3(.113,.031,.113)*scale,Color("b4c4cb"))
			if rocket:
				for fin in 2:
					_box(p-v*.078*scale,axis.rotated(v,fin*PI*.5),Vector3(.155,.078,.017)*scale,Color("bc7228"))
			glow.streak(p-v*.105*scale,tail,.066*scale,color)
			_pulse(p-v*.114*scale,.122*scale,HOT)
		else:
			glow.streak(tail,p,.052,color)
			glow.streak(tail,p,.022,Color.WHITE)
			_pulse(p,.097,color)

func _burn(actor, u: float) -> void:
	var on := smoothstep(.145,.24,u)*(1.-smoothstep(.72,.82,u))
	if on <= 0.: return
	var port: Transform3D = actor.mount("Muzzle0")
	var p := port.origin
	var v := port.basis.z
	_light(p+v*.33,HOT,on*2.)
	# Two interleaved vortices shear the jet. The core burns white near the nozzle.
	for i in 78:
		var f := fposmod(i*.618+u*3.8,1.)
		var angle := i*2.3999+u*7.
		var r := (.018+f*f*.36)*sin(i*47.52+2.)
		var q := p + v*(.02+f*2.25*on) + Vector3(cos(angle)*r,sin(angle)*r+f*f*.13,0)
		var size := (.065+f*.232)*on*(.82+.21*sin(4.1*i))
		var color := Color("fff9bd").lerp(Color("ff8129"),smoothstep(0.,.43,f)).lerp(Color("ff3406"),smoothstep(.42,.94,f))
		glow.glow(q,Vector3(size,size,size*1.65),Color(color,(1.-f*f)*on*.86))
		if i%4 == 0:
			q.y += f*r*1.65
			glow.streak(q-v*.08,q,.013,Color(HOT,on))
	for i in 24:
		var t := fposmod(i*.378+u*2.8,1.)
		var a := i*2.398
		var opening := Vector3(sin(a)*.52,cos(a)*.298+.14,0)
		var end := p+(v*2.21+opening)*on*t
		glow.streak(end-(v+opening)*.174,end,.042*on,Color(1.,.32+.41*(1.-t),.03,sin(PI*t)))
	glow.streak(p,p+v*.42*on,.085,Color(ICE,on))

func _repair(actor, u: float) -> void:
	var on := smoothstep(.207,.27,u)*(1.-smoothstep(.74,.812,u))
	if on <= 0.: return
	var p: Vector3 = actor.mount("Muzzle").origin
	var goal := Vector3(-.02,.86,2.05)
	_pulse(p,.162*on,MINT)
	glow.streak(p,goal,.097*on,Color(MINT,.47))
	glow.streak(p,goal,.024*on,Color("bffff5"))
	_light(p,MINT,.65*on)
	for i in 12:
		var t := fposmod(i/12.+u*2.55,1.)
		var a := t*TAU*1.7 + u*8.
		_pulse(p.lerp(goal,t)+Vector3(sin(a),cos(a),0)*.071,.032*on,MINT)
	for i in 3:
		var t := fposmod(u*1.62+i/3.,1.)
		_ring(goal+Vector3.UP*(t-.48)*.63,.155+.07*sin(PI*t),Color(MINT,sin(PI*t)*on),.023)
	glow.streak(goal-Vector3.UP*.127,goal+Vector3.UP*.127,.049*on,MINT)
	glow.streak(goal-FORWARD*.127,goal+FORWARD*.127,.049*on,MINT)

func _beam(actor, u: float) -> void:
	var port: Transform3D = actor.mount("Lance")
	var p := port.origin
	var focus := p+port.basis.z*.415
	var charge := smoothstep(.14,.51,u)*(1.-smoothstep(.64,.765,u))
	if charge <= 0.: return
	_light(focus,ICE,2.*charge)
	_pulse(focus,.328*charge,ICE)
	for i in 18:
		var a := i*2.39996+u*7.
		var f := fposmod(i*.618-u*2.6,1.)
		var b := focus+Vector3(sin(a)*.295,cos(a)*.295,-.35)*f
		glow.streak(b,b.lerp(focus,.22),.014*charge,ICE)
	for side in [-1.,1.]:
		glow.streak(focus,p+port.basis.x*.206*float(side),.039*charge,ICE)
	var power := smoothstep(.51,.535,u)*(1.-smoothstep(.658,.703,u))
	var end := focus+port.basis.z*3.65
	glow.streak(focus,end,.24*power,Color(ICE,.56))
	glow.streak(focus,end,.087*power,Color("d4ffff"))
	for i in 3:
		_ring(focus+port.basis.z*(u-.51)*(.9+i*1.46),(.112+i*.047)*power,ICE,.022*power,Basis(Vector3.RIGHT,PI*.5))

func _overload(actor, u: float) -> void:
	var port: Transform3D = actor.mount("Reactor")
	var on := smoothstep(.167,.32,u)*(1.-smoothstep(.56,.83,u))
	var energy := on*(.88+.12*cos(u*TAU*12.))
	var p := port.origin
	_light(p,ICE,2.5*energy)
	for s in [-1.,1.]:
		var q: Vector3 = p+port.basis.x*.182*float(s)
		_pulse(q,.276*energy,ICE)
		glow.streak(q,q+Vector3(0,.144,-.5)*energy,.114*energy,ICE)
		for i in 14:
			var f := fposmod(i*.619+u*3.3,1.)
			var v := Vector3(sin(4.*i)*.28,cos(i*3.6)*.28+.23,-.65)
			glow.streak(q+v*f,q+v*(f+.072),.014*energy,Color(ICE,1.-f))
		if u > .215:
			var a := clampf((u-.215)*2.45,0.,1.)
			_ring(q-Vector3.FORWARD*(-a*.3),.03+a*.32,Color(ICE,1.-a),.032,Basis(Vector3.RIGHT,PI*.5))

func _exhaust(actor, state: String, u: float) -> void:
	var active := (1.-smoothstep(.01,.17,u)) if state=="death" else 1.
	var gain := (1. if state=="move" else .52)*active
	if actor.key == "star" or actor.key == "transport":
		var lift: bool = actor.key=="transport"
		for side in ["L","R"]:
			var port: Transform3D = actor.mount("Engine"+side)
			var v := -port.basis.y if lift else -port.basis.z
			var p := port.origin
			var size := gain*(.96+.04*cos(TAU*8.*u))
			var l := (.46 if lift else .64)*size
			if lift: l = minf(l,maxf(.014,p.y))
			_pulse(p,(.153 if lift else .245)*active,ICE)
			glow.streak(p,p+v*l,.124*size,ICE)
			glow.streak(p,p+v*l*.69,.066*size,Color.WHITE)
			if lift and state=="land" and p.y < .47:
				var t := fposmod(u*4.,1.)
				_ring(Vector3(p.x,.012,p.z),.11+t*.36,Color(ICE,.3*(1.-t)),.031)
	elif state=="move" and actor.key in ["tank","pyro"]:
		for side in ["L","R"]:
			var p: Vector3 = actor.mount("Exhaust"+side).origin
			_pulse(p,.113,HOT if actor.key=="pyro" else ICE)
			for i in 10:
				var f := fposmod(u*3.+i*.618,1.)
				var q := Vector3(p.x+sin(i*7.)*.05,.03+.10*f,p.z-.06-.7*f)
				glow.glow(q,Vector3(.14,.07,.21)*(.5+f),Color(.72,.51,.33,.154*(1.-f)))

func _breakup(actor, u: float) -> void:
	var key: String = actor.key
	var port := "Reactor" if key in ["demolisher","medic"] else ("Core" if key in ["transport","star"] else "Blast")
	var p: Vector3 = actor.mount(port).origin
	var electrical := key in ["star","transport","medic"]
	var color := ICE if electrical else HOT
	if key=="transport" or key=="star":
		var impact := (u-(.48 if key=="transport" else .6))/.36
		if impact>=0. and impact<1.:
			var floor_point := Vector3(p.x,.022,p.z)
			_ring(floor_point,.15+1.05*impact,Color(HOT,.68*(1.-impact)),.046)
			for i in 16:
				var edge := Vector3(sin(i*2.4),.08,cos(i*2.4))
				var hit := floor_point+edge*(.24+.82*impact)
				glow.streak(hit-edge*.1,hit,.017,Color(HOT,1.-impact))
				glow.glow(hit,Vector3(.27,.15,.27),Color(.8,.61,.47,.26*(1.-impact)))
	var t := (u-float({"demolisher":.144,"star":.19,"pyro":.15,"tank":.18,"medic":.09,"transport":.17}[key]))*1.66
	if t < 0. or t >= 1.: return
	var scale := .27 if key=="medic" else (.64 if key=="demolisher" else 1.)
	var energy := (1.-smoothstep(.03,.49,t))*scale
	_pulse(p,(.52+.56*sin(PI*minf(1.,t*2.6)))*energy,color)
	_light(p,color,3.*energy)
	if key!="medic":
		for i in 9:
			var q := p+Vector3(cos(i*2.4),sin(i*8.)+.62,sin(i*2.4))*(.12+t*.65)*scale
			_pulse(q,energy*(.35+.17*sin(i*19.)),HOT if i%3==0 else color)
	for i in 36:
		var v := Vector3(cos(i*2.4),.74+.6*sin(i*17.),sin(i*2.4))*(.62+.58*sin(54.*i))*scale
		var q := p+v*t*1.9-Vector3.UP*t*t*2.2
		if q.y > .016:
			glow.streak(q,q-(v-Vector3.UP*t*2.)*.118,.019*(1.-t),Color(color,.98-t))
			if i%4==0 and key!="medic":
				_box(q,Basis.from_euler(v*t*9.),Vector3(.075,.043,.087)*(1.-t),Color("424555"))

func display(actor, state: String, u: float) -> void:
	count = 0
	ammunition = 0
	glow.begin()
	lamp.light_energy = 0.
	_exhaust(actor,state,u)
	match state:
		"fire","fire_l","fire_r":
			if actor.key == "pyro": _burn(actor,u)
			else: _shots(actor,state,u)
		"lance": _beam(actor,u)
		"heal": _repair(actor,u)
		"overload": _overload(actor,u)
		"death": _breakup(actor,u)
	rounds.multimesh.visible_instance_count = ammunition
	solids.multimesh.visible_instance_count = count
	glow.finish()
