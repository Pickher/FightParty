shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled;

uniform sampler3D field : repeat_enable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float age;
uniform float fade;
varying vec3 entry;

void vertex() {
	entry = VERTEX;
}

// Integrate density along the viewing ray in cloud space. Stop on solid
// geometry, leaving the insect legible against the back half of the mist.
void fragment() {
	vec3 ndc = vec3(SCREEN_UV,textureLod(scene_depth,SCREEN_UV,0.).r);
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		ndc = ndc*2.-1.;
	#else
		ndc.xy = ndc.xy*2.-1.;
	#endif
	vec4 surface = INV_PROJECTION_MATRIX*vec4(ndc,1.);
	vec3 ray = -normalize((inverse(VIEW_MATRIX*MODEL_MATRIX)*vec4(VIEW,0.)).xyz);
	vec3 far_faces = (vec3(1.2,1.3,1.2)-sign(ray)*entry)/max(abs(ray),vec3(1e-6));
	float travel = (VERTEX.z-surface.z/surface.w)/(VIEW.z*length(MODEL_MATRIX[0].xyz));
	travel = min(travel,min(far_faces.x,min(far_faces.y,far_faces.z)));
	float launch = 1.-pow(max(0.,1.-age*1.7),3.);
	float mix_in = smoothstep(.12,.67,age);
	float hue = exp(-age*3.2);
	float stride = travel/16.;
	vec4 fog = vec4(0.);
	for (int i=0;i<16;i++) {
		vec3 p = entry+ray*((float(i)+.5)*stride);
		p.y += .11*(fade-1.);
		float r = length(p.xz);
		float edge = length(vec2(r,p.y*1.14));
		if (edge>1.19) continue;
		// Twist different heights against one another. The fine sample
		// travels through the large curls to keep the billows evolving.
		vec3 q = p*.60;
		q.xz += vec2(q.z,-q.x)*(.51*p.y+.15*sin(age*1.7));
		q.y -= age*.13;
		float flow = textureLod(field,q+vec3(age*.07,.0,.0),0.).r-.5;
		float fine = textureLod(field,q*1.87+vec3(-age*.12,.04*age,0.)+flow*.38,0.).r-.5;
		float n = flow+fine*.48;
		float jet = length(vec3(abs(p.x)-(.25+.32*launch),p.y,p.z-.10));
		float start = (jet-.55*launch)/(.12+.2*launch);
		float body = (edge-.79)/.29;
		float envelope = 1.-smoothstep(-.42,1.,mix(start,body,mix_in)-n*1.75);
		float curl = smoothstep(-.12,.28,n);
		float density = envelope*(.08+1.90*curl*curl)*mix(.31,1.,smoothstep(.23,.87,r));
		float extinction = 1.-exp(-stride*density*(1.5+2.*hue)*fade*smoothstep(0.,.10,age));
		vec3 color = mix(vec3(.072,.265,.064),vec3(.74,.98,.119),clamp(.83*curl+.32*p.y+.30*hue,0.,1.));
		fog += (1.-fog.a)*extinction*vec4(color,1.);
	}
	// A faint ring of residue projected at ground level marks the radius
	// even when the airborne cloud is viewed from above.
	float floor_dist = (-1.289-entry.y)/min(-1e-6,ray.y);
	if (floor_dist>0. && floor_dist<travel) {
		vec3 floor_p = entry+ray*floor_dist;
		float r = length(floor_p.xz);
		float fleck = textureLod(field,vec3(floor_p.xz*.89,age*.07),0.).r;
		float band = 1.-smoothstep(.0,.028,abs(r-1.+.026*(fleck-.5)));
		float shade = 1.-smoothstep(.72,1.,r);
		vec4 soil = vec4(vec3(.12,.21,.063)*shade*.24,.24*shade);
		soil += vec4(.52,.78,.1,1.)*(band*.52*fleck);
		fog += (1.-fog.a)*soil*fade*smoothstep(.0,.16,age);
	}
	ALBEDO = fog.rgb/max(fog.a,.0001);
	ALPHA = fog.a;
}
