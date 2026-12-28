shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;

// World-locked pigment and an advancing wet front. No TIME input, so the
// position of every eddy is identical when the showcase is scrubbed backwards.
uniform float radius;
uniform float flow;
uniform float opacity;
uniform float sink;
uniform float shadow_width;
uniform float shadow_length;
uniform float decay;
varying vec2 ground;

float hash(vec2 p) {
	vec3 v = fract(p.xyx*vec3(.1031,.11369,.13787));
	v += dot(v, v.yzx+19.19);
	return fract((v.x+v.y)*v.z);
}

float field(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f *= f*(3.0-2.0*f);
	return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),
			mix(hash(i+vec2(0.,1.)),hash(i+1.),f.x),f.y);
}

void vertex() {
	ground = VERTEX.xz;
}

void fragment() {
	float d = length(ground / vec2(shadow_width,shadow_length));
	float shadow = .86 * (1.-smoothstep(.57,1.2,d));
	vec3 base = vec3(.008,.011,.023);
	float alpha = shadow;
	if (opacity > .001) {
		vec2 p = ground;
		float a = field(p*3.45);
		float b = field(p*7.2+vec2(a,.27));
		float c = field(p*17.+vec2(b,a));
		float dist = length(ground);
		float edge = dist + .49*(a-.5)+.17*(b-.5)+.06*(c-.5);
		float u = radius-edge;
		float wet = smoothstep(-.015,.015,u)*opacity;
		float crest = exp(-pow(abs(u-.055)*16.,2.));
		float veins = 1.-smoothstep(.012,.084,abs(.66*b+.34*c-.49));
		float swirl = .5+.5*sin(11.*dist-6.*flow+2.9*a);
		vec3 dark = mix(vec3(.14,.085,.165),vec3(.119,.294,.218),a*.58+b*.42);
		vec3 film = mix(dark,vec3(.28,.43,.20),veins*(.16+.19*swirl));
		film += vec3(.38,.48,.18)*crest*(.22+.54*veins);
		// Moving ridge and reflections from a shallow film with a lobed edge.
		float h = .034*a+.024*b+.008*c+.018*crest+.018*swirl;
		vec2 slope = vec2(dFdx(h), dFdy(h))/max(vec2(.0001),fwidth(p));
		float sheen = smoothstep(.12,.63,dot(slope,vec2(.35,.84)));
		film += vec3(.37,.48,.51) * sheen * (.28+.61*swirl);
		film *= (1.-.57*shadow*(1.-sink))*(1.-.21*decay);
		base = mix(base,film,wet);
		alpha = max(alpha,wet);
	}
	ALBEDO = base;
	ALPHA = alpha;
}
