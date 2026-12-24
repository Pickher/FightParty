shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform float seed_phase;
uniform float spit;
uniform float burst = -1.;
uniform float wilt;
varying float mouth;
varying float height;

vec3 spin(vec3 v, vec3 axis, float a) {
	float c = cos(a);
	return v*c+cross(axis,v)*sin(a)+axis*dot(v,axis)*(1.-c);
}

void vertex() {
	mouth = smoothstep(.615,.795,VERTEX.z)*(1.-smoothstep(.081,.19,abs(VERTEX.x)));
	if (burst >= .0) {
		// Shared UV2 pivots keep each plate together through the whole arc.
		vec2 p = UV2*2.-1.;
		float r = fract(dot(p,vec2(5.27,9.39))+.167*seed_phase);
		vec2 direction = normalize(p+vec2(.08*cos(seed_phase),.063));
		vec3 axis = normalize(vec3(-direction.y,.59-r,direction.x));
		vec3 pivot = vec3(p.x,p.y>.39 ? -.276 : .0,p.y);
		float speed = 2.27+2.28*r;
		float drop = .43+pivot.y;
		float landing = (speed+sqrt(speed*speed+84.*drop))/42.;
		float t = min(max(burst-.018,.0),landing);
		float travel = t/landing;
		float sink = smoothstep(.432+.11*r,.848,burst);
		float size = (1.-.46*travel)*(1.-sink);
		float angle = travel*(1.4+r*3.8);
		VERTEX = pivot+spin(VERTEX-pivot,axis,angle)*size;
		VERTEX.xz += direction*(.42+.58*r)*(2.-travel)*travel;
		VERTEX.y += speed*t-21.*t*t-.255*sink;
		NORMAL = spin(NORMAL,axis,angle);
		TANGENT = spin(TANGENT,axis,angle);
		BINORMAL = spin(BINORMAL,axis,angle);
	}
	height = VERTEX.y+.577;
}

void fragment() {
	if (height < -.006) discard;
	vec3 color = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	if (!FRONT_FACING) color = vec3(.23,.014,.009);
	color *= max(.055,1.-.78*wilt-.48*smoothstep(.15,.52,burst));
	ALBEDO = color;
	METALLIC = .22*orm.b;
	ROUGHNESS = clamp(.62*orm.g+.24,.34,.91);
	EMISSION = .20*color+vec3(.67,1.,.095)*mouth*spit*1.45;
	EMISSION += vec3(1.,.12,.01)*smoothstep(.0,.025,burst)*(1.-smoothstep(.031,.105,burst));
	NORMAL_MAP = texture(relief,UV).rgb;
	NORMAL_MAP_DEPTH = .81;
}
