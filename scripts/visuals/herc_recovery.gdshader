shader_type spatial;
render_mode cull_disabled, blend_add, unshaded, depth_draw_never, shadows_disabled;
uniform float age;
uniform float seed;
varying float life;
varying float tint;

void vertex() {
	vec3 n = normalize(NORMAL);
	float q = UV.y*37.61 + seed;
	float r = fract(sin(q)*1245.57);
	float start = .045+.047*r;
	float t = clamp((age-start)/(.30+.18*fract(25.3*r)),0.,1.);
	float travel = 1.-pow(1.-t,3.);
	vec3 axis = normalize(cross(n,vec3(.41,.56,.19)));
	vec3 p = VERTEX - n;
	float a = (r-.5)*9.*travel;
	vec3 tile = p*cos(a)+cross(axis,p)*sin(a)+axis*dot(axis,p)*(1.-cos(a));
	tile *= (1.-smoothstep(.0,.74,t)*.65)*(1.-smoothstep(.43,1.,t));
	vec3 center = n*(.95+(.35+.65*r)*travel)+axis*.15*travel;
	center.y = max(-.63,center.y+.24*travel-.86*t*t);
	VERTEX = center+tile;
	life = smoothstep(0.,.035,age)*(1.-smoothstep(.26,1.,t));
	tint = r;
}
void fragment() {
	float rim = smoothstep(.88,.993,UV.x);
	float facing = abs(dot(VIEW,NORMAL));
	vec3 blue = mix(vec3(.009,.23,1.),vec3(.022,.68,1.),tint);
	ALBEDO = blue*(.59+.41*rim)+vec3(.51,.91,1.)*rim;
	ALPHA = life*(.16+.34*(1.-facing)+.67*rim);
}
