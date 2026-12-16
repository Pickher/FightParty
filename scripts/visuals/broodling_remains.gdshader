shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform sampler2D shell : source_color, filter_linear_mipmap;
uniform float age;
uniform float phase;
uniform int kind;
varying vec3 tissue;
varying float random_plate;

vec3 rotate_axis(vec3 v, vec3 axis, float a) {
	float c = cos(a);
	return c*v + sin(a)*cross(axis,v) + (1.-c)*axis*dot(v,axis);
}

void vertex() {
	tissue = VERTEX;
	random_plate = 0.;
	if (kind == 0) {
		// UV2 stores the same pivot at every corner of a plate. The skin
		// supplies the live pose, so the shell opens from the actual hit pose.
		vec2 p = UV2*2.-1.;
		float r = fract(dot(p,vec2(7.39,11.63)) + phase*.35);
		random_plate = r;
		vec3 pivot = vec3(p.x, .28+.053*sin(21.*p.x), p.y);
		vec2 dir = normalize(p + .156*vec2(cos(13.*r),sin(13.*r)));
		float t = max(0.,age-.028-.026*r);
		float speed = 1.13 + 2.25*r;
		float floor_y = .097;
		float flight = (speed + sqrt(speed*speed+42.*(pivot.y-floor_y)))/21.;
		float u = min(t,flight);
		float hop = clamp((t-flight)/.132,0.,1.);
		float h = pivot.y+speed*u-10.5*u*u+hop*(1.-hop)*.22;
		float travel = (.69+.64*fract(19.*r))*(1.-exp(-5.7*u))+.09*hop;
		vec3 axis = normalize(vec3(dir.y, .74-r, -dir.x));
		float spin = (u+.025*hop)*(6.1+10.*r);
		float fade = 1.-smoothstep(.42+.23*r,.82+.15*r,age);
		float swell = .13*smoothstep(0.,.035,age)*(1.-smoothstep(.035,.08,age));
		vec3 local = rotate_axis(VERTEX-pivot,axis,spin);
		VERTEX = pivot + vec3(dir.x*travel,h*fade-pivot.y,dir.y*travel)
				+ local*(fade*(1.-.27*smoothstep(0.,flight,u))) + swell*tissue;
		VERTEX.y = max(.005,VERTEX.y);
		NORMAL = rotate_axis(NORMAL,axis,spin);
	}
}

float hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
	vec2 f = fract(p);
	f = f*f*(3.-2.*f);
	vec2 i = floor(p);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
		mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}

void fragment() {
	vec3 color = texture(shell,UV).rgb;
	vec3 glow = vec3(0.);
	float gloss = .73;
	float light = OUTPUT_IS_SRGB ? .7484 : .52;
	if (kind == 0) {
		float torn = smoothstep(.025,.10,age);
		if (!FRONT_FACING) color = vec3(.38,.009,.043);
		color *= 1.-.33*torn;
		color = mix(color,vec3(.32,.012,.028),torn*(.09+.16*random_plate));
		glow = vec3(.91,.12,.021)*smoothstep(0.,.023,age)*(1.-smoothstep(.025,.088,age));
		gloss -= .3*torn;
	} else if (kind == 1) {
		vec2 p = tissue.xz + vec2(.37,.56)*tissue.y;
		float grain = noise2(82.*p)*.32 + noise2(p*24.)*.68;
		float pattern = noise2(p*8.+phase)*.67+grain*.33;
		// A heat front creeps from mandibles to tail. Only the cracks
		// remain incandescent after the outer skin turns to charcoal.
		float front = age - (.19-.13*tissue.z+.19*(pattern-.38));
		float burn = smoothstep(-.035,.076,front);
		float hot = smoothstep(-.085,.018,front)*(1.-smoothstep(.035,.19,front));
		float crack = 1.-smoothstep(.013,.05,abs(pattern-.476));
		float embers = crack*smoothstep(.0,.12,front)*(1.-smoothstep(.26,.66,front));
		color = mix(color, (.04+.14*grain)*vec3(.38,.34,.32)+color*.105,burn);
		light *= 1.-burn;
		glow = vec3(1.6,.255,.008)*(hot*(.65+.7*grain)+.88*embers);
		glow += vec3(.56,.56,.083)*pow(hot*pattern,2.);
		gloss = mix(.45,.97,burn);
		if (pattern+.145*tissue.y < -.1+1.28*smoothstep(.91,1.44,age)) discard;
	} else {
		float dry = smoothstep(.08,.66,age);
		float gray = dot(color, vec3(.28,.58,.14));
		color = mix(color, gray*vec3(.64,.47,.34),dry);
		gloss += .25*dry;
		light *= 1.-.68*dry;
	}
	ALBEDO = color*(OUTPUT_IS_SRGB ? .5926 : .31);
	EMISSION = color*light+glow;
	ROUGHNESS = gloss;
	SPECULAR = .4;
}
