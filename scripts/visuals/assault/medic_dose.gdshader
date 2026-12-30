shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 delta_age;
varying flat float part;
varying flat float opacity;
varying vec2 coords;

void vertex() {
	part = VERTEX.z;
	coords = VERTEX.xy;
	vec3 p = MODELVIEW_MATRIX[3].xyz;
	vec3 span = mat3(MODELVIEW_MATRIX) * delta_age.xyz;
	float metre = length(MODELVIEW_MATRIX[0].xyz);
	float t = delta_age.w;
	float impact = t - .30;
	vec2 offset;
	float bias;
	if (part < .5) {
		float prime = smoothstep(.025,.12,t);
		opacity = prime * (1. - smoothstep(.12,.23,t));
		offset = coords * (.08+.15*prime);
		bias = .13;
	} else if (part < 1.5) {
		// Shorten the streak at close range. Even at zero separation there
		// is a round pulse, with no division by the projected distance.
		float u = clamp((t-.12)/.18,0.,1.);
		float d = length(span.xy);
		vec2 dir = d > .00001 ? span.xy/d : vec2(1.,0.);
		float reach = min(.34,.14*d/max(metre,.00001));
		p += span * u;
		offset = dir * (coords.x*.15 + min(0.,coords.x)*reach);
		offset += vec2(-dir.y,dir.x) * coords.y*.15;
		opacity = smoothstep(.105,.13,t) * (1. - smoothstep(.30,.34,t));
		bias = mix(.13,.59,u);
	} else if (part < 2.5) {
		p += span;
		float spread = smoothstep(0.,.26,impact);
		offset = coords * (.22+.36*spread);
		opacity = smoothstep(-.012,.014,impact) * (1.-smoothstep(.04,.30,impact));
		bias = .59;
	} else {
		p += span;
		float i = part-3.;
		float seed = fract(i*.618+.17);
		float u = clamp((impact-.075*seed)/(.46+.085*seed),0.,1.);
		float angle = 2.4*i + .58*u;
		vec2 radial = vec2(cos(angle),sin(angle));
		offset = radial * (.10+(.17+.11*seed)*smoothstep(0.,.56,u));
		offset.y += u*(.39+.25*seed);
		offset += coords * vec2(.073,.105) * (.92+.24*seed);
		opacity = smoothstep(0.,.11,u)*(1.-smoothstep(.38,1.,u));
		bias = .59;
	}
	// Collapse inactive quads, leaving only the current phase to shade.
	p.xy += metre * offset * step(.0001,opacity);
	p.z += metre * bias;
	POSITION = PROJECTION_MATRIX * vec4(p,1.);
}

void fragment() {
	vec2 q = abs(coords);
	float radius = length(q);
	float halo = 1. - smoothstep(.0,1.,radius);
	float core;
	if (part < .5) {
		core = 1.-smoothstep(.05,.39,radius);
	} else if (part < 1.5) {
		core = 1.-smoothstep(.11,.46,radius);
	} else if (part < 2.5) {
		float ring = 1.-smoothstep(.015,.10,abs(radius-.73));
		core = .67*(1.-smoothstep(.0,.5,radius))+.26*ring;
		halo += .53*ring;
	} else {
		core = 1.-smoothstep(.18,.62,q.x+q.y);
	}
	ALBEDO = vec3(1.,.44,.028)*halo + vec3(1.,.94,.61)*core;
	ALPHA = opacity;
}
