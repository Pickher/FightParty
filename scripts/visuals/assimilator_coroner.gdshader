shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D pores : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform sampler2D spots : source_color, filter_linear_mipmap;
uniform float charge;
uniform float still;

void fragment() {
	vec3 base = texture(paint, UV).rgb;
	vec3 mr = texture(finish, UV).rgb;
	float wing = smoothstep(.06, .87, UV2.x);
	float edge = pow(1.-abs(dot(normalize(NORMAL), VIEW)),2.);
	float rim = smoothstep(.70,.97,UV2.y);
	float vein = 1.-smoothstep(.18,.69,base.g);
	vec3 shell = mix(base,base*vec3(.36,.26,.50),still);
	vec3 film = mix(base*vec3(1.03,1.08,1.13),vec3(.29,.64,.51),edge*.48);
	ALBEDO = mix(shell,film,wing);
	ROUGHNESS = mix(clamp(mr.g,.18,.91),.31,wing);
	METALLIC = mr.b*(1.-wing);
	NORMAL_MAP = texture(pores,UV).rgb;
	NORMAL_MAP_DEPTH = 1.-.57*wing;
	EMISSION = texture(spots,UV).rgb*vec3(.8,.99,.29)*charge*(1.-still);
	EMISSION += wing*(edge+.33*rim)*vec3(.12,.21,.16);
	ALPHA = mix(1.,clamp(.23+vein*.47+edge*.32+.18*rim,.28,.94),wing);
}
