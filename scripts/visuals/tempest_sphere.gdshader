shader_type spatial;
render_mode unshaded, cull_back;

uniform sampler2D sphere_paint : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float erosion : hint_range(0.0, 1.0) = 0.0;
uniform float pulse = 0.0;
varying vec3 shell;

void vertex() {
	shell = normalize(VERTEX);
}

float spark_cell(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f*f*(3.0-2.0*f);
	vec4 n = dot(i, vec3(1.0, 31.0, 113.0)) + vec4(0.0, 31.0, 113.0, 144.0);
	vec4 a = mix(fract(sin(n)*4375.58), fract(sin(n+1.0)*4375.58), f.x);
	return mix(mix(a.x,a.y,f.y),mix(a.z,a.w,f.y),f.z);
}

void fragment() {
	float grain = spark_cell(shell*8.2)*0.67 + spark_cell(shell*21.0)*0.33;
	float cut = erosion*1.26 - 0.11;
	if (grain < cut) discard;
	vec3 paint = texture(sphere_paint, UV).rgb;
	float veins = max(paint.g, paint.b);
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL),normalize(VIEW)), 0.0,1.0),2.6);
	vec3 radiance = paint*vec3(0.47,0.93,1.14) + vec3(0.015,0.12,0.28)*(0.32+veins);
	radiance += vec3(0.03,0.40,0.85)*fresnel + vec3(0.04,0.19,0.32)*veins*pulse;
	float burn = smoothstep(0.0,0.1,erosion) * (1.0 - smoothstep(0.0,0.105,grain-cut));
	ALBEDO = mix(radiance,vec3(0.57,1.12,1.50), burn);
}
