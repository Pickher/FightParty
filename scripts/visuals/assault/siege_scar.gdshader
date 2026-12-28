shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform float age;
void fragment() {
	vec2 p = (UV-.5)*2.;
	float d = length(p);
	float n = texture(turbulence,UV*.78).r;
	float grit = texture(turbulence,UV*3.02).r;
	float r = d+.31*(n-.49)+.10*(grit-.5);
	float spread = .18+.74*smoothstep(.0,.195,age);
	float spokes = texture(turbulence,p/(d+.001)*.18+UV*.13).r;
	float core = 1.-smoothstep(.20,.75,r/spread);
	float scorch = (1.-smoothstep(.32,.99,d/spread))*smoothstep(.5,.69,spokes);
	float cinders = smoothstep(.6,.78,grit)*smoothstep(.17,.43,r)*(1.-smoothstep(.41,.62,r));
	cinders *= smoothstep(.0,.115,age);
	float heat = 1.-smoothstep(.105,1.18,age);
	ALBEDO = mix(vec3(.026,.014,.008),vec3(.135,.083,.051),smoothstep(.12,.62,r)*n);
	ALBEDO += cinders*vec3(1.85,.41,.034)*heat;
	ALPHA = min(1.,core*.97+scorch*.88+cinders*heat)*(1.-smoothstep(1.,1.54,age));
}
