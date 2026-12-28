shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform float wet;
uniform float radius;
uniform float life;
uniform float collapse;
uniform float step_wave;
varying vec2 point;

void vertex() {
	point = VERTEX.xz;
}
void fragment() {
	vec2 p = point;
	if (wet > 1.5) {
		// Short impact wave, then an irregular skirt of splattered acid.
		float a = atan(p.y,p.x);
		float d = length(p);
		float wave = radius*(1.-pow(1.-clamp(life/.41,0.,1.),3.));
		float fingers = pow(.5+.5*sin(15.*a+1.1*sin(24.*a)),4.);
		float rim = .99+.42*fingers+.13*cos(7.*a);
		float splash = 1.-smoothstep(rim-.07,rim,d);
		float halo = exp(-abs(d-wave)*18.)*(1.-smoothstep(.21,.60,life));
		float grain = sin(27.*d-4.*life+3.*sin(9.*a))*.5+.5;
		ALBEDO = mix(vec3(.051,.21,.015),vec3(.44,.83,.036),grain*.52+fingers*.21)
			+ vec3(.52,.93,.18)*halo;
		ALPHA = max(halo,splash*(1.-smoothstep(wave-.06,wave+.06,d))*.87)
			*(1.-smoothstep(1.15,2.23,life));
	} else if (wet > .5) {
		// The splash opens out quickly. Capillary fingers thin toward the rim.
		float a = atan(p.y, p.x);
		float radial = length(p);
		float arms = .5+.28*sin(a*9.+1.2)+.22*cos(a*13.+4.5*radial);
		float d = radial / (.87+.13*sin(a*5.)+.36*pow(arms,4.));
		float edge = .125+.61*(1.-pow(1.-clamp(life/.22,0.,1.),3.));
		float ripple = exp(-pow(abs((d-edge*.83)*24.),2.));
		float curl = sin(d*33.+3.*arms-14.*life)*.5+.5;
		vec3 acid = mix(vec3(.043,.19,.056),vec3(.51,.83,.08),ripple*.67+curl*.27);
		ALBEDO = acid + vec3(.24,.42,.12)*exp(-life*8.);
		ALPHA = (1.-smoothstep(edge-.02,edge+.01,d))*(1.-smoothstep(1.80,2.26,life))*.94;
	} else {
		float d = length((p+vec2(0.,.19))/vec2(.78,.86+.185*step_wave));
		float under = length((p-vec2(.68,.24))/vec2(.79,.60));
		ALBEDO = vec3(.006,.007,.017);
		ALPHA = .88*max(1.-smoothstep(.45,1.14,d),collapse*(1.-smoothstep(.35,1.06,under)));
	}
}
