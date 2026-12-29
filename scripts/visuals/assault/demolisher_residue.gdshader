shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform float spread;
uniform float agitation;
uniform float age;
uniform float opacity;

void fragment() {
	vec2 p = 2.*UV-1.;
	float a = atan(p.y,p.x);
	float n = texture(grain, UV*.82).r;
	float band = texture(grain, UV*3.5+vec2(.07,-.05)*age).r;
	// An irregular wet edge with a few separated patches along the rim.
	float d = length(p)-(.69+.056*sin(5.*a+.4)+.044*sin(a*9.)+.31*(n-.5))*spread;
	float froth = 1.-smoothstep(.0,.033,abs(d+.038));
	float liquid = smoothstep(-.013,.014,-d);
	float bubbles = smoothstep(.68,.81,band)*agitation;
	vec3 deep = mix(vec3(.036,.103,.028),vec3(.207,.412,.018),.5*n+.46*band);
	ALBEDO = deep+vec3(.31,.59,.042)*(froth*(.79+.41*agitation)+bubbles);
	ALPHA = opacity*liquid*(.74+.14*froth);
}
