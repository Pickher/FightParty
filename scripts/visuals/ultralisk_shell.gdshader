shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform float age = -1.;
uniform float phase;
uniform float floor_y;
uniform float slash;
varying float edge;
varying float above;

vec3 spin(vec3 v, vec3 axis, float angle) {
	float c = cos(angle);
	return v*c+sin(angle)*cross(axis,v)+axis*dot(v,axis)*(1.-c);
}

void vertex() {
	vec2 p = UV2*2.-1.;
	bool blade = p.y > .3;
	edge = blade ? smoothstep(.39,.80,VERTEX.z) : .0;
	if (age >= 0.) {
		// UV2 is flat across each of the six pieces. The flanks give way
		// first, then the crown falls into the gap between them.
		bool rear = p.y < -.45;
		bool side = abs(p.x) > .21;
		float r = fract(dot(p,vec2(4.17,7.36))+.116*phase);
		vec3 pivot = vec3(p.x,blade ? -.18 : (side ? -.16 : (rear ? -.11 : .12)),p.y);
		vec2 outward = side ? vec2(sign(p.x),blade ? .38 : -.12) : vec2(.06,rear ? -1. : 1.);
		vec3 axis = normalize(vec3(-outward.y,.2-.4*r,outward.x));
		float t = max(.0,age-.038-.036*r-(side ? .0 : .049));
		float drop = blade ? .272 : (side ? .224 : (rear ? .341 : .455));
		float speed = side ? .98 : .45;
		float flight = (speed+sqrt(speed*speed+48.*drop))/24.;
		float u = min(t,flight);
		float fall = speed*u-12.*u*u;
		float strike = smoothstep(flight,flight+.062,t);
		float spread = 1.-exp(-11.*u);
		float turn = (blade ? .69 : (side ? .88 : .34))*spread + .065*strike;
		float gap = (side ? (blade ? .265 : .34) : (rear ? .196 : .147))*spread;
		float sink = smoothstep(.87+.12*r,1.52,age);
		float size = (1.-.18*spread)*(1.-.32*sink);
		VERTEX = pivot + spin(VERTEX-pivot,axis,turn)*size;
		VERTEX.xz += outward*gap;
		VERTEX.y += fall-.023*strike-.69*sink;
		NORMAL = spin(NORMAL,axis,turn);
		TANGENT = spin(TANGENT,axis,turn);
		BINORMAL = spin(BINORMAL,axis,turn);
	}
	above = VERTEX.y-floor_y;
}

void fragment() {
	if (age > .0 && above < .0) discard;
	vec3 color = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	if (!FRONT_FACING) color = vec3(.187,.017,.014);
	float darken = 1.-.43*smoothstep(.1,.74,age);
	ALBEDO = color*darken;
	ROUGHNESS = clamp(.65*orm.g+.21,.28,.92);
	METALLIC = orm.b*.27;
	EMISSION = .17*color*darken+vec3(.86,.42,.075)*slash*edge;
	EMISSION += vec3(.69,.067,.018)*smoothstep(.0,.042,age)*(1.-smoothstep(.047,.126,age));
	NORMAL_MAP = texture(relief,UV).rgb;
	NORMAL_MAP_DEPTH = .87;
}
