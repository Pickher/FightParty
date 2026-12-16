shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;

varying float offset;

void vertex() {
	// Each flame rises from a different point on the dying animal.
	vec2 extent = vec2(length(MODELVIEW_MATRIX[0].xyz),length(MODELVIEW_MATRIX[1].xyz));
	MODELVIEW_MATRIX = mat4(vec4(extent.x,0.,0.,0.),vec4(0.,extent.y,0.,0.),
		vec4(0.,0.,1.,0.),MODELVIEW_MATRIX[3]);
	offset = float(INSTANCE_ID)*2.39996;
}

float hash(vec2 p) {
	vec3 q = fract(p.xyx*vec3(.1031,.1030,.0973));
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
	float clock = COLOR.r*5.;
	vec2 p = vec2(UV.x*2.-1.,1.-UV.y);
	vec2 flow = vec2(3.*p.x,4.*p.y-clock*2.6) + offset;
	float curls = noise2(flow+noise2(flow*.51))*.64 + noise2(flow*2.3)*.25 + noise2(flow*4.6)*.11;
	if (COLOR.g > .5) {
		float edge = length(vec2(p.x,2.*p.y-1.))+.36*(curls-.5);
		ALBEDO = mix(vec3(.015,.012,.019),vec3(.29,.285,.32),curls*.85);
		ALPHA = COLOR.a*(1.-smoothstep(.07,.93,edge))*(.4+curls*.57);
	} else {
		float x = p.x + .33*p.y*sin(p.y*6.-2.8*clock+offset) + .46*(curls-.5);
		float rise = max(0.,p.y-.31);
		float flame = 1.-length(vec2(x*(1.22+.99*p.y),rise*1.66))+.91*(curls-.53);
		float base = length(vec2(x*1.03,(p.y-.32)*3.5)) + .29*(.53-curls);
		float heat = smoothstep(.12,.78,flame);
		vec3 glow = mix(vec3(.98,.13,.006),vec3(1.5,.42,.015),heat);
		glow += vec3(.9,.72,.21)*smoothstep(.53,.85,flame);
		ALBEDO = glow;
		ALPHA = COLOR.a*smoothstep(-.056,.31,flame)*(1.-smoothstep(.14,.98,base)*(1.-smoothstep(.21,.37,p.y)))
				*(1.-smoothstep(.75,1.,p.y))*(1.-smoothstep(.78,.99,abs(p.x)));
	}
}
