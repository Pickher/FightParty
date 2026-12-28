extends RefCounted
## The case and slate are separate meshes authored in their operator's
## bind frame. During a fall each leaves the hand on its own trajectory.
const Crew := preload("res://scripts/visuals/assault/siege_operator.gd")
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
var props: Array[MeshInstance3D] = []

func setup(parent: Node3D, gun: Node3D) -> void:
	for key in ["Case","Tablet"]:
		var part := gun.get_node(key) as MeshInstance3D
		part.owner = null
		part.reparent(parent,false)
		props.append(part)

func sample(crew: Array[Crew], death: float, riding: bool, burning: bool) -> void:
	for i in props.size():
		var actor := crew[i+1]
		var hand := actor.pose[14]
		var pivot := actor.rest[14]
		if i==1:
			hand = hand.interpolate_with(actor.pose[8],.5)
			pivot = (pivot+actor.rest[8])*.5
		var bind := actor.root.transform*Transform3D(hand.basis,hand.origin-hand.basis*pivot)
		var mesh := props[i]
		mesh.transform = bind
		if death<=0.: continue
		var center := mesh.get_aabb().get_center()
		var p := bind*center
		var air := (.751 if riding else .605)+.067*i if not burning else sqrt(2.*p.y/9.81)
		var after := maxf(0.,death-air)
		var travel := minf(death/air,1.)+.159*(1.-exp(-7.4*after))
		var axis := Basis(Y,-.86)*Basis(Z,PI*.5) if i==0 else Basis(Y,.482)*Basis(X,.873)
		var dir := Vector3(1.2,0.,-.95) if i==0 else Vector3(1.63,0.,.191)
		if riding: dir = Vector3(-2.42,0.,.169) if i==0 else Vector3(1.05,0.,-1.44)
		var u := minf(death/air,1.)
		var spin := u*(1.-u)*(.82 if burning else 2.61)
		var wobble := .331*sin(24.*after)*exp(-8.9*after)
		var rot := Basis(Z,spin+wobble)*bind.basis.orthonormalized().slerp(axis,u)
		rot = rot.scaled_local(Vector3.ONE*Crew.SCALE)
		var clearance := ((Transform3D(rot,-(rot*center))*mesh.get_aabb()).size.y*.5)
		if i==1: clearance = lerpf(clearance,.046,smoothstep(.55,1.,u))
		p += dir*travel*(.36 if burning else 1.)
		p.y = lerpf(p.y,clearance,u)+4.905*air*air*u*(1.-u)+4.905*maxf(0.,after*(.207-after))
		mesh.transform = Transform3D(rot,p-rot*center)
