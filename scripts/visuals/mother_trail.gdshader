shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// Preview coordinates: 0.55 model units per grid cell.
const float RADIUS = 2.3*.55;
const float HOLD = 15.;
uniform vec2 path;
uniform float age;
uniform float reach;
uniform float seconds_per_unit;
uniform float wake;
uniform float ripple;
uniform float origin;
varying vec2 ground;
varying float lip;
varying float pulse;

float grain(vec2 p) {
	vec3 a = fract(p.xyx*vec3(.1031,.1030,.0973));
	a += dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}

float field(vec2 p, float freq) {
	p *= freq;
	vec2 q = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(grain(q),grain(q+vec2(1.,0.)),f.x),
			mix(grain(q+vec2(0.,1.)),grain(q+vec2(1.)),f.x),f.y);
}

void vertex() {
	ground = vec2(VERTEX.x, VERTEX.z*path.x+path.y);
	vec2 local = ground-vec2(0.,reach);
	float d = length(local);
	float cushion = smoothstep(.69,.91,d);
	// A pair of diverging ridges follows the planted flanks.
	float aft = local.y*(path.y<0. ? 1. : -1.);
	float side = abs(local.x)-.86-.12*aft;
	float ridge = exp(-side*side*81.)*smoothstep(-.56,.09,aft)*(1.-smoothstep(.35,1.36,aft));
	lip = wake*.048*ridge;
	lip += .013*field(ground,4.)+.006*field(ground,12.);
	pulse = 0.;
	if (ripple>=0. && ripple<.88) {
		float r = length(ground-vec2(0.,origin))-.74-ripple*1.26;
		float swell = exp(-abs(r)*10.)*smoothstep(0.,.10,ripple)*(1.-smoothstep(.21,.88,ripple));
		lip += .068*swell;
		pulse = cos(r*34.)*swell;
	}
	lip *= cushion;
	VERTEX.y += lip;
}

void fragment() {
	// Warp the lookup before testing the radius. The moving and stationary
	// banks then have the same irregular silhouette, pinned to the floor.
	float a = field(ground,3.4);
	float b = field(ground+vec2(.10*a),8.3);
	float c = field(ground+vec2(.042*b,.032*a),20.);
	float z = clamp(ground.y,min(0.,reach),max(0.,reach));
	float radial = length(ground-vec2(0.,z));
	vec2 warp = vec2(.195*(a-.5)+.089*(b-.5),.183*(b-.5)+.096*(a-.5));
	vec2 point = ground+smoothstep(.05,.68,radial)*warp;

	// Project onto the heading, including when crawling backwards. Chord
	// endpoints are first/last contact with this point during the pass.
	float along = point.y*(path.y<0. ? -1. : 1.);
	float now = abs(reach);
	float chord = sqrt(max(0.,RADIUS*RADIUS-point.x*point.x));
	float entry = max(0.,along-chord)*seconds_per_unit;
	float last = clamp(along+chord,0.,now);
	float left = last<now ? max(0.,age-last*seconds_per_unit) : 0.;
	vec2 offset = vec2(point.x,along-last);
	float d = length(offset);
	// sludge_trail.gd: 0.4 / 0.8 / 1.2 s for the rear, flanks and front.
	float delay = .8+.4*offset.y/max(.0001,d);
	float front = max(.097,RADIUS*(age-left-entry)/delay)-d;
	float swept = length(vec2(point.x,along-clamp(along,0.,now)));
	float margin = min(front,RADIUS-swept);
	if (margin<-.06 || left>=HOLD) { discard; }

	float edge = margin+.045*(c-.5);
	float rim = exp(-abs(edge-.027)*36.);
	float strand = 1.-smoothstep(.02,.096,abs(.63*b+.37*c-.50+.07*pulse));
	float swirl = .5+.5*sin(12.*radial+2.8*a-3.5*age);
	vec3 sludge = mix(vec3(.144,.087,.16),vec3(.119,.291,.218),.54*a+.46*b);
	sludge = mix(sludge,vec3(.28,.39,.18),strand*(.15+.18*swirl));
	sludge += vec3(.34,.46,.17)*rim*(.18+.48*strand);
	sludge += vec3(.28,.38,.17)*max(0.,.30*pulse+lip*1.7);
	float h = .034*a+.024*b+.011*c+.010*rim+.013*pulse+.012*swirl+.66*lip;
	vec2 slope = vec2(dFdx(h),dFdy(h))/max(vec2(.0001),fwidth(ground));
	float shine = smoothstep(.19,.64,dot(slope,vec2(.41,.76)));
	sludge += vec3(.39,.49,.55)*shine*(.35+.51*swirl);
	float shadows = 1.-smoothstep(.66,1.05,length(ground-vec2(0.,reach)));
	ALBEDO = sludge*(1.-.61*shadows);
	ALPHA = smoothstep(-.022,.016,edge)*(1.-smoothstep(HOLD-.45,HOLD,left));
}
