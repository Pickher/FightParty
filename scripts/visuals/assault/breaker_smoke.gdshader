shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
varying flat vec4 cloud;
void vertex(){
	cloud = INSTANCE_CUSTOM;
	float r = length(MODELVIEW_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * vec4(MODELVIEW_MATRIX[3].xyz + r*VERTEX,1.);
}
void fragment(){
	vec2 p = UV*2.-1.;
	float t = cloud.y;
	float spin = cloud.x + 1.6*t;
	vec2 q = mat2(vec2(cos(spin),sin(spin)),vec2(-sin(spin),cos(spin))) * p;
	vec2 coord = q*.23 + vec2(.13*cloud.x,.44+cloud.x*.117+t*.18);
	float n = texture(noise_map,coord).r*.69 + texture(noise_map,coord*2.17+vec2(.0,t*.43)).r*.31;
	float weight = 1.-dot(p,p)+.97*(n-.54);
	float density = smoothstep(.01,.79,weight);
	vec3 body = mix(vec3(.29,.34,.39),vec3(.99,.97,.90),clamp(.28+.74*n-.23*p.y-.37*t,0.,1.));
	ALBEDO = mix(body, vec3(1.25,.67,.26), cloud.z*.57);
	ALPHA = density*cloud.w;
}
