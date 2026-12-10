shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform float charge : hint_range(0.0,1.0) = 1.0;
uniform float flow = 0.0;
uniform bool exhaust = false;

void fragment() {
	float u = UV.x;
	float transverse = max(0.0, 1.0 - abs(UV.y*2.0-1.0));
	float core = pow(transverse, 3.6);
	float intensity;
	if (exhaust) {
		float taper = 1.0-smoothstep(0.03,1.0,u);
		intensity = taper*(0.88+0.12*sin(u*13.0-flow));
	} else {
		float packets = pow(0.5+0.5*cos(6.283185*(2.1*u-flow)),3.5);
		intensity = (0.20+0.80*packets)*smoothstep(0.0,0.08,u)*(1.0-smoothstep(0.91,1.0,u));
	}
	ALBEDO = mix(vec3(0.08,0.23,0.95), vec3(0.46,0.96,1.25), core);
	ALPHA = transverse * charge * intensity;
}
