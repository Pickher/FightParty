shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform bool aircraft;

varying vec2 energy;
varying float muzzle;

void vertex() {
	// Each instance carries stride phase, moving weight, shot strength and weapon.
	float pulse = INSTANCE_CUSTOM.z;
	float acid = pulse * INSTANCE_CUSTOM.w;
	muzzle = 0.;
	energy = vec2(0.);
	if (aircraft) {
		energy.x = .42 + .36 * INSTANCE_CUSTOM.y + pulse;
		muzzle = (1. - smoothstep(.05, .13, abs(VERTEX.x))) * smoothstep(.49, .60, VERTEX.z) * pulse;
	} else {
		vec3 p = VERTEX;
		// Separate the two supporting legs from the forward gun and the long claw.
		float phase = 6.2831853 * INSTANCE_CUSTOM.x;
		float gait = INSTANCE_CUSTOM.y;
		float leg = (1. - smoothstep(-.82, -.30, p.y)) * (1. - smoothstep(.06, .25, p.z));
		float stride = sign(p.x) * sin(phase);
		VERTEX.z += .165 * leg * gait * stride;
		VERTEX.y += gait * (.083 * leg * max(0., sign(p.x) * cos(phase)) + .029 * (1.-leg) * abs(stride));
		// The forward weapon recoils on ground fire. Dorsal spines flare on AA fire.
		float gun = smoothstep(.12, .38, p.z) * (1.-smoothstep(-.34, -.06, p.y)) * (1.-smoothstep(.01, .23, p.x));
		float spine = smoothstep(.24, .78, p.y);
		VERTEX.z -= .085 * gun * (pulse - acid);
		VERTEX.y += .095 * spine * acid;
		energy.y = spine * acid;
		muzzle = gun * (1. - smoothstep(.06, .14, distance(p, vec3(-.15, -.46, .58)))) * (pulse - acid);
	}
}

void fragment() {
	vec3 c = texture(paint, UV).rgb;
	vec3 orm = texture(finish, UV).rgb;
	// Keep bright shell panels legible under the shared directional light.
	ALBEDO = aircraft ? c * vec3(.80,.65,.48) : c;
	NORMAL_MAP = texture(relief, UV).rgb;
	METALLIC = orm.b;
	ROUGHNESS = clamp(orm.g, .32, .94);
	float lens = smoothstep(.05, .30, c.b - c.r);
	EMISSION = (aircraft ? .08 : .19)*c + vec3(.04,.58,1.) * energy.x * lens
			+ vec3(.43,1.,.08) * energy.y
			+ (aircraft ? vec3(.30,1.,2.) : vec3(2.,.72,.08)) * muzzle;
}
