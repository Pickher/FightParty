shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;
varying vec4 phase;
void vertex() {
	phase=INSTANCE_CUSTOM;
	// Camera-facing quads. The foot of a flame follows its animated bone.
	vec3 size=vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),1.);
	MODELVIEW_MATRIX=mat4(vec4(size.x,0.,0.,0.),vec4(0.,size.y,0.,0.),
		vec4(0.,0.,1.,0.),VIEW_MATRIX*MODEL_MATRIX[3]);
}
float hash(vec2 p) {
	vec3 q=fract(p.xyx*vec3(.1031,.103,.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise(vec2 p) {
	vec2 a=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash(a),hash(a+vec2(1,0)),f.x),
	           mix(hash(a+vec2(0,1)),hash(a+vec2(1,1)),f.x),f.y);
}
void fragment() {
	vec2 xy=vec2(UV.x*2.-1.,1.-UV.y);
	float t=phase.x;
	vec2 stream=vec2(xy.x*2.2+phase.y*10.,xy.y*3.5-t*6.);
	float n=noise(stream)*.6+noise(stream*2.3+2.)*.27+noise(stream*5.4)*.13;
	if (phase.z<.5){
		float x=abs(xy.x+(n-.5)*.9*xy.y+sin(t*13.+phase.y*5.)*.21*xy.y);
		float m=1.-length(vec2(x*1.13,(xy.y-.2)*1.1))+(n-.64)*1.24;
		float fade=smoothstep(.0,.175,xy.y)*(1.-smoothstep(.64,.99,xy.y));
		vec3 outer=vec3(.90,.084,.006);
		vec3 hot=mix(vec3(1.,.42,.012),vec3(1.,.99,.66),smoothstep(.49,.89,m));
		ALBEDO=mix(outer,hot,smoothstep(.07,.54,m));
		ALPHA=fade*smoothstep(.055,.25,m)*phase.w*(1.-smoothstep(.73,1.,abs(xy.x)));
	} else {
		float r=length(2.*UV-1.);
		ALBEDO=mix(vec3(.05,.046,.063),vec3(.28,.27,.27),n);
		ALPHA=phase.w*(1.-smoothstep(.16,1.,r))*smoothstep(.16,.68,n);
	}
}
