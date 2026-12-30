shader_type spatial;

// Local +Z is the exposed lens. The same iris, slit and muscle wrap stay
// attached to the sphere as it tumbles away from the crown.
varying vec3 local;
varying float submerged;

void vertex() {
	local = VERTEX;
	submerged = INSTANCE_CUSTOM.x;
}

void fragment() {
	vec3 p = normalize(local);
	float a = atan(p.y,p.x);
	float r = length(p.xy);
	float rib = sin(12.*a+5.*p.z+sin(27.*a));
	float iris = smoothstep(.51,.80,p.z+.033*rib);
	float wrap = smoothstep(.13,.37,.52-p.z+.13*rib);
	float rim = smoothstep(.38,.56,p.z)*(1.-iris);
	float slit = length(vec2(p.x*9.4,p.y*1.64));
	float pupil = 1.-smoothstep(.74,1.14,slit+.23*abs(p.y));
	float ray = sin(6.*a+.27*sin(19.*r+a));
	float veins = (1.-smoothstep(.04,.29,abs(ray)))*smoothstep(.17,.35,r);
	float core = 1.-smoothstep(.205,.845,r);
	float fiber = pow(.5+.5*cos(23.*a+3.*p.z+rib),4.);
	vec3 shell = mix(vec3(.28,.24,.026),vec3(.099,.024,.056),wrap);
	shell += wrap*(fiber+.31*rib)*vec3(.13,.043,.058);
	vec3 lens = mix(vec3(.235,.198,.026),vec3(.58,.59,.026),core);
	lens += (fiber-.5)*vec3(.068,.063,.012);
	lens = mix(lens,vec3(.042,.023,.015),pupil);
	ALBEDO = mix(shell,lens,iris)*(1.-.72*rim);
	ROUGHNESS = mix(.23,.39,wrap);
	EMISSION = vec3(1.,.97,.078)*iris*(1.-pupil)*(.047+.38*core+.31*veins);
	EMISSION *= 1.-submerged;
}
