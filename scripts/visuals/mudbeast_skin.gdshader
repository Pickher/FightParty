shader_type spatial;
render_mode cull_back;

uniform sampler2D pigment : source_color, filter_linear_mipmap;
uniform sampler2D pores : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform float pressure;
uniform float drain;

void fragment() {
	vec3 color = texture(pigment, UV).rgb;
	vec3 mr = texture(finish, UV).rgb;
	// Only the yellow-green inclusions respond to pressure. Keep the purple
	// nodules, veins and their normal map visible even at full inflation.
	float sac = smoothstep(.02, .22, min(color.r, color.g) - color.b);
	ALBEDO = mix(color, color * vec3(.59,.62,.49), drain);
	ROUGHNESS = mix(mr.g * .84, .77, drain);
	SPECULAR = .5 * (1.0 - smoothstep(.1, .92, drain));
	METALLIC = mr.b;
	NORMAL_MAP = texture(pores, UV).rgb;
	NORMAL_MAP_DEPTH = 1.0 - .77 * drain;
	EMISSION = vec3(.59, .88, .093) * sac * pressure * (1.0-drain);
}
