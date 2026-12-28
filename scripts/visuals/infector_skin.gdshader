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
}
