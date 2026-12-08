shader_type spatial;
render_mode depth_prepass_alpha;

uniform sampler2D paint : source_color, hint_default_white;
uniform sampler2D glow : source_color, hint_default_black;
uniform sampler2D finish : hint_default_white;
uniform float floor_y = 0.0;
uniform float body_height = 1.0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying float height;

void vertex() {
	height = ((MODEL_MATRIX * vec4(VERTEX, 1.0)).y - floor_y) / body_height;
}

void fragment() {
	vec3 coat = texture(paint, UV).rgb;
	vec3 lamps = texture(glow, UV).rgb;
	vec3 surface = texture(finish, UV).rgb;
	float contour = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.1);
	float distortion = 0.016 * sin(UV.y * 73.0 + 3.0 * sin(UV.x * 39.0));
	float line = height + distortion - mix(-0.15, 1.25, phase);
	float hidden = 1.0 - smoothstep(-0.07, 0.07, line);
	float band = 1.0 - smoothstep(0.005, 0.064, abs(line));
	float optic = smoothstep(0.20, 0.72, max(lamps.b, lamps.g));
	vec3 silhouette = vec3(0.045, 0.15, 0.23) + coat * 0.18;
	ALBEDO = mix(coat, silhouette, hidden);
	ROUGHNESS = mix(surface.g, 0.26, hidden);
	METALLIC = mix(surface.b, 0.32, hidden);
	EMISSION = lamps * (1.0 - hidden * 0.40) +
		vec3(0.045, 0.29, 0.50) * hidden * contour + vec3(0.18, 0.72, 1.0) * band;
	ALPHA = mix(1.0, 0.26 + 0.37 * contour + 0.23 * optic, hidden);
}
