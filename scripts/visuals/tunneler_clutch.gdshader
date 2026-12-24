shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
varying vec4 state;
varying vec3 skin;

// One continuous membrane. Pressure bulges unevenly at three soft spots.
void vertex() {
	state = INSTANCE_CUSTOM;
	skin = VERTEX;
	float phase = state.z;
	float pressure = state.x;
	float wobble = sin(dot(skin,vec3(3.4,2.1,-1.6))+phase+pressure*2.);
	wobble += .64*sin(dot(skin,vec3(-2.3,3.6,3.1))+phase*2.-pressure*3.1);
	wobble += .38*cos(dot(skin,vec3(5.3,-1.6,4.1))+phase);
	float stretch = (.024+.034*pressure+.082*max(state.w,0.))*wobble;
	// Once on its side local +Z is the ground-facing surface.
	stretch *= 1.-state.y*smoothstep(.28,1.,skin.z);
	VERTEX.xz *= (1.-.14*skin.y)*(1.+stretch);
	VERTEX.y += stretch*.61*(1.+skin.y);
	VERTEX.xz += vec2(cos(phase),sin(phase))*pressure*(1.+skin.y)*.028;
	NORMAL = normalize(NORMAL+vec3(0.,.12,0.)+vec3(stretch,.0,-stretch)*.62);
}

void fragment() {
	vec3 p = skin;
	float v = .5+.5*p.y;
	float phase = state.z;
	float charge = state.x;
	float spent = max(0.,state.w);
	float ripple = sin(dot(p,vec3(7.,-4.,12.))+1.9*sin(8.*p.x+phase));
	float stem = sin(6.*p.x+4.*p.z+.6*sin(6.*p.y+phase)+.16*ripple);
	float veins = (1.-smoothstep(.0,.113,abs(stem)))*(1.-smoothstep(.22,.92,v));
	// The occupant is already full sized on the first split frame.
	// Expose its back and head first, leaving ragged strips low on the flanks.
	if (state.w < 0.) {
		float split = .36*p.y-.68*p.z+.15*ripple+.19*stem;
		if (split > .43+state.w*1.77) discard;
	}
	float sheen = .87+.13*cos(p.x*20.+p.y*10.+phase+ripple);
	vec3 color = mix(vec3(.37,.022,.082),vec3(.82,.195,.285),smoothstep(.17,.69,v));
	color = mix(color,vec3(.81,.25,.095),charge*.32);
	color *= (.73+.27*sheen)*(1.-.43*veins);
	ALBEDO = color*(1.-.63*spent);
	ROUGHNESS = .19+.175*spent+.092*sheen;
	EMISSION = vec3(.22,.04,.051)*(.56+.44*sheen+charge)*(1.-spent)*(.74+.41*v);
}
