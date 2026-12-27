shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
varying flat vec4 puff;

void vertex() {
	puff = INSTANCE_CUSTOM;
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float scale_xy = length(MODELVIEW_MATRIX[0].xyz);
	// Each ball of dust is anchored in the same world space as the wreck.
	// Face the camera without changing its projected diameter on orbit.
	POSITION = PROJECTION_MATRIX*vec4(center+VERTEX*scale_xy,1.);
}
void fragment() {
	float age = puff.y;
	float heat = puff.z;
	vec2 p = UV*2.-1.;
	float a = puff.x+age*1.4;
	vec2 q = mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)))*p;
	vec2 uv = q*.23+vec2(.43,.51)+.143*vec2(sin(puff.x),cos(puff.x))+vec2(.07,.13)*age;
	float f = texture(turbulence,uv).r;
	float n = .73*f+.27*texture(turbulence,uv*2.3+age*.14).r;
	float body = 1.-dot(p,p)+.9*(n-.61);
	float density = smoothstep(.01,.64,body);
	vec3 ash = mix(vec3(.045,.055,.073),vec3(.31,.345,.395),clamp(n-.42*p.y,0.,1.));
	if(heat<0.) ash = mix(ash,vec3(.64,.53,.41),.48);
	float fire = smoothstep(.07,.83,heat*1.53+n*.84+body*.29-.95);
	vec3 flame = mix(vec3(.70,.10,.016),vec3(1.65,.55,.025),smoothstep(.12,.79,fire));
	flame = mix(flame,vec3(1.85,1.54,.72),smoothstep(.71,.99,fire));
	ALBEDO = mix(ash,flame,fire);
	ALPHA = density*puff.w;
}
