extends Node3D
## Four slings in the vehicle's incoming flight frame, metres. Each break
## leaves two jointed tails. No integration state, so seeking is reversible.
const Roll := preload("res://scripts/visuals/assault/roof_fall.gd")
const LINKS := 11
const CUT := 5
const BREAK_RATIO := float(CUT)/LINKS
const PITCH := Roll.LENGTH/LINKS
const RADIUS := .092
const GAUGE := .033
const STEEL := Color("c4d7e6")
const IRON := Color("778ea6")
const SAFETY := Color("ffab35")

static var _ring: ArrayMesh
var links := MultiMesh.new()

func setup() -> void:
	if not _ring: _ring = _build_link()
	links.transform_format = MultiMesh.TRANSFORM_3D
	links.use_colors = true
	links.mesh = _ring
	links.instance_count = LINKS*4
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = links
	add_child(batch)

func sample(belly: Transform3D, car: Transform3D, left_age: float, right_age: float) -> void:
	for i in 4:
		var side := -1. if i<2 else 1.
		var z: float = Roll.Rack.STATIONS[i%2]
		var top := belly*Roll.upper(side,z)
		var foot := car*Roll.lower(side,z)
		var age := left_age if i<2 else right_age
		var line := (foot-top).normalized()
		if age<=0.:
			for j in LINKS:
				_link(i,j,top.lerp(foot,(j+.5)/LINKS),line,1.)
			continue
		var scorch := 1.-.68*smoothstep(.28,1.33,age)
		var out := car.basis.x.normalized()*side
		var along := car.basis.z.normalized()*signf(z)
		for end in 2:
			var p := foot if end else top
			# A folded lug can end up flush with the floor after impact.
			p.y = maxf(.14,p.y)
			var n := LINKS-CUT if end else CUT
			for k in n:
				var fraction := float(k)/(n-1)
				var d: Vector3
				if end:
					# The cut end falls first. Keep the loose tail on the
					# outside of the armour as the chassis turns over.
					var a := age*(3.3+fraction*1.7)
					var swing := PI*(1.-exp(-a))
					d = Vector3.UP*cos(swing)+(out+along*.55)*sin(swing)
					d += out*(maxf(.22-d.dot(out),0.)+.14)
					d += along*(.1+.19*sin(age*11.-fraction)*exp(-2.*age))
					d = (-line).lerp(d.normalized(),smoothstep(0.,.09,age)).normalized()
				else:
					# A recoil wave travels from the break up to the lug.
					var wave := age*(9.+signf(z))-.56*(1.-fraction)
					var kick := exp(-2.75*age)*sin(wave)
					var angle := side*(1.53*kick+.18)
					d = Vector3.DOWN.rotated(Vector3.BACK,angle)
					d.z = -.29*kick+.1*signf(z)
					d = line.lerp(d.normalized(),smoothstep(0.,.09,age)).normalized()
				d = _floor_tangent(p,d,along)
				var j := LINKS-1-k if end else k
				_link(i,j,p+d*(PITCH*.5),-d if end else d,scorch)
				p += d*PITCH

# Preserve the pitch of each link when a tail comes to rest on the deck.
func _floor_tangent(p: Vector3,d: Vector3,fallback: Vector3) -> Vector3:
	var min_y := clampf((.14-p.y)/PITCH,-1.,1.)
	if d.y>=min_y: return d
	var flat := Vector3(d.x,0.,d.z)
	if flat.length_squared()<.002: flat = Vector3(fallback.x,0.,fallback.z)
	return flat.normalized()*sqrt(1.-min_y*min_y)+Vector3.UP*min_y

func _link(i: int, j: int, p: Vector3, axis: Vector3, light: float) -> void:
	var x := axis.cross(Vector3.BACK).normalized()
	if x.is_zero_approx(): x = Vector3.RIGHT
	# Every other ring turns a quarter revolution through its neighbour.
	var turn := .47+(j%2)*PI*.5+.11*sin(j*.74+i)
	var basis := Basis(x,axis,x.cross(axis))*Basis(Vector3.UP,turn)
	var paint := STEEL if j%2 else IRON
	if j==0 or j==LINKS-1: paint = SAFETY
	var idx := i*LINKS+j
	links.set_instance_transform(idx,Transform3D(basis,p))
	links.set_instance_color(idx,Color(paint.r*light,paint.g*light,paint.b*light))

## A swept steel rod with straight flanks and two rounded ends. The inner
## length equals one pitch, so successive rings bear against one another.
static func _build_link() -> ArrayMesh:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = .44
	mat.roughness = .31
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	mesh.set_material(mat)
	const ARC := 6
	const SECTIONS := (ARC+1)*2
	const SIDES := 6
	for i in SECTIONS:
		var t := (i%(ARC+1))*PI/ARC
		var s := 1. if i<=ARC else -1.
		var radial := Vector3(cos(t)*s,sin(t)*s,0.)
		var center := radial*RADIUS + Vector3.UP*s*(PITCH*.5+GAUGE-RADIUS)
		for j in SIDES:
			var v := j*TAU/SIDES
			var normal := radial*cos(v)+Vector3.BACK*sin(v)
			mesh.set_normal(normal)
			mesh.add_vertex(center+normal*GAUGE)
			var a := i*SIDES
			var b := (i+1)%SECTIONS*SIDES
			var k := (j+1)%SIDES
			for idx in [a+j,a+k,b+j,b+j,a+k,b+k]: mesh.add_index(idx)
	return mesh.commit()
