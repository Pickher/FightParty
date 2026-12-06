shader_type spatial;
render_mode cull_disabled;

uniform sampler2D paint : source_color, hint_default_white;
uniform sampler2D glow : source_color, hint_default_black;
uniform vec4 tint : source_color = vec4(1.0);
uniform sampler2D finish : hint_default_white;
uniform float floor_height = 0.0;
uniform float body_height = 1.0;
uniform float cutoff = -0.1;
varying float height;

void vertex() {
	height = ((MODEL_MATRIX * vec4(VERTEX, 1.0)).y - floor_height) / body_height;
}

void fragment() {
	vec3 colour = texture(paint, UV).rgb * tint.rgb;
	float grain = sin(UV.x * 89.0 + sin(UV.y * 43.0)) * cos(UV.y * 71.0);
	float edge = height + grain * 0.024 - cutoff;
	if (edge < 0.0) {
		discard;
	}
	float rim = 1.0 - smoothstep(0.0, 0.085, edge);
	ALBEDO = mix(colour, vec3(0.29, 0.76, 1.0), rim);
	vec3 surface = texture(finish, UV).rgb;
	METALLIC = surface.b;
	ROUGHNESS = surface.g;
	EMISSION = texture(glow, UV).rgb + rim * mix(vec3(0.05, 0.36, 0.94), vec3(0.65, 0.95, 1.0), rim) * 2.4;
}
