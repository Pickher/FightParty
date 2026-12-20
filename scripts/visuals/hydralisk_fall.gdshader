shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform sampler2D shell : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform float age;
varying vec3 surface;

void vertex() {
	surface = VERTEX;
	// Let the forward blades and the hood come to rest on the same plane.
	float settle = smoothstep(.15,.435,age);
	float sink = smoothstep(.72,1.47,age);
	VERTEX.y = mix(VERTEX.y,max(.003,VERTEX.y),settle);
	VERTEX.y *= 1. - .25*settle - .72*sink;
}

void fragment() {
	vec3 skin = texture(shell,UV).rgb;
	float fall = smoothstep(.10,.49,age);
	float drain = smoothstep(.47,.95,age);
	float erosion = smoothstep(.80,1.46,age);
	float veins = .5+.5*sin(surface.z*20.+4.*sin(surface.x*19.)+6.*sin(17.*surface.y));
	float tone = dot(skin,vec3(.26,.6,.14));
	float edge = .6*tone + .22*veins + .18*texture(relief,UV).r;
	edge += .14*clamp(surface.z+.15,0.,1.);
	if (edge < 1.3*erosion) discard;
	float open = drain*(1.-smoothstep(.0,.11,edge-1.3*erosion));
	ALBEDO = mix(skin,vec3(.20,.039,.088)*.63+tone*vec3(.38,.225,.24),fall*.47+drain*.53);
	EMISSION = vec3(.59,.031,.103)*(open*.84+.64*smoothstep(.0,.025,age)*(1.-smoothstep(.027,.10,age)));
	NORMAL_MAP = texture(relief,UV).rgb;
	ROUGHNESS = .48+.35*drain;
}
