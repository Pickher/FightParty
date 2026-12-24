shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform float age = -1.;
uniform float phase;
uniform float floor_y;
uniform float pulse;
uniform float buried;
uniform float drained;
uniform vec2 charge;
uniform vec2 opening;
varying vec3 local;

vec3 spin(vec3 v, vec3 axis, float angle) {
	float c = cos(angle);
	return v*c+sin(angle)*cross(axis,v)+axis*dot(v,axis)*(1.-c);
}

void vertex() {
	if (age > .055) {
		// The forelimbs fold outwards. Pressure under the dome splits it
		// along four seams baked into UV2. Its heavy plates settle in place.
		vec2 p = UV2*2.-1.;
		bool claw = p.y > .35;
		bool core = abs(p.x) < .1;
		float seed = fract(dot(p,vec2(3.743,5.164))+.079*phase);
		vec3 pivot = vec3(p.x,(claw || core) ? -.25 : .23,p.y);
		vec2 outward = core ? vec2(0.,.13) : vec2(sign(p.x),p.y < -.33 ? -.56 : .31);
		vec3 axis = normalize(vec3(-outward.y,.35-seed*.7,outward.x));
		float t = max(.0,age-.055-.04*seed);
		float drop = (core ? .193 : (claw ? .184 : .548))*(1.-.85*buried);
		float speed = (claw || core) ? .263 : 1.1+seed*.56;
		float flight = (speed+sqrt(speed*speed+42.*drop))/21.;
		float u = min(t,flight);
		float bounce = max(.0,min(t-flight,.095));
		float fall = speed*u-10.5*u*u+bounce*(.9975-10.5*bounce);
		float spread = 1.-exp(-10.*u);
		float angle = -(core ? .13 : (claw ? .75 : .77+seed*.27))*spread;
		float sink = smoothstep(.78+.2*seed,1.48,age);
		float size = (1.-.16*spread)*(1.-.57*sink);
		VERTEX = pivot + spin(VERTEX-pivot,axis,angle)*size;
		VERTEX.xz += outward*(claw ? .194 : .358)*spread;
		VERTEX.y += fall-.50*sink;
		NORMAL = spin(NORMAL,axis,angle);
		TANGENT = spin(TANGENT,axis,angle);
		BINORMAL = spin(BINORMAL,axis,angle);
	}
	local = VERTEX;
}

void fragment() {
	if ((age > .0 || buried > .0) && local.y < floor_y) discard;
	vec3 c = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	float sac = smoothstep(.11,.26,local.y)*smoothstep(.3,.68,c.r-.56*c.g);
	vec2 vent = vec2(1.-smoothstep(.13,.205,distance(local.xz,vec2(-.235,-.554))),
			1.-smoothstep(.13,.205,distance(local.xz,vec2(.324,-.430))));
	float pressure = dot(vent,charge);
	float emptied = max(drained,dot(vent,opening));
	float live = 1.-smoothstep(.067,.17,age);
	float flash = smoothstep(.0,.074,age)*(1.-smoothstep(.084,.167,age));
	float darken = 1.-.44*smoothstep(.09,.56,age);
	if (!FRONT_FACING) c = vec3(.162,.008,.019);
	c = mix(c,vec3(.26,.006,.016),sac*(1.-live*.74+emptied*.74));
	float border = (1.-smoothstep(.0,.14,local.y-floor_y))*smoothstep(.0,.49,buried);
	c *= 1.-.64*border;
	ALBEDO = c*darken;
	ROUGHNESS = mix(clamp(.62*orm.g+.24,.31,.89),.31,sac*live);
	METALLIC = orm.b*.19;
	EMISSION = .2*c*darken+sac*live*(1.-emptied)*(
			vec3(.23,.021,.013)*(.89+pulse*.32)+vec3(.95,.338,.038)*pressure);
	EMISSION += vec3(.31,.02,.007)*flash*(.37+2.*sac);
	NORMAL_MAP = texture(relief,UV).rgb;
	NORMAL_MAP_DEPTH = .85;
}
