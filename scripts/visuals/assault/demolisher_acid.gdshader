shader_type spatial;
render_mode cull_disabled;
uniform sampler2D paint : source_color;
uniform sampler2D lamps : source_color, hint_default_black;
uniform sampler2D relief : hint_normal;
uniform sampler2D panels;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform float corrosion;
uniform float reaction;
uniform float dissolve;
varying vec3 local;
void vertex() { local = VERTEX; }
void fragment() {
	vec3 base = texture(paint,UV).rgb;
	vec3 orm = texture(panels,UV).rgb;
	float stain = texture(grain,UV*3.7).r;
	float grit = texture(grain,UV*16.8).r;
	float edge = .57*stain+.43*grit;
	if (edge+.09 < dissolve*1.2) { discard; }
	// The initial splash spreads from the collar downwards. Large patches
	// join into rivulets. The pitting stays attached to each plate's UVs.
	float falloff = clamp(1.49-local.y,-.44,1.47);
	float stream = texture(grain,vec2(local.x*.51+local.z*.43,local.y*.19)).r;
	float pore = texture(grain,UV*1.09).r;
	float noise = mix(stream,pore,smoothstep(.26,.77,corrosion));
	float front = .42+.22*falloff+.32*(noise-.5)+.19*(edge-.5)-.844*corrosion;
	float bitten = smoothstep(.0,.12,corrosion)*(1.-smoothstep(-.07,.10,front));
	float rim = 1.-smoothstep(.01,.121,abs(front));
	float salt = smoothstep(.40,.76,grit);
	float wet = smoothstep(.08,.21,corrosion)*reaction;
	vec3 oxide = mix(vec3(.054,.072,.057),vec3(.171,.242,.078),salt);
	ALBEDO = mix(base,oxide*(.65+.45*pore)+base*(.15+.20*pore),bitten);
	NORMAL_MAP = texture(relief,UV).rgb;
	ROUGHNESS = mix(orm.g,.78-.40*salt,bitten);
	METALLIC = mix(orm.b,.22,bitten);
	EMISSION = texture(lamps,UV).rgb*(1.-smoothstep(.23,.54,corrosion))
		+vec3(.37,.97,.046)*(rim*wet*.65+bitten*salt*(.035+.133*reaction));
}
