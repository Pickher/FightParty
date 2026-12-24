shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

varying float glow;

// 每片壳沿自己的底边旋转。进度来自模拟时钟，暂停时动作和辉光一起停止。
void vertex() {
	float t = INSTANCE_CUSTOM.x;
	float hatch = smoothstep(.73, 1., t);
	glow = 0.;
	if (UV.y > .5) {
		vec2 radial = vec2(cos(TAU * UV.x), sin(TAU * UV.x));
		float a = hatch * 1.22;
		mat2 open_shell = mat2(vec2(cos(a), -sin(a)), vec2(sin(a), cos(a)));
		vec2 hinge = vec2(.30, -.40);
		vec2 arm = vec2(dot(radial, VERTEX.xz), VERTEX.y) - hinge;
		vec2 delta = open_shell * arm - arm;
		VERTEX.xz += radial * delta.x;
		VERTEX.y += delta.y;
		vec2 n = vec2(dot(radial, NORMAL.xz), NORMAL.y);
		vec2 bent = open_shell * n;
		NORMAL.xz += radial * (bent.x - n.x);
		NORMAL.y = bent.y;
	} else {
		VERTEX *= 1. + .04 * sin(3. * TAU * t) - .86 * smoothstep(.84, 1., t);
		glow = .20 + .12 * sin(3. * TAU * t) + .75 * hatch;
	}
	// 落地时短暂压扁，最后让破开的外壳退到新单位脚下。
	float squash = .17 * (1. - smoothstep(.0, .085, abs(t - .24)));
	VERTEX.y *= 1. - squash;
	VERTEX.xz *= 1. + .42 * squash;
	VERTEX *= 1. - .54 * smoothstep(.91, 1., t);
}

void fragment() {
	vec3 dye = OUTPUT_IS_SRGB ? pow(COLOR.rgb, vec3(.66)) : COLOR.rgb;
	ALBEDO = dye;
	ROUGHNESS = glow > 0. ? .40 : .51;
	SPECULAR = .32;
	EMISSION = dye * (.10 + glow * vec3(.86, .62, .18));
}
