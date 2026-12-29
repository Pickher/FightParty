extends Node3D
## Tongues of flame, smoke and embers share clip time with the shrinking body.
const FIRE = preload("res://scripts/visuals/infector_fire.gdshader")
var plumes := MultiMeshInstance3D.new()
var sparks := MultiMeshInstance3D.new()
var light := OmniLight3D.new()

func setup() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_batch(plumes,quad,12)
	plumes.material_override = ShaderMaterial.new()
	plumes.material_override.shader = FIRE
	var ember := SphereMesh.new()
	ember.radial_segments = 5
	ember.rings = 3
	_batch(sparks,ember,52)
	var hot := StandardMaterial3D.new()
	hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hot.albedo_color = Color("ffb32b")
	sparks.material_override = hot
	light.light_color = Color("ff7421")
	light.omni_range = 2.3
	add_child(light)

func _batch(batch: MultiMeshInstance3D, mesh: Mesh, n: int) -> void:
	batch.multimesh = MultiMesh.new()
	batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	batch.multimesh.mesh = mesh
	batch.multimesh.instance_count = n
	batch.multimesh.custom_aabb = AABB(Vector3(-1.5,-.5,-1.5),Vector3(3.,4.,3.))
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)

func sample(t: float, mouth: Vector3, left: Vector3, right: Vector3) -> void:
	visible = t>0. and t<4.12
	if not visible: return
	var dry := smoothstep(1.1,3.08,t)
	var heat := smoothstep(0.,.55,t)*(1.-smoothstep(1.57,3.12,t))
	light.position = Vector3(-.49, .42+.43*heat, .33)
	light.light_energy = heat*(2.5+.32*sin(41.*t)+.23*cos(21.*t))
	plumes.material_override.set_shader_parameter("age",t)
	for i in 12:
		var a := TAU*i/8.
		var base := Vector3(.51*cos(a),.14,.59*sin(a)-.19)*(1.-dry*.29)
		var delay := .16*(1.+cos(a))+.048*(i%3)
		var h := .97+.23*cos(7.*i+.4)
		if i>=8:
			base = [left,right,mouth,(left+right+mouth)*.333][i-8]
			delay = .37+.058*(i-8)
			h = .83 if i<10 else .71
		var grow := smoothstep(delay,delay+.39,t)
		var height := maxf(.001,grow*h*(1.+.11*sin(t*16.+i))*(1.-.27*dry))
		var size := Vector3(.8*height,1.53*height,1.)
		var center := base+Vector3.UP*(size.y*.37)
		plumes.multimesh.set_instance_transform(i,Transform3D(Basis.from_scale(size),center))
	for i in 52:
		var seed := fposmod(i*.618034,1.)
		var f := fposmod(t/(.57+.58*seed)+i*.4142,1.)
		var a := i*2.4
		var r := (.36+.20*seed)*(.8+f)
		var origin := Vector3(r*sin(a)+.08*sin(t*8.+i),.18+f*(1.07+seed),r*cos(a))
		var k := .022*(.55+seed)*sin(f*PI)*heat
		var basis := Basis(Vector3.FORWARD,.39*sin(a+t*8.)).scaled_local(Vector3(k,3.1*k,k))
		sparks.multimesh.set_instance_transform(i,Transform3D(basis,origin))
