shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec2 scar;
uniform float hull_age;
uniform float tank_age;
varying vec2 p;
void vertex() { p = VERTEX.xz; }
float spread(vec2 d, float t, float n) {
	float r = .02+smoothstep(.0,.36,t);
	return (1.-smoothstep(.24,1.04,length(d)/r+.36*(n-.52)))*step(0.,t);
}
void fragment() {
	float n = texture(grain,p*.097).r;
	float track = clamp((p.y-3.)/1.71,0.,1.);
	float drift = .45+1.30*track;
	float tread = abs(abs(p.x-drift)-1.03);
	float streak = (1.-smoothstep(.06,.35,tread))*smoothstep(2.3,3.4,p.y)
		*(1.-smoothstep(3.+1.71*smoothstep(0.,.63,tank_age),4.+1.71*smoothstep(0.,.63,tank_age),p.y));
	float a = spread((p-vec2(1.3,4.44))*vec2(.42,.55),tank_age,n);
	float b = spread((p-scar+vec2(1.,.22))*vec2(.30,.35),hull_age,n);
	float density = max(max(a,b),streak*step(0.,tank_age));
	ALBEDO = vec3(.023,.018,.021);
	ALPHA = density*(.38+.55*n);
}
