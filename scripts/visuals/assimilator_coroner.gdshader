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
	// The lining darkens toward the throat. A wet, pale ring rolls
	// around the edge of the bell, distinct from the hard yellow claws.
	if (UV2.x < 0.) {
		float zone = UV2.y;
		float lip = smoothstep(.46,.55,zone)*(1.-smoothstep(.61,.69,zone));
		float folds = clamp(-UV2.x-.5,0.,1.);
		float ribs = smoothstep(.25,.39,zone)*(1.-smoothstep(.79,.91,zone));
		float lining = smoothstep(.66,.96,zone);
		vec3 tissue = base*vec3(.58,.78,.82)+vec3(.006,.003,.005);
		tissue = mix(tissue,vec3(.43,.18,.066),lip*.79);
		tissue *= mix(1.,.66+.52*folds,ribs)*(1.-.92*lining);
		tissue *= 1.-.31*exp(-pow(abs(zone-.315)*52.,2.));
		ALBEDO = mix(ALBEDO,tissue*(1.-.65*still),smoothstep(0.,.045,zone));
		SPECULAR = .39;
		METALLIC = 0.;
		ROUGHNESS = .42-.124*lip;
		NORMAL_MAP_DEPTH = .34;
		float seam = 1.-smoothstep(.0,.046,abs(zone-.535));
		EMISSION = (lip*vec3(.053,.026,.003)+seam*vec3(.21,.14,.013))*charge*(1.-still);
	}
	ALPHA = mix(1.,clamp(.23+vein*.47+edge*.32+.18*rim,.28,.94),wing);
}
