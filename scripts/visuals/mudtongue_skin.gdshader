shader_type spatial;
render_mode cull_disabled;

uniform sampler2D pigment : source_color, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform sampler2D pores : hint_normal, filter_linear_mipmap;
uniform sampler2D glands : source_color, filter_linear_mipmap;
uniform float glow;
uniform float depth;
uniform float dry;
uniform float heat;
uniform float wet;
uniform float dead;
varying vec3 pos;

void vertex() {
	pos = VERTEX + vec3(0.,depth,0.);
}

void fragment() {
	vec3 paint = texture(pigment, UV).rgb;
	vec3 mr = texture(finish, UV).rgb;
	vec3 spots = texture(glands, UV).rgb;
	float horn = UV2.x;
	float band = .5+.5*cos(pos.z*26.+sin(29.*pos.x)+7.*pos.y);
	float dipped = wet*(1.-smoothstep(.014,.11,pos.y+.024*band));
	float soot = smoothstep(.02,.94,dry*1.48-.22*pos.y-.21*band);
	vec3 ivory = mix(paint,paint*vec3(1.32,1.24,1.02),horn*UV2.y);
	vec3 skin = mix(ivory,vec3(.064,.111,.075)+.31*ivory,.71*dipped);
	vec3 husk = vec3(.09,.07,.056)*(.47+.59*band)+.22*paint;
	ALBEDO = mix(skin,husk,max(soot,.63*dead));
	ROUGHNESS = mix(clamp(mr.g-.23*dipped-.086*horn,.18,.8),.83,soot);
	METALLIC = mr.b;
	NORMAL_MAP = texture(pores,UV).rgb;
	EMISSION = spots*vec3(.94,.84,.15)*glow*(1.-soot);
	EMISSION += vec3(.83,.14,.018)*heat*smoothstep(.87,1.,band)*(.41+soot);
}
