shader_type spatial;
render_mode unshaded, cull_back, depth_prepass_alpha;
uniform sampler2D paint : source_color, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);

void fragment() {
	vec3 paint_colour = texture(paint, UV).rgb * tint.rgb;
	float pattern = clamp(dot(paint_colour, vec3(0.24, 0.62, 0.14)), 0.0, 1.0);
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 1.55);
	// Keep the source armour seams and crystal markings visible through the blue body.
	vec3 interior = mix(vec3(0.045, 0.17, 0.49), vec3(0.19, 0.68, 0.94), sqrt(pattern));
	ALBEDO = mix(interior, vec3(0.63, 0.95, 1.0), rim);
	ALPHA = 0.35 + 0.26 * sqrt(pattern) + 0.33 * rim;
}
