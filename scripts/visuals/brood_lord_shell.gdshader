shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform vec2 pressure = vec2(0.0);
uniform vec2 wave = vec2(-1.0);
uniform float trauma = 0.0;
uniform float fracture = -1.0;
varying vec3 tissue;
varying float scatter;

vec3 spin(vec3 p, vec3 axis, float angle) {
	float c = cos(angle);
	return p*c + cross(axis,p)*sin(angle) + axis*dot(axis,p)*(1.0-c);
}

void vertex() {
	tissue = VERTEX;
	scatter = 0.0;
	if (fracture > 0.0) {
		// All three corners of each triangle have one shared carapace pivot.
		vec3 center = COLOR.rgb * vec3(2.,1.,2.) - vec3(1.,0.,1.);
		float r = fract(dot(center,vec3(12.371,35.42,16.51)));
		scatter = r;
		float t = max(0.,fracture-0.064*r);
		float u = clamp(t/(0.39+0.26*r),0.,1.);
		vec2 ray = normalize(center.xz + vec2(.12*cos(r*37.),.13*sin(r*37.)));
		float spread = (0.32 + 0.39*r)*(1.-(1.-u)*(1.-u));
		float lift = 4.*u*(1.-u)*(.16+.36*r);
		float bounce = clamp((t-0.39-0.26*r)/.20,0.,1.);
		lift += bounce*(1.-bounce)*.25;
		vec3 axis = normalize(vec3(ray.y,.52-r,-ray.x));
		float angle = (u + .07*bounce)*(2.6+3.8*r);
		float shrink = 1.-.999*smoothstep(.48+.24*r,1.10+.19*r,t);
		vec3 shift = vec3(ray.x*spread,lift+(.14-center.y)*u,ray.y*spread);
		VERTEX = center + shift + spin(VERTEX-center,axis,angle)*shrink;
		NORMAL = spin(NORMAL,axis,angle);
		TANGENT = spin(TANGENT,axis,angle);
		BINORMAL = spin(BINORMAL,axis,angle);
	}
}

void fragment() {
	vec3 pigment = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	float side = step(0.,tissue.x);
	float pulse = mix(pressure.x,pressure.y,side);
	float crest = mix(wave.x,wave.y,side);
	float flow = 1.-smoothstep(.015,.155,abs(tissue.z-crest));
	float sac = smoothstep(.22,.59,pigment.r - pigment.g*1.48) * smoothstep(.145,.265,tissue.y);
	float dry = max(fracture,0.);
	float fade = smoothstep(.38,1.12,dry+.19*(1.-scatter));
	if (dry > .27) {
		vec3 vein = sin(tissue.yzx*53.0+sin(tissue*73.0));
		if (fade > .47+.10*dot(vein,vec3(1.1,.9,1.0))+.24*pigment.g) {
			discard;
		}
	}
	vec3 hide = mix(vec3(.89,.76,.92),vec3(1.10,1.01,.91),smoothstep(.06,.54,pigment.g));
	ALBEDO = pigment*hide*mix(vec3(1.),vec3(.35,.11,.18),smoothstep(0.,.58,dry));
	NORMAL_MAP = texture(relief,UV).rgb;
	NORMAL_MAP_DEPTH = .81;
	ROUGHNESS = clamp(orm.g*.84+.11-.14*sac,.24,.94);
	METALLIC = orm.b*.28;
	EMISSION = vec3(1.0,.176,.021) * sac * (.095+pulse*.36+flow*1.75+1.2*trauma) * (1.-smoothstep(.0,.25,dry));
	EMISSION += vec3(.28,.029,.013)*trauma*max(0.,.55-pigment.g);
}
