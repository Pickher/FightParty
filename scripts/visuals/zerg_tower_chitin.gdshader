shader_type spatial;

// Same packed channels as the living shell. Clip only the part of a new
// ivory hook still inside the throat. Its mesh, size and UVs stay intact.
uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform sampler2D light_map : source_color, filter_linear_mipmap;
uniform vec4 mouth = vec4(0.0, 0.0, 0.0, 1.0);
uniform float decay = 0.0;
uniform float pressure = 0.0;
varying float depth;
varying vec3 tissue;

void vertex() {
	depth = dot(VERTEX, mouth.xyz) + mouth.w;
	tissue = VERTEX;
}

void fragment() {
	if (depth < 0.0) {
		discard;
	}
	vec3 pigment = texture(paint, UV).rgb * COLOR.rgb;
	float wet = 1.0 - smoothstep(0.025, 0.155, depth);
	float edge = 0.0;
	if (decay > 0.0) {
		vec3 wave = sin(tissue * 24.0 + sin(tissue.zxy * 47.0));
		float flecks = dot(wave, vec3(0.14, 0.19, 0.11));
		float threshold = 0.32 + flecks + 0.42 * pigment.g + 0.14 * sin(tissue.y*8.0);
		float left = threshold - mix(-0.29, 1.37, decay);
		if (left < 0.0) {
			discard;
		}
		edge = 1.0 - smoothstep(0.0, 0.11, left);
	}
	ALBEDO = pigment * mix(vec3(1.0), vec3(0.71, 0.38, 0.31), wet) * (1.0 - decay * 0.83);
	NORMAL_MAP = texture(relief, UV).rgb;
	NORMAL_MAP_DEPTH = 0.68;
	ROUGHNESS = mix(texture(finish, UV).g, 0.19, wet);
	EMISSION = texture(light_map, UV).rgb * (1.0 - decay) + vec3(0.22, 0.48, 0.045) * edge;
	EMISSION += pressure * vec3(0.51, 0.92, 0.025) * pigment.g;
}
