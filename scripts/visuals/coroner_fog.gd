extends Node3D
## An independent, stationary patch of mist. The parent places the node at
## the ranged impact on the ground. All motion is sampled from age in seconds.
const VAPOUR = preload("res://scripts/visuals/coroner_fog.gdshader")
const MOTES := 72

static var _noise: ImageTexture3D
var _mist := ShaderMaterial.new()
var _motes := MultiMesh.new()

func setup() -> void:
	# Use the same tile for all clouds. Build synchronously so a paused
	# first frame and a seek back to it have identical turbulence.
	if not _noise:
		var field := FastNoiseLite.new()
		field.seed = 317
		field.frequency = .084
		field.fractal_octaves = 4
		var slices := field.get_seamless_image_3d(48,48,48,false,.23)
		_noise = ImageTexture3D.new()
		_noise.create(Image.FORMAT_L8,48,48,48,false,slices)
	var box := MeshInstance3D.new()
	var bounds := BoxMesh.new()
	bounds.size = Vector3(2.4,2.6,2.4)
	box.mesh = bounds
	box.position.y = 1.3
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mist.shader = VAPOUR
	_mist.set_shader_parameter("field",_noise)
	box.material_override = _mist
	add_child(box)

	var drop := SphereMesh.new()
	drop.radius = 1.
	drop.height = 2.
	drop.radial_segments = 6
	drop.rings = 3
	var liquid := StandardMaterial3D.new()
	liquid.albedo_color = Color("acf44a")
	liquid.emission_enabled = true
	liquid.emission = Color(.38,.52,.024)
	liquid.roughness = .17
	drop.material = liquid
	_motes.transform_format = MultiMesh.TRANSFORM_3D
	_motes.mesh = drop
	_motes.instance_count = MOTES
	_motes.custom_aabb = AABB(Vector3(-1.2,0.,-1.2),bounds.size)
	var drops := MultiMeshInstance3D.new()
	drops.multimesh = _motes
	drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(drops)

func sample(age: float, radius: float, duration: float) -> void:
	visible = age>=0. and age<duration and radius>0.
	if not visible: return
	scale = Vector3.ONE*radius
	var fade := 1.-smoothstep(duration-.73,duration,age)
	_mist.set_shader_parameter("age",age)
	_mist.set_shader_parameter("fade",fade)
	# Droplets initially travel away from the paired sacs. Fine suspended
	# spray then circulates in the updraft rather than following the caster.
	for i in MOTES:
		var side := 1. if i%2 else -1.
		var a := fposmod(i*.618034,1.)
		var b := fposmod(i*.414214,1.)
		var c := fposmod(i*.236068,1.)
		var v := Vector3.ZERO
		var size := 0.
		if i<32:
			var u := clampf((age-.08*b)/(.41+.28*a),0.,1.)
			v = Vector3(side*(.25+(.38+.4*b)*u),1.32+u*(1.4*c-.26-1.36*u),.12+(1.2*a-.6)*u)
			size = (.009+.014*c)*smoothstep(0.,.09,u)*(1.-smoothstep(.4,1.,u))
		else:
			var u := fposmod(age*(.49+.32*b)+c,1.)
			var theta := TAU*a+age*(.3+.48*c)
			v = Vector3(cos(theta),0.,sin(theta))*(.58+.36*b+.07*sin(age*3.+theta))
			v.y = .64+1.33*u+.24*sin(theta*3.)
			size = (.005+.008*b)*sin(PI*u)*fade*smoothstep(.14,.63,age)
		var shape := Vector3(1.,1.58,1.)*maxf(size,.00001)
		_motes.set_instance_transform(i,Transform3D(Basis.from_scale(shape),v))
