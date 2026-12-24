shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
varying vec4 state;
varying vec3 skin;
varying float panel;

void vertex() {
	state = INSTANCE_CUSTOM;
	panel = UV2.x;
	float phi = (UV.x*2.-1.)*UV2.y;
	float v = UV.y;
	float r = length(VERTEX.xz);
	float height = VERTEX.y;
	float curl = state.x;
	float a = panel+phi;
	float fold = sin(11.*v+a) + .51*sin(29.*v+3.*a+state.z);
	float angle = a+.09*fold*sin(3.14159*v);
	float rib = sin(3.14159*UV.x);
	r *= (.91+.105*sqrt(max(.0,rib)))*(1.-.16*height);
	r *= 1.+.21*state.w*fold;
	skin = vec3(cos(angle)*r,height,sin(angle)*r);
	vec2 local = vec2(r*cos(phi),height);
	vec2 n = vec2(local.x,height);
	float roll = curl*(1.37+.77*v+.23*cos(panel+state.z))*smoothstep(.21,.59,v);
	mat2 bend = mat2(vec2(cos(roll),-sin(roll)),vec2(sin(roll),cos(roll)));
	vec2 base = vec2(.68,-.64);
	local = base + bend*(local-base);
	n = bend*n;
	local.y = max(-.96,local.y);
	vec2 radial = vec2(cos(angle-phi),sin(angle-phi));
	vec2 tangent = vec2(-radial.y,radial.x);
	VERTEX.xz = radial*local.x + tangent*r*sin(phi);
	VERTEX.y = local.y;
	NORMAL.xz = radial*n.x + tangent*r*sin(phi);
	NORMAL.y = n.y;
	NORMAL = normalize(NORMAL);
}

void fragment() {
	float v = UV.y;
	float edge = min(UV.x,1.-UV.x);
	vec3 p = skin;
	float phase = state.z+panel;
	float stem = UV.x-.49-.112*sin(13.*v+phase)-.065*sin(25.*v+phase);
	float amniotic = sin(p.z*17.-p.y*15.+2.6*cos(p.x*9.-p.z*10.));
	float veins = 1.-smoothstep(.012,.058,abs(stem));
	// Tapered side branches of the membrane's capillary network.
	float s = v*4.+.25*sin(phase);
	float bud = fract(s);
	float bend = stem-sign(sin(3.14*floor(s)))*bud*.56-.04*sin(11.*bud);
	float fork = (1.-smoothstep(.003,.043,abs(bend)))*(1.-bud*bud);
	float vessels = max(veins,fork)*(1.-smoothstep(.22,.8,v));
	float line = 1.-smoothstep(.008,.06,edge);
	float open = state.x;
	float charge = state.y;
	float spent = state.w;
	float sheen = (.84+.16*cos(p.x*20.+p.y*10.+phase+amniotic))*(.92+.08*amniotic);
	vec3 heated = vec3(.82,.195,.285);
	vec3 c = mix(vec3(.37,.022,.082),heated,smoothstep(.17,.69,v));
	c *= (.73+.27*sheen)*(1.-.48*vessels-.24*line);
	float spark = line*smoothstep(.16,.62,v)*charge;
	float glow = .56+.44*sheen+.48*charge;
	float life = (1.-spent)*(1.-open*.58);
	if (!FRONT_FACING) {
		c = mix(vec3(.44,.043,.067),vec3(.95,.23,.088),v*v);
		c *= .77+.25*sheen-.43*vessels;
	}
	ALBEDO = c*(.37+.63*life);
	ROUGHNESS = .19+.175*spent+.092*sheen;
	EMISSION = vec3(.22,.04,.051)*glow*life*(.74+.41*v)+vec3(1.5,.65,.21)*spark;
}
