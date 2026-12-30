shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 delta_tick;
uniform float strength;
varying flat float part;
varying vec2 coords;

void vertex() {
	part = VERTEX.z;
	coords = VERTEX.xy;
	vec3 p = MODELVIEW_MATRIX[3].xyz;
	vec3 span = mat3(MODELVIEW_MATRIX) * delta_tick.xyz;
	float metre = length(MODELVIEW_MATRIX[0].xyz);
	if (part < .5) {
		vec2 side = vec2(-span.y,span.x) / max(length(span.xy), .00001);
		p += span * (.5 + .5 * coords.x);
		p.xy += side * coords.y * metre * .105;
	} else if (part < 1.5) {
		p.xy += coords * metre * .17;
		p.z += metre * .055;
	} else {
		p += span;
		p.xy += coords * metre * .33;
		// Keep the glyph just above the armour at the contact point.
		p.z += metre * .82;
	}
	POSITION = PROJECTION_MATRIX * vec4(p,1.);
}

const vec3 AQUA = vec3(.025,.89,.60);
const vec3 ICE = vec3(.76,1.,.98);

void fragment() {
	float t = delta_tick.w;
	vec2 d = abs(coords);
	vec2 aa = min(fwidth(coords) * .55,vec2(.46));
	vec3 light;
	if (part < .5) {
		float u = .5 + .5 * coords.x;
		// Let the travelling pulse pass beyond both ends before wrapping.
		float pulse = 1. - smoothstep(.0,.18,abs(u - (1.36*t - .18)));
		float wave = .5 + .5*cos(6.2831853 * (2.*u - t));
		float radius = .105 + .115*pulse;
		float edge = max(.065,aa.y);
		float core = 1. - smoothstep(radius-edge,radius+edge,d.y);
		float sheath = 1. - smoothstep(.0,.64+.14*wave+.22*pulse,d.y);
		light = ICE * core * (.73+.27*pulse) + AQUA * sheath * (.45+.13*wave+.29*pulse);
	} else {
		float r = length(coords);
		float bloom = 1. - smoothstep(0.,1.,r);
		if (part < 1.5) {
			float emit = 1. - smoothstep(.0,.13,abs(t-.13));
			light = AQUA*bloom*bloom + ICE*(.65+.35*emit)*(1.-smoothstep(.07,.32,r));
		} else {
			// Carry the impact through the tick boundary as a fading ripple.
			float age = fract(t+.24);
			float rise = smoothstep(.0,.10,age);
			float hit = rise * (1. - smoothstep(.10,.49,age));
			float edge = max(.016,max(aa.x,aa.y));
			float ring = 1. - smoothstep(.012,.056+edge,abs(r-(.52+.38*age)));
			float cross_sdf = max(min(d.x,d.y)-.086,max(d.x,d.y)-.305);
			float mark = 1. - smoothstep(-edge,edge,cross_sdf);
			light = AQUA*(bloom*bloom*(.58+.40*hit)+ring*rise*(1.-age)*.59) + ICE*mark*.82;
		}
	}
	ALBEDO = light;
	ALPHA = strength;
}
