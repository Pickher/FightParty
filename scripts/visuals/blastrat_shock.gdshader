shader_type spatial;
render_mode cull_disabled;

uniform float age;
varying float glow;
varying float tear;
varying float tint;

void vertex() {
	if (UV2.x<.005) {
		// The ruptured bladder catches a brief flash, blisters and opens.
		vec3 d = VERTEX;
		float noise = sin(7.*d.x+4.*d.y+age*21.)*cos(8.*d.z-5.*d.y);
		float fold = sin(13.*d.z+8.*d.x+age*10.)*cos(6.*d.y+10.*d.x);
		float r = .53+.36*smoothstep(0.,.058,age)-.52*smoothstep(.07,.17,age);
		VERTEX *= vec3(1.,.84,1.)*r*(1.+.22*noise+.155*fold);
		VERTEX.y += .64-age*1.7;
		NORMAL = d;
		glow = .78*(1.-smoothstep(.032,.125,age))+.14*noise;
		tint = .41+.21*fold;
		tear = min(VERTEX.y-.02,1.+.53*noise+.47*fold-2.*smoothstep(.015,.128,age));
	} else {
		float seed = UV2.x;
		float alt = UV2.y;
		float t = max(0.,age-.028*alt);
		float u = UV.x;
		vec3 radial = VERTEX;
		vec3 side = vec3(-radial.z,0.,radial.x);
		vec3 up = vec3(0.,1.,0.);
		float reach = .30+(1.12+.94*alt)*(1.-exp(-9.*t));
		float speed = mix(-1.5,8.9,seed);
		float s = mix(.07+.85*smoothstep(.034,.34,t),1.,u);
		float h = .64+speed*t*s-15.5*t*t;
		float arc = (.08+.13*alt)*sin(PI*u)*smoothstep(.0,.17,t);
		float bend = (alt-.5)*.69*s*s+sin(seed*26.+9.*t+5.*s)*.079;
		vec3 path = radial*s*reach+side*bend+up*(h+arc);
		vec3 along = normalize(radial*reach+up*(speed*t+cos(PI*u)*arc*3.14));
		vec3 plane = cross(side,along);
		float twist = UV.y*TAU;
		float bulb = exp(-pow(abs(u-.928)*13.,2.));
		float wide = .142+.025*sin(22.*u+32.*age)+.042*sin(8.*u+16.*alt);
		wide *= (.92+.73*alt)*(1.-.93*u)*(1.-smoothstep(.09,.236+.09*alt,t));
		wide += .063*bulb*(.8+alt*.42);
		wide += .027+.015*sin(28.*u+6.28*alt);
		wide *= (1.-smoothstep(.937,1.,u))*smoothstep(0.,.1,u);
		wide *= 1.-smoothstep(.16,.31+seed*.251,t);
		float thickness = .28+.69*u;
		NORMAL = normalize(side*cos(twist)+plane*sin(twist)/thickness);
		VERTEX = path+wide*(side*cos(twist)+plane*thickness*sin(twist));
		tint = .31+.28*alt+.30*bulb;
		glow = .36*(1.-smoothstep(.045,.161,t))+.18*bulb+.016;
		tear = min(path.y-.025,wide-.005);
	}
}

void fragment() {
	if (tear<0.)discard;
	vec3 bile = mix(vec3(.063,.115,.006),vec3(.36,.52,.012),tint);
	float rim = pow(1.-clamp(abs(dot(NORMAL,VIEW)),0.,1.),2.);
	ALBEDO = bile;
	EMISSION = vec3(.83,1.,.05)*(max(0.,glow)+.17*rim);
	ROUGHNESS = .23;
	SPECULAR = .60;
}
