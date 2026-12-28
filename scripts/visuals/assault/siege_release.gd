extends "res://scripts/visuals/assault/air_drop.gd"
## Use the same hatch plane for the procedurally built wheels and pivots
## as for the textured operator skins.
const Rig := preload("res://scripts/visuals/assault/siege.gd")

func configure() -> void:
	setup(Rig,1.62)
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
uniform vec4 hatch;
uniform vec4 tint: source_color;
varying float exposed;
void vertex() { exposed = dot(hatch, MODEL_MATRIX*vec4(VERTEX,1.)); }
void fragment() {
	if (exposed < 0.) discard;
	ALBEDO = COLOR.rgb * tint.rgb * mix(.23,1.,smoothstep(0.,.48,exposed));
	ROUGHNESS = .61;
	METALLIC = .26;
}"""
	var parts: Array[Node] = actor.gun.find_children("*","MeshInstance3D",true,false)
	parts.append_array(actor.gear.find_children("*","MeshInstance3D",true,false))
	parts.append_array(actor.frame.find_children("*","MeshInstance3D",true,false))
	for part in parts:
		var material := part.get_active_material(0) as StandardMaterial3D
		if not material: continue
		var steel := ShaderMaterial.new()
		steel.shader = shader
		steel.set_shader_parameter("tint",material.albedo_color)
		part.material_override = steel
		_paint.append(steel)


func sample(t: float, height: float, velocity: Vector3, heading := 0., show_hatch := true) -> void:
	super.sample(t,height,velocity,heading,show_hatch)
	if visible: actor.frame.lamps.visible = not show_hatch or offset.position.y+1.51<height
