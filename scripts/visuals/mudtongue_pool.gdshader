shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform float travel;
uniform bool moving;
uniform bool exposed;
uniform float flow;
uniform float ripple;
uniform float crest;
uniform float dry;
uniform float dead;
varying vec2 ground;
varying vec2 local;
varying float lip;

float hash(vec2 p) {
	vec3 v = fract(p.xyx*vec3(.1031,.11369,.13787));
	v += dot(v,v.yzx+19.19);
	return fract((v.x+v.y)*v.z);
}

// The wet grain is locked to the floor. A 3.30-unit tile matches three strides.
float field(vec2 p,float cells) {
	p *= cells/3.30;
	vec2 i = floor(p);
	vec2 f = fract(p);
	i.y = mod(i.y,cells);
	vec2 up = vec2(i.x,mod(i.y+1.,cells));
	f = f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),
			mix(hash(up),hash(up+vec2(1.,0.)),f.x),f.y);
}

void vertex() {
	ground = VERTEX.xz+vec2(0.,1.65);
	local = ground-vec2(0.,travel);
	lip = 0.;
	if (!exposed) {
		float d = length(local*vec2(1.19,.95));
		float front = exp(-pow(abs((d-.56)*5.),2.));
		lip = front*.112*crest;
		if (moving) {
			vec2 wake = local;
			wake.x -= .093*sin(local.y*3.95+flow*3.927);
			float keel = length(wake*vec2(1.7,1.03));
			lip += .061*(1.-smoothstep(.22,.98,keel));
			float v = abs(wake.x)-.55*sqrt(max(.0,.89-wake.y));
			lip += .078*exp(-v*v*97.)*(1.-smoothstep(.41,1.16,abs(wake.y)));
			lip += .03*(1.+sin(11.*wake.y+flow*7.854))*(1.-smoothstep(.25,.86,keel));
		}
		if (ripple>0.) {
			float r = d-.47-ripple*1.63;
			// Keep the crest outside the flanks as it spreads from the impact.
			lip += .091*exp(-abs(r)*13.)*smoothstep(.67,.89,d)*(1.-smoothstep(.10,.62,ripple));
		}
		VERTEX.y += lip+.019*field(ground,13.)+.007*field(ground,31.);
	}
}
void fragment() {
	float contact = length(local/vec2(.62,1.03));
	float shade = (1.-smoothstep(.51,1.12,contact))*(1.-dead);
	if (exposed) {
		ALBEDO = vec3(.012,.014,.021);
		ALPHA = .86*shade;
	} else {
		float a = field(ground,9.);
		float b = field(ground+vec2(.17*a),23.);
		float c = field(ground+vec2(.067*b,.04*a),57.);
		vec2 p = ground;
		if (moving) p.y = 0.;
		float edge = 1.29-length(p*vec2(1.12,.86))+.57*(a-.5)+.17*(b-.5)+.061*(c-.5);
		float d = length(local*vec2(1.19,.95));
		float current = .0;
		if (ripple>0.) {
			float dist = d-.47-ripple*1.63+.053*(a-.5);
			current = cos(dist*38.)*exp(-abs(dist)*6.)*(1.-smoothstep(.16,.83,ripple));
		}
		if (moving) current += .21*cos(19.*d-flow*7.854)*(1.-smoothstep(.55,1.15,d));
		float strand = 1.-smoothstep(.014,.085,abs(.66*b+.34*c-.49+.09*current));
		float rim = exp(-pow(abs(edge-.048)*19.,2.));
		float swirl = .5+.5*sin(13.*d-3.927*flow+2.9*a);
		vec3 sludge = mix(vec3(.153,.087,.16),vec3(.119,.291,.218),.57*a+.43*b);
		sludge = mix(sludge,vec3(.28,.39,.18),strand*(.16+.20*swirl));
		sludge += vec3(.34,.46,.17)*rim*(.22+.51*strand);
		sludge += vec3(.28,.38,.17)*max(0.,.41*current+lip*2.2);
		float h = .034*a+.024*b+.011*c+.018*rim+.012*current+.016*swirl+lip;
		vec2 slope = vec2(dFdx(h),dFdy(h))/max(vec2(.0001),fwidth(ground));
		float shine = smoothstep(.09,.59,dot(slope,vec2(.41,.76)));
		sludge += vec3(.39,.49,.55)*shine*(.42+.61*swirl);
		sludge *= 1.-.61*shade*(1.-crest);
		ALBEDO = mix(sludge,vec3(.071,.044,.038)+.31*sludge,dry*.91);
		// A thin film over the armour lets the silhouette travel below the surface.
		float veil = moving ? .46*(1.-smoothstep(.34,.76,contact)) : 0.;
		ALPHA = smoothstep(-.027,.017,edge)*(1.-veil);
	}
}
