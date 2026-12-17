shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform float pressure;
uniform float age = -1.;
uniform float phase;
varying float bladder;

vec3 spin(vec3 v, vec3 axis, float angle) {
	float c = cos(angle);
	return v*c+sin(angle)*cross(axis,v)+axis*dot(v,axis)*(1.-c);
}

void vertex() {
	// One shared UV2 pivot for each hoof, jaw or segment of chitin.
	vec2 p = 2.*UV2-1.;
	bladder = smoothstep(.235,.6,-VERTEX.z)*(1.-smoothstep(.4,.52,abs(p.x)));
	if (age >= 0.) {
		float r = fract(dot(p,vec2(14.7,22.35))+.35*phase);
		vec3 pivot = vec3(p.x,.514-.36*abs(p.x),p.y);
		vec2 direction = normalize(p+vec2(.142*sin(32.*r),.21+.1*cos(7.*r)));
		float t = max(.0,age-.012-.018*r);
		float speed = 2.2 + 3.26*r;
		float flight = (speed+sqrt(speed*speed+54.*(pivot.y-.091)))/27.;
		float u = min(t,flight);
		float hop = clamp((t-flight)/.136,0.,1.);
		float height = pivot.y+speed*u-13.5*u*u+.29*hop*(1.-hop);
		float flight_xz = (1.04+1.12*fract(9.711*r))*(1.-exp(-6.5*u))+.147*hop;
		vec3 axis = normalize(vec3(direction.y,1.-2.*r,-direction.x));
		float angle = (u+.037*hop)*(7.+13.*r);
		float size = (1.-.495*smoothstep(.005,.16,t))*(1.-smoothstep(.38+.24*r,.84+.22*r,t));
		VERTEX = pivot + spin(VERTEX-pivot,axis,angle)*size;
		VERTEX.xz += direction*flight_xz;
		NORMAL = spin(NORMAL,axis,angle);
		TANGENT = spin(TANGENT,axis,angle);
		BINORMAL = spin(BINORMAL,axis,angle);
	}
	VERTEX.y = max(.0,VERTEX.y);
}

void fragment() {
	vec3 color = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	float acid = bladder*smoothstep(.045,.43,color.g);
	float split = smoothstep(.016,.108,age);
	color = mix(color,color*vec3(.77,1.32,.52),acid);
	if (!FRONT_FACING) color = vec3(.182,.075,.013);
	float loaded = pressure*(1.-smoothstep(.02,.187,age));
	vec3 glow = vec3(.49,1.,.022)*(acid*(.21+1.18*loaded)+.046*loaded);
	glow += vec3(.53,1.,.06)*split*(1.-smoothstep(.073,.188,age));
	ALBEDO = color*(1.-.31*split);
	EMISSION = .115*color+glow;
	ROUGHNESS = clamp(.66*orm.g+.154-.15*acid,.23,.91);
	METALLIC = orm.b*.26;
	NORMAL_MAP = texture(relief,UV).rgb;
	NORMAL_MAP_DEPTH = .87;
}
