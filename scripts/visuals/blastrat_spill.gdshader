shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform float age = -1.;

// A radial front throws out fingers of liquid on impact. Fine bubbles
// collapse later, leaving the burst location visible under the droplets.
void fragment() {
	vec2 p = (UV-.5)*5.;
	float d = length(p);
	if (age<0.) {
		ALBEDO = vec3(.004,.008,.015);
		ALPHA = .88*exp(-d*d*3.2);
	} else {
		float a = atan(p.y,p.x+.00001);
		float ragged = sin(9.*a+.7)+.53*sin(14.*a-1.6)+.39*sin(32.*a+1.);
		float r = d*(1.+.11*ragged);
		float extent = .12+1.54*(1.-exp(-6.7*age));
		float rim = smoothstep(extent-.17,extent,r);
		float wave = 1.-smoothstep(0.,.083,abs(r-extent*.83));
		float bubbles = sin(17.*p.y+2.7*age)+cos(19.*p.x+sin(p.y*6.));
		float foam = smoothstep(1.60,1.96,bubbles+.32*sin(9.*age+4.*r));
		float shock = exp(-16.*abs(d-.3-4.*age))*(1.-smoothstep(.17,.48,age));
		vec3 fluid = mix(vec3(.10,.161,.007),vec3(.59,.74,.04),.17+.6*rim+.33*wave+.7*foam);
		float sheen = .19*sin(17.*d+1.3*sin(9.*p.x)+sin(8.*p.y)-age*19.)+.06*bubbles;
		ALBEDO = fluid*(1.+sheen)+vec3(.84,.98,.23)*shock;
		ALPHA = max(shock,(1.-smoothstep(extent-.024,extent,r))*.89)*(1.-smoothstep(.72,1.14,age));
	}
}
