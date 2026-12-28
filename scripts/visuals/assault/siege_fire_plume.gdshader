shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying flat vec4 particle;

void vertex() {
	particle = INSTANCE_CUSTOM;
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float width = length(MODELVIEW_MATRIX[0].xyz);
	vec3 rise = MODELVIEW_MATRIX[1].xyz;
	if (particle.z > .5) {
		center.xy += VERTEX.xy * width;
	} else {
		// Project the wind into the current view. Even in a top-down
		// camera the hot core retains enough thickness to be visible.
		float y = VERTEX.y+.31;
		center.xy += vec2(VERTEX.x*width,0.);
		center.xy += vec2(rise.x,max(rise.y,length(rise)*.42))*y;
		center.z += rise.z * y * .64;
	}
	POSITION = PROJECTION_MATRIX*vec4(center,1.);
}
void fragment() {
	float age = particle.x;
	float seed = particle.y;
	vec2 p = vec2(2.*UV.x-1.,1.-UV.y);
	vec2 offset = fract(vec2(.38197,.735)*seed);
	if (particle.z > .5) {
		vec2 q = UV*2.-1.;
		float a = seed+age*1.15;
		vec2 st = mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)))*q*.22 + offset;
		float n = texture(grain,st + vec2(0.,age*.14)).r;
		float density = 1.-dot(q,q)+.86*(n-.62);
		ALBEDO = mix(vec3(.046,.032,.025),vec3(.285,.266,.253),n*.65+.35*p.y);
		ALPHA = particle.w * smoothstep(.04,.69,density);
	} else {
		// Two upward-flowing octaves break the tip into separate tongues.
		vec2 st = vec2(p.x*.155,p.y*.39-age*1.04)+offset;
		float n = texture(grain,st).r;
		float f = texture(grain,st*2.37+vec2(.03,age*.54)).r;
		float x = p.x + p.y*(n-.5)*1.22 + .155*sin(age*13.+seed)*p.y;
		float d = 1.-length(vec2(x*1.21,(p.y-.235)*1.26))
			+(n-.57)*.91+(f-.57)*.65-p.y*.20;
		vec3 rim = mix(vec3(.84,.048,.006),vec3(1.54,.43,.024),smoothstep(.055,.49,d));
		ALBEDO = mix(rim,vec3(1.74,1.38,.52),smoothstep(.46,.86,d));
		float fade = smoothstep(.015,.182,p.y)*(1.-smoothstep(.77,.992,p.y));
		ALPHA = particle.w * fade * (1.-smoothstep(.73,.995,abs(p.x))) * smoothstep(.022,.28,d);
	}
}
