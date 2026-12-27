shader_type spatial;
render_mode blend_mix, depth_draw_never, unshaded, cull_disabled, shadows_disabled;
void vertex(){
	vec3 center = (MODELVIEW_MATRIX * vec4(0.,0.,0.,1.)).xyz;
	vec2 size = vec2(length(MODELVIEW_MATRIX[0].xyz),length(MODELVIEW_MATRIX[1].xyz));
	POSITION = PROJECTION_MATRIX * vec4(center + vec3(VERTEX.xy*size,0.),1.);
}
void fragment(){
	vec2 p = UV*2.-1.;
	float n = sin(12.*p.x+3.*cos(6.*p.y))*cos(10.*p.y+1.6*sin(8.*p.x));
	float falloff = max(0.,1.-dot(p,p)+.14*n);
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a*falloff*falloff;
}
