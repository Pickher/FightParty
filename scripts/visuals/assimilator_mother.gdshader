shader_type spatial;
render_mode cull_disabled;

// The three visceral channels share the original phosphor texture.
// UV2.x follows the dorsal tube and UV2.y follows the basal intake.
uniform sampler2D pigment : source_color, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform sampler2D pores : hint_normal, filter_linear_mipmap;
uniform sampler2D glands : source_color, filter_linear_mipmap;
uniform bool rupture;
uniform float pressure;
uniform float current;
uniform float wave;
uniform float intake;
uniform float vent;
uniform float blink;
uniform float spent;
uniform float pocket;
uniform float guard;
uniform float brood;
uniform float seal;
varying vec3 pos;

void vertex() {
	pos = VERTEX;
}

void fragment() {
	// UV2.x < 0 marks the seven eye patches handed off to flying globes.
	if (rupture && UV2.x<-.5) discard;
	vec3 paint = texture(pigment,UV).rgb;
	vec3 packed_mr = texture(finish,UV).rgb;
	vec3 phosphor = texture(glands,UV).rgb;
	float wet = 1.-smoothstep(.03,.23,pos.y);
	float valve = max(UV2.x,UV2.y);
	float lens = smoothstep(.53,.78,pos.y)*smoothstep(.25,.48,pos.z);
	float transit = pos.z+.27*pos.y-current;
	float surge = wave*exp(-12.*transit*transit)*(1.-lens);
	float pulse = pressure+surge+vent*max(0.,UV2.x)+intake*.46*UV2.y;
	float pouch = smoothstep(.39,.69,abs(pos.x))*(1.-smoothstep(.57,.9,pos.y));
	float vein = pos.y+.19*pos.z-mix(-.27,.69,brood);
	pulse += pouch*(1.6*exp(-37.*vein*vein)+seal+2.*pocket*step(pos.x,0.));
	pulse += lens*guard*.86;
	// Compress only the brightest valves so the embryo stays readable.
	pulse /= 1.+.67*valve*pulse;
	float shutter = 1.-blink*smoothstep(.28,.85,lens);
	ALBEDO = mix(paint,paint*vec3(.34,.54,.41),.70*wet)*(.23+.77*shutter);
	ALBEDO = mix(ALBEDO,ALBEDO*vec3(.57,.39,.48)+vec3(.026,.012,.024),spent);
	// Pull the bright membrane back into a dark throat. Leave a wet rim.
	float throat = UV2.y*smoothstep(-.96,-.68,pos.z);
	float lumen = intake*smoothstep(.18,.72,throat);
	ALBEDO *= mix(vec3(1.),vec3(.21,.055,.14),lumen);
	phosphor *= 1.-.997*lumen;
	// The inner face of a spinning piece has a moist purple lining.
	if (rupture && !FRONT_FACING) {
		ALBEDO = mix(ALBEDO,vec3(.29,.047,.099),.68);
		phosphor *= .25;
	}
	ROUGHNESS = clamp(packed_mr.g-.13*wet-.11*valve-.15*phosphor.g,.22,.84);
	METALLIC = packed_mr.b;
	NORMAL_MAP = texture(pores,UV).rgb;
	EMISSION = phosphor*mix(vec3(.52,.73,.11),vec3(1.,.86-.42*guard,.27-.16*guard),lens)*pulse*shutter*(1.-spent);
}
