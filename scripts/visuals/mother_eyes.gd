extends Node3D
## All seven eyes detach from the same pose, with independent ballistic
## arcs. Time is relative to the rupture, not the mother's death event.
const LENS = preload("res://scripts/visuals/mother_eyes.gdshader")
const GRAVITY := 11.4
const GRIP := .63
const END := 1.90
# Centres fitted to the seven emissive patches of the original crown.
# Each row gives centre, radius, final x/z, apex height, revolutions.
const EYES := [
	[Vector3(0.,.743,.686),.154,Vector2(-.26,1.76),1.88,1.06],
	[Vector3(-.305,.678,.618),.051,Vector2(-.85,1.05),1.14,-1.36],
	[Vector3(.305,.678,.618),.051,Vector2(.58,1.39),1.37,1.72],
	[Vector3(-.402,.740,.530),.074,Vector2(-1.46,.76),1.52,1.29],
	[Vector3(.402,.740,.530),.074,Vector2(1.41,.65),1.16,-1.08],
	[Vector3(-.513,.813,.370),.091,Vector2(-1.56,-.52),1.24,-.83],
	[Vector3(.513,.813,.370),.091,Vector2(1.21,-.94),1.67,1.17]
]
const LINKS := 6
var globes := MultiMeshInstance3D.new()
var nerves := MultiMeshInstance3D.new()
var _links := 0

func setup() -> void:
	var lens := ShaderMaterial.new()
	lens.shader = LENS
	_prepare(globes,lens,EYES.size(),28)
	var membrane := StandardMaterial3D.new()
	membrane.albedo_color = Color("6c2943")
	membrane.roughness = .29
	_prepare(nerves,membrane,EYES.size()*LINKS*2,8)
	sample(-1.)

func _prepare(batch: MultiMeshInstance3D, material: Material, amount: int, sides: int) -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.
	ball.height = 2.
	ball.radial_segments = sides
	ball.rings = sides >> 1
	ball.material = material
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_custom_data = batch==globes
	instances.mesh = ball
	instances.instance_count = amount
	instances.custom_aabb = AABB(Vector3(-2.,-.3,-2.),Vector3(4.,2.6,4.))
	batch.multimesh = instances
	add_child(batch)

func sample(age: float) -> void:
	visible = age>=0. and age<END
	_links = 0
	var count := 0
	if visible:
		for row in EYES:
			if _eye(row,age,count): count += 1
	globes.multimesh.visible_instance_count = count
	nerves.multimesh.visible_instance_count = _links
	visible = count>0

func _eye(row: Array, age: float, index: int) -> bool:
	var start: Vector3 = row[0]*Vector3(1.16,1.16,1.14)
	var radius: float = row[1]*1.16
	var finish := Vector3(row[2].x,radius+.016,row[2].y)
	var up := sqrt(2.*GRAVITY*(row[3]-start.y))
	var down := sqrt(2.*GRAVITY*(row[3]-finish.y))
	var flight := (up+down)/GRAVITY
	var bounce := .48*down/GRAVITY
	var elapsed := age-flight
	var sink := smoothstep(bounce+.10,bounce+.44,elapsed)
	if sink>=1.: return false
	# Friction brakes the roll after the second contact. Use the same
	# integrated displacement for spin and travel to allow precise seeking.
	var roll := clampf(elapsed-bounce,0.,.20)
	var travel := minf(age,flight)+GRIP*clampf(elapsed,0.,bounce)+.46*roll*(1.-2.5*roll)
	var fraction := travel/(flight+GRIP*bounce+.046)
	var center := start.lerp(finish,fraction)
	if elapsed<0.:
		center.y = start.y+age*(up-.5*GRAVITY*age)
	else:
		center.y = finish.y+.5*GRAVITY*maxf(0.,elapsed*(bounce-elapsed))
	center.y -= (2.*radius+.025)*sink
	var spin := Vector3(.51,.39*signf(start.x),row[4]*.62).normalized()
	var socket := Basis(Vector3.UP,start.x*1.19)*Basis(Vector3.RIGHT,-.20)
	if is_zero_approx(start.x):
		# Keep the main iris legible while it spins past the smaller eyes.
		spin = Vector3(-.2,.27,1.).normalized()
	var axes := Basis(spin,TAU*row[4]*fraction)*socket
	var squash := .29*(1.-smoothstep(0.,.069,absf(elapsed)))
	center.y -= radius*squash
	var size := Vector3(1.+.16*squash,1.-squash,1.+.16*squash)*radius
	globes.multimesh.set_instance_transform(index,Transform3D(axes.scaled(size),center))
	globes.multimesh.set_instance_custom_data(index,Color(sink,0.,0.,0.))
	var velocity := finish-start
	velocity.y = up-age*GRAVITY if elapsed<0. else 0.
	_cords(center,axes,radius,velocity.normalized(),age,elapsed)
	return true

func _cords(center: Vector3, axes: Basis, radius: float, drag: Vector3, age: float, elapsed: float) -> void:
	var length := 1.-smoothstep(-.07,.16,elapsed)
	if length<=.01: return
	var root := center-axes.z*radius*.85
	for side in [-1.,1.]:
		var prev := root
		for j in range(1,LINKS+1):
			var q := float(j)/LINKS
			var u := q*length
			var point := root-axes.z*radius*u*(1.04-.46*u)-drag*radius*u*u
			point += axes.x*radius*side*u*(.34+.22*sin(u*7.+age*17.))
			point.y = maxf(.016,point.y-.21*radius*u*u)
			var axis := point-prev
			if axis.length_squared()>.0000005:
				var up := Vector3.RIGHT if absf(axis.normalized().y)>.98 else Vector3.UP
				var width := (.19-.15*q)*radius*length
				var basis := Basis.looking_at(axis,up).scaled_local(Vector3(width,width,axis.length()*.84))
				nerves.multimesh.set_instance_transform(_links,Transform3D(basis,(point+prev)*.5))
				_links+=1
			prev = point
