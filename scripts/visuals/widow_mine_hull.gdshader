shader_type spatial;
render_mode cull_disabled,diffuse_burley;
uniform sampler2D paint : source_color,filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform sampler2D relief : hint_normal,filter_linear_mipmap;
uniform float soil;
uniform float buried;
uniform float age = -1.;
uniform float seed;
uniform float ignition;
varying float clearance;
varying float flash;

vec3 spin(vec3 v, vec3 axis, float a) {
	return v*cos(a) + sin(a)*cross(axis,v) + axis*dot(axis,v)*(1.-cos(a));
}

void vertex() {
	flash = 0.;
	if (age >= 0.) {
		vec2 p = UV2*2.-1.;
		float rand = fract(dot(p,vec2(17.28,12.57))+seed);
		float t = max(0.,age-.018-.061*rand);
		vec3 pivot = vec3(p.x, length(p)>.62 ? -.35 : .19, p.y);
		vec3 axis = normalize(vec3(-p.y,rand-.45,p.x));
		float dur = .48+.22*rand;
		float u = min(t/dur,1.);
		float angle = u * (3.2+rand*4.);
		// A buried charge breaks the exposed cover and collapses in place.
		// A mobile one blows all four leg assemblies off the chassis.
		vec3 delta = spin(VERTEX-pivot,axis,angle);
		float fade = 1.-smoothstep(.45+.1*rand,.83+.14*rand,t);
		float scale = mix(1.,.57,smoothstep(.0,.23,t))*fade;
		VERTEX = pivot+delta*scale;
		VERTEX.xz += normalize(p)*(1.-exp(-5.*t))*(.62+.68*rand)*(1.-.77*buried);
		float bounce = sin(u*3.14159)*(.46+.71*rand)*(1.-.42*buried);
		VERTEX.y += (soil-pivot.y+.16*scale)*u*u+bounce;
		NORMAL = spin(NORMAL,axis,angle);
		TANGENT = spin(TANGENT,axis,angle);
		BINORMAL = spin(BINORMAL,axis,angle);
		flash = smoothstep(.0,.025,age)*(1.-smoothstep(.01,.12,t));
	}
	clearance = VERTEX.y-soil;
}

void fragment() {
	if (clearance < 0.) discard;
	vec3 base = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	float burnt = smoothstep(.075,.39,age);
	float ao = mix(1.,smoothstep(.0,.105,clearance),buried*.65);
	ALBEDO = base*ao*(1.-burnt*.78);
	METALLIC = .23+.53*orm.b;
	ROUGHNESS = .28+.49*orm.g;
	NORMAL_MAP = texture(relief,UV).rgb;
	EMISSION = (.045+ignition*.64)*base*(1.-burnt)
			+ flash*vec3(1.,.45,.072);
}
