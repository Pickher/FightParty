shader_type spatial;
render_mode cull_disabled;
uniform sampler2D paint : source_color;
uniform sampler2D lamps : source_color, hint_default_black;
uniform sampler2D relief : hint_normal;
uniform sampler2D panels;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform float burn : hint_range(0.,1.);
uniform float heat : hint_range(0.,1.);

void fragment() {
	vec3 original = texture(paint,UV).rgb;
	vec3 pbr = texture(panels,UV).rgb;
	// Anchor the charring front in UV space so the ash stays on the
	// armour and gloves as the person rolls and comes to rest.
	float n = texture(grain,UV*3.7).r;
	float grain2 = texture(grain,UV*16.8).r;
	float front = .68*n+.32*grain2+.13-1.25*burn;
	float mask = 1.-smoothstep(-.075,.069,front);
	float glow = (1.-smoothstep(.0,.054,abs(front)))*smoothstep(.035,.23,burn);
	float cinders = mask*smoothstep(.71,.925,grain2);
	vec3 charcoal = (.27+grain2)*vec3(.119,.107,.1)+original*.079;
	ALBEDO = mix(original,charcoal,mask);
	NORMAL_MAP = texture(relief,UV).rgb;
	ROUGHNESS = mix(pbr.g,.947,mask);
	METALLIC = mix(pbr.b,.047,mask);
	EMISSION = texture(lamps,UV).rgb*(1.-mask)
		+vec3(1.,.155,.012)*(glow*.83+cinders*.69)*heat+vec3(.13,.18,.23)*mask*pow(1.-abs(dot(NORMAL,VIEW)),3.);
}
