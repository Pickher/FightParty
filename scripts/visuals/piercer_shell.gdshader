shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform float charge;
uniform float buried;
uniform float decay;
uniform float injury;
varying vec3 tissue;

void vertex() {
	// VERTEX is the posed mesh in its own ground-relative frame. This clip
	// also works when the 3D pass is composited over a flat battlefield.
	tissue = VERTEX;
}

void fragment() {
	if (tissue.y < -0.003) discard;
	vec3 color = texture(paint, UV).rgb;
	vec3 orm = texture(finish, UV).rgb;
	float flesh = smoothstep(0.03,0.17,color.r - color.g*2.18) * (1.-smoothstep(.04,.14,color.g));
	float ash = smoothstep(-.05,.16,tissue.y);
	float rim = 1.-smoothstep(0.,.085,tissue.y);
	float highlight = smoothstep(.21,.55,color.g) * (1.-flesh);
	color = mix(color*vec3(1.06,1.02,1.12),color*vec3(.84,.69,.67),flesh);
	color += highlight*vec3(.14,.115,.079);
	color = mix(color,vec3(.125,.054,.027),buried*.65*rim);
	color *= mix(.22,1.,ash);
	vec3 pulse = vec3(1.,.164,.02)*charge*(.039+.49*flesh+.08*highlight);
	color = mix(color,vec3(.21,.036,.021)+color*.6,injury*.48);
	ALBEDO = color * (1.-.86*decay);
	EMISSION = (.095*color + pulse + injury*flesh*vec3(.68,.07,.012)) * (1.-decay);
	ROUGHNESS = clamp(orm.g*.68 + .175 + .27*decay - flesh*.12,.24,.91);
	METALLIC = orm.b*.27;
	SPECULAR = .43;
	NORMAL_MAP = texture(relief,UV).rgb;
	NORMAL_MAP_DEPTH = .91;
}
