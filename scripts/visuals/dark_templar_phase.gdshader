shader_type spatial;
render_mode depth_prepass_alpha;

uniform sampler2D paint : source_color, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform float cloak = 0.0;
uniform float arrival = 1.0;
uniform float floor_y;
uniform float height;
varying float h;

void vertex() {
	h = ((MODEL_MATRIX * vec4(VERTEX, 1.0)).y - floor_y) / max(height, 0.0001);
}

void fragment() {
	vec3 dye = texture(paint, UV).rgb * tint.rgb;
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
	float mint = smoothstep(0.1, 0.55, dye.g - dye.b * 0.84);
	float grain = 0.027 * sin(77.0 * UV.x + 2.2 * sin(UV.y * 45.0));
	float front = 1.25 * arrival - 0.12 - h - grain;
	float seam = 1.0 - smoothstep(0.005, 0.11, abs(front));
	float lift = smoothstep(-0.09, 0.04, front);
	ALBEDO = mix(dye, dye * vec3(0.55, 0.78, 0.94) + vec3(0.012, 0.024, 0.06), cloak);
	EMISSION = vec3(0.07, 0.26, 0.42) * rim * cloak + dye * mint * 0.60
		+ vec3(0.18, 0.88, 0.95) * (seam * 1.85 + (1.0 - arrival) * rim);
	ROUGHNESS = 0.48;
	METALLIC = 0.18;
	ALPHA = lift * mix(1.0, min(1.0, 0.53 + 0.41 * rim + 0.28 * mint), cloak);
}
