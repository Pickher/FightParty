shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://scripts/visuals/interceptor_pose.gdshaderinc"

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : hint_default_white, filter_linear_mipmap;
uniform bool aircraft;
varying vec2 light_mask;
varying float life_end;
varying vec3 rest;

void vertex() {
	rest = VERTEX;
	float flash;
	float energy;
	float death = 0.;
	float pulse = INSTANCE_CUSTOM.z;
	if (aircraft) {
		// Sign distinguishes deployment from destruction. The low bit selects a cannon.
		float stage = floor(INSTANCE_CUSTOM.w * .5);
		float mode = INSTANCE_CUSTOM.w - stage * 2.;
		float born = 1. - clamp(stage/48., 0., 1.);
		death = clamp(-stage/48., 0., 1.);
		interceptor_pose(VERTEX,NORMAL,INSTANCE_CUSTOM.x,INSTANCE_CUSTOM.y,pulse,
				mode*2.-1.,born,death,flash,energy);
	} else {
		float acid = pulse * INSTANCE_CUSTOM.w;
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
		energy = spine * acid;
		flash = gun * (1. - smoothstep(.06, .14, distance(p, vec3(-.15, -.46, .58)))) * (pulse - acid);
	}
	light_mask = vec2(flash,energy);
	life_end = death;
}

void fragment() {
	vec3 c = texture(paint, UV).rgb;
	vec3 orm = texture(finish, UV).rgb;
	float burn = smoothstep(.08,.7,life_end);
	float rim = .0;
	if (life_end > .0) {
		vec3 cell = floor(rest * 7.);
		float phase = fract(sin(dot(cell, vec3(31.52,7.71,5.36)))*431.41);
		float crack = .52+.42*phase+.053*rest.y-life_end;
		if (crack < .0) discard;
		rim = 1.-smoothstep(.0,.09,crack);
	}
	ALBEDO = (aircraft ? c * vec3(.67,.58,.45) : c)*(1.-.83*burn);
	NORMAL_MAP = texture(relief, UV).rgb;
	METALLIC = orm.b;
	ROUGHNESS = clamp(orm.g, .32, .94);
	float lens = smoothstep(.05, .30, c.b - c.r);
	vec3 emit = (aircraft ? .08 : .19)*c;
	if (aircraft) {
		emit += vec3(.05,.65,1.)*(.46*lens+light_mask.y);
		emit += vec3(.62,1.75,2.9)*light_mask.x;
	} else {
		emit += vec3(.43,1.,.08)*light_mask.y;
		emit += vec3(2.,.72,.08)*light_mask.x;
	}
	EMISSION = emit*(1.-burn) + vec3(.37,.84,1.)*rim;
}
