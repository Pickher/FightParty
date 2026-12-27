shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec2 scar;
uniform vec2 contact;
uniform bool roof;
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
	vec2 path = roof ? vec2(.74,1.02) : vec2(.66,.8);
	vec2 d = p-contact;
	float u = clamp(dot(d,path)/dot(path,path),0.,smoothstep(.0,.66,tank_age));
	float streak = (1.-smoothstep(.16,.54,length(d-path*u)))*step(.0,tank_age);
	float a = spread((d-path*.4)*vec2(.46,.59),tank_age,n);
	float b = spread((p-scar+vec2(1.,.22))*vec2(.30,.35),hull_age,n);
	float density = max(max(a,b),streak*step(0.,tank_age));
	ALBEDO = vec3(.023,.018,.021);
	ALPHA = density*(.38+.55*n);
}
