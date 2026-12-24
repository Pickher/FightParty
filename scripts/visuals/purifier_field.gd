extends MeshInstance3D
## Continuous cloak field marker on the ground. The ship itself stays opaque.
static var _disc: PlaneMesh

func setup(radius: float) -> void:
	if not _disc:
		_disc = PlaneMesh.new()
		_disc.size = Vector2(2.,2.)
		var shader := Shader.new()
		shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
uniform float phase;
uniform bool transparent_stage;
void fragment() {
	vec2 p = (UV - 0.5) * 2.;
	float r = length(p);
	float a = atan(p.y,p.x);
	float edge = 1. - smoothstep(.982,1.,r);
	float bands = .5 + .5*cos(6.28318*(r*2.2 - phase*.47));
	float petals = .5 + .5*cos(12.*a - r*5. + phase*.78);
	float pulse = pow(bands, 9.);
	float veil = (.034 + .024*petals + .067*pulse) * smoothstep(.13,.56,r);
	float mask = smoothstep(-.75,-.45,cos(a*12.+phase*.38));
	float border = exp(-abs(r-.986)*240.) * (.12+.5*mask);
	float arc = pow(.5+.5*cos(6.*a-phase*.77),5.);
	float wave = exp(-abs(r-.942)*125.)*arc;
	float glint = pow(.5+.5*cos(36.*a+phase*.52),32.);
	ALBEDO = mix(vec3(.035,.32,1.),vec3(.23,.86,1.),.32*petals+.6*arc);
	ALPHA = edge*(veil+.108*exp(-abs(r-.978)*25.)+border+wave*.34+glint*exp(-abs(r-.964)*62.)*.48);
	// The shared unit SubViewport composites the alpha a second time.
	if (transparent_stage) {
		ALPHA = pow(ALPHA,.333);
	}
}"""
		_disc.material = ShaderMaterial.new()
		_disc.material.shader = shader
		_disc.material.render_priority = -5
	mesh = _disc
	scale = Vector3.ONE*radius
	material_override = _disc.material.duplicate()
	material_override.set_shader_parameter("transparent_stage",is_inside_tree() and get_viewport().transparent_bg)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func sample(time: float) -> void:
	material_override.set_shader_parameter("phase", time)
