shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform float charge;
uniform vec3 outlet;
uniform float depth;
uniform float age = -1.;
uniform float phase;
uniform float floor_y;
varying float above;
varying float mouth;
varying float split;

vec3 spin(vec3 v, vec3 axis, float angle) {
	float c = cos(angle);
	return v*c+sin(angle)*cross(axis,v)+axis*dot(v,axis)*(1.-c);
}

void vertex() {
	vec2 p = UV2*2.-1.;
	mouth = 1.-smoothstep(.047,.247,distance(VERTEX,outlet));
	split = 0.;
	if (age >= 0.) {
		// Quills shear away before the armoured core. Keep a single pivot
		// for every corner on each original section of the carapace.
		float r = fract(dot(p,vec2(9.23,17.82))+.39*phase);
		bool blade = abs(p.x) > .365 && p.y > .108 && p.y < .455;
		bool limb = abs(p.x) > .386 && !blade;
		float joint = blade ? .45 : (limb ? -.32 : -.09);
		vec3 pivot = vec3(p.x,joint,p.y);
		vec2 direction = normalize(p+vec2(.116*sin(19.*r),.2*cos(6.1*r)));
		float t = max(.0,age-.028-.04*r);
		split = smoothstep(.0,.19,t);
		float speed = (blade ? 4.3 : (limb ? 1.7 : .42)) + 1.76*r;
		float flight = (speed+sqrt(speed*speed+52.*(joint-floor_y-.107)))/26.;
		float u = min(t,flight);
		float hop = clamp((t-flight)/.177,0.,1.);
		float height = joint+speed*u-13.*u*u+.34*hop*(1.-hop);
		float radius = (limb || blade) ? .85+.68*fract(24.5*r) : .19+.38*r;
		float travel = radius*(1.-exp(-6.8*u))+.082*hop;
		vec3 axis = normalize(vec3(direction.y,1.-2.*r,-direction.x));
		float turn = (u+.062*hop)*(6.+9.5*r);
		float fade = smoothstep(.61+.22*r,1.12+.17*r,t);
		float size = (1.-.33*split)*(1.-fade);
		VERTEX = pivot + spin(VERTEX-pivot,axis,turn)*size;
		VERTEX.xz += direction*travel;
		VERTEX.y += height-joint;
		NORMAL = spin(NORMAL,axis,turn);
		TANGENT = spin(TANGENT,axis,turn);
		BINORMAL = spin(BINORMAL,axis,turn);
	}
	above = VERTEX.y-floor_y;
	if (depth <= .0) VERTEX.y = max(floor_y+.003,VERTEX.y);
}

void fragment() {
	if (depth > .0 && above < .0) discard;
	vec3 color = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	if (!FRONT_FACING) color = vec3(.184,.012,.044);
	float mud = smoothstep(.01,.13,depth)*(1.-smoothstep(.0,.177,above));
	ALBEDO = mix(color*(1.-.34*split),vec3(.114,.066,.038),mud*.89);
	EMISSION = .136*color + vec3(.37,.99,.061)*mouth*charge;
	EMISSION += vec3(.58,.056,.021)*smoothstep(.01,.032,age)*(1.-smoothstep(.034,.101,age));
	ROUGHNESS = clamp(.68*orm.g+.15,.25,.89);
	METALLIC = orm.b*.30;
	NORMAL_MAP = texture(relief,UV).rgb;
	NORMAL_MAP_DEPTH = .90;
}
