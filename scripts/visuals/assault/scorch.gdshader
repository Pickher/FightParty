shader_type spatial;
render_mode cull_disabled;
uniform sampler2D original : source_color, filter_linear_mipmap;
uniform float dissolve = 0.;
uniform bool clean = false;
uniform bool acid = false;
uniform float progress : hint_range(0.,1.);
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
void fragment(){
	vec3 base=texture(original,UV).rgb;
	float field=noise(UV*25.)*.51+noise(UV*67.)*.27+noise(UV*147.)*.17+noise(UV*295.)*.05;
	float fine=noise(UV*445.);
	float p=progress;
	if (dissolve > 0. && field < dissolve * 1.04) discard;
	if (clean) {
		ALBEDO = base;
		ROUGHNESS = .6;
	} else if (acid) {
		float spread=smoothstep(.025,.74,p);
		float d=field-.86*spread+.115;
		float edge=exp(-abs(d)*25.)*spread;
		float etched=1.-smoothstep(-.05,.055,d);
		vec3 rust=vec3(.078,.128,.063)*(.34+fine*.72)+base*vec3(.28,.44,.31);
		ALBEDO=mix(base,rust,etched);
		EMISSION=vec3(.30,1.,.035)*(edge*1.12+etched*max(0.,fine-.84))*(1.-.78*smoothstep(.51,1.,p));
		METALLIC=.15;
		ROUGHNESS=.44+.38*etched;
	} else {
		float d=field-1.3*smoothstep(.03,.92,p)+.19;
		float mask=1.-smoothstep(-.078,.067,d);
		vec3 carbon=vec3(.026,.024,.023)*(.36+fine*.75)+base*.043;
		ALBEDO=mix(base,carbon,mask);
		float seams=exp(-abs(d)*16.)+.33*mask*smoothstep(.73,.93,fine);
		EMISSION=vec3(1.,.209,.014)*seams*(1.-smoothstep(.74,1.,p));
		METALLIC=.09;
		ROUGHNESS=.54+.37*mask;
	}
}
