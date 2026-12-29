shader_type spatial;
render_mode cull_disabled;

uniform sampler2D pigment : source_color, filter_linear_mipmap;
uniform sampler2D pores : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform sampler2D reservoirs : source_color, filter_linear_mipmap;
uniform float pulse;
uniform float feed;
uniform float charge;
uniform float expired;
uniform float scorch;
uniform float embers;
varying vec3 pos;
void vertex() {
	pos = VERTEX;
}

void fragment() {
	vec3 paint = texture(pigment, UV).rgb;
	vec3 mr = texture(finish, UV).rgb;
	vec3 tanks = texture(reservoirs, UV).rgb;
	float flow = step(.055, UV2.x) * (1.0 - smoothstep(.04,.31,abs(UV2.x-feed)));
	vec3 lime = vec3(.37,.92,.055);
	float palate = UV2.y * charge;
	vec3 gel = mix(paint, lime, .49*palate);
	ALBEDO = mix(gel, vec3(dot(paint,vec3(.28,.55,.17))) * .64, .76*expired);
	ROUGHNESS = mix(mr.g, .8, expired);
	METALLIC = mr.b;
	NORMAL_MAP = texture(pores, UV).rgb;
	EMISSION = (tanks * vec3(.28,.69,.13) * pulse + lime*(flow*.88+palate*.31)) * (1.-expired);
	if (scorch > 0.) {
		// Heat creeps from the belly over the shell. Existing fine relief
		// and pigment break up the glowing edge and remain visible as ash.
		float grain = dot(paint,vec3(.46,.32,.22));
		float ridge = .5+.5*sin(23.*pos.z+5.*sin(7.*pos.x)+pos.y*16.);
		float d = 1.49*scorch - .52*pos.y - .14*ridge - .19*grain;
		float burnt = smoothstep(-.17,.17,d);
		float ember = exp(-abs(d)*10.)*(1.-smoothstep(.68,.95,scorch));
		float soot = .025+.035*ridge+.16*grain;
		float cracks = smoothstep(.94,.995,ridge)*smoothstep(.2,.65,grain);
		vec3 coal = vec3(.9,.82,.77)*soot + vec3(.17)*cracks;
		ALBEDO = mix(ALBEDO,coal,burnt);
		ember += cracks*embers;
		METALLIC *= 1.-burnt;
		ROUGHNESS = mix(ROUGHNESS,.93,burnt);
		EMISSION = mix(EMISSION,vec3(0.),burnt)+vec3(1.,.21,.017)*ember;
	}
}
