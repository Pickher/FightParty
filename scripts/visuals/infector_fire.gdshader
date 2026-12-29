shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float age;
varying float seed;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx)*.1031);
	p3 += dot(p3,p3.yzx+33.33);
	return fract((p3.x+p3.y)*p3.z);
}
float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
		mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}
void vertex() {
	seed = float(INSTANCE_ID)*5.319;
	// Keep the plumes readable from either of the preview's orthographic angles.
	MODELVIEW_MATRIX = mat4(vec4(length(MODEL_MATRIX[0].xyz),0.,0.,0.),
		vec4(0.,length(MODEL_MATRIX[1].xyz),0.,0.), vec4(0.,0.,1.,0.),MODELVIEW_MATRIX[3]);
}
void fragment() {
	float y = 1.-UV.y;
	float x = UV.x-.5;
	float fade = smoothstep(1.51+.32*sin(seed),3.18,age);
	vec2 p = vec2(3.2*x+seed,3.8*y-age*3.4);
	float eddy = value_noise(p*.78+vec2(.7*age,0.))-.5;
	p.x += eddy*1.7;
	float n = value_noise(p)*.5+value_noise(p*2.33)*.32+value_noise(p*5.17)*.18;
	float edge = abs(x+eddy*.4*y)*1.86;
	float fuel = 1.09-y*1.04-edge+(n-.52)*1.74-fade*.92;
	float base = smoothstep(.05,.24,y)*(1.-smoothstep(.73,.98,y));
	base *= 1.-smoothstep(.27,.5,abs(x));
	float flame = smoothstep(.09,.25,fuel)*base*(1.-fade);
	float soot = smoothstep(.08,.58,.64-edge+1.6*(n-.52))*base*
		(.14+.34*fade)*(1.-smoothstep(2.71,4.12,age));
	vec3 tint = mix(vec3(.87,.105,.012),vec3(1.,.51,.039),smoothstep(.16,.55,fuel));
	tint = mix(tint,vec3(1.,.93,.47),smoothstep(.52,.92,fuel));
	ALBEDO = mix(vec3(.133,.124,.125)+.16*n,tint,smoothstep(.0,.62,flame));
	ALPHA = max(soot,flame*.87);
}
