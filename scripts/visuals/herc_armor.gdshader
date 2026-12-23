shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform float age = -1.;
uniform float seed;
varying float flash;

vec3 spin(vec3 v, vec3 axis, float a) {
	return v*cos(a)+sin(a)*cross(axis,v)+axis*dot(axis,v)*(1.-cos(a));
}

void vertex() {
	flash = 0.;
	if (age >= 0.) {
		vec2 p = UV2*2.-1.;
		float r = fract(dot(p, vec2(13.77,19.92))+.65*seed);
		float lag = .043+.055*(p.y+.57)+.036*r;
		float t = max(0.,age-lag);
		vec3 pivot = vec3(p.x,p.y<-.47?.335:-.15,p.y);
		vec3 axis = normalize(vec3(1.3*r-.6,.8*cos(r*14.),.42));
		float fly = min(t,.37+.11*r);
		float a = fly * (4.+8.*r);
		float shrink = (1.-smoothstep(.46+.13*r,.82+.12*r,t))*(1.-.27*smoothstep(0.,.19,t));
		VERTEX = pivot+spin(VERTEX-pivot,axis,a)*shrink;
		vec2 dir = normalize(p+vec2(.18*cos(31.*r),.22*sin(23.*r)));
		VERTEX.xz += dir*(.39+.84*r)*(1.-exp(-5.8*fly));
		VERTEX.y += (.1+2.97*r)*fly-12.1*fly*fly;
		VERTEX.y = max(VERTEX.y,-.91);
		NORMAL = spin(NORMAL,axis,a);
		TANGENT = spin(TANGENT,axis,a);
		BINORMAL = spin(BINORMAL,axis,a);
		flash = smoothstep(0.,.042,age)*(1.-smoothstep(.02,.16,t));
	}
}
void fragment() {
	vec3 base = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	float burnt = smoothstep(.14,.43,age);
	if (!FRONT_FACING) base *= vec3(.2,.27,.36);
	ALBEDO = base*(.96-.81*burnt);
	EMISSION = base*.07+flash*vec3(1.,.35,.044);
	METALLIC = .22+.53*orm.b;
	ROUGHNESS = .22+.56*orm.g;
	NORMAL_MAP = texture(relief,UV).rgb;
}
