shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;

// Keep grains and registration marks fixed in world space as the creature crawls.
uniform vec2 focus;
varying vec2 ground;

float hash(vec2 p) {
	vec3 a = fract(p.xyx * vec3(.1031, .1030, .0973));
	a += dot(a, a.yzx + 33.33);
	return fract((a.x + a.y) * a.z);
}

// Three 1.10-unit strides return to the same pattern on a looping take.
float noise_at(vec2 p, float cells) {
	p *= cells / 3.30;
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f *= f * (3.0 - 2.0 * f);
	cell.y = mod(cell.y, cells);
	vec2 next_row = vec2(cell.x, mod(cell.y + 1., cells));
	return mix(mix(hash(cell), hash(cell + vec2(1., 0.)), f.x),
			mix(hash(next_row), hash(next_row + vec2(1., 0.)), f.x), f.y);
}

void vertex() {
	ground = VERTEX.xz;
}

void fragment() {
	vec2 p = ground;
	vec2 delta = p - focus + vec2(.12, .52);
	float spot = exp(-.20 * dot(delta,delta));
	vec3 stone = mix(vec3(.055,.086,.106),vec3(.204,.283,.317),spot);
	float grain = .43 * noise_at(p, 13.) + .32 * noise_at(p, 56.) + .25 * noise_at(p, 350.);
	stone *= .83 + .34 * grain;
	p /= 1.10;
	vec2 grid = abs(fract(p + .5) - .5);
	vec2 line = 1. - smoothstep(vec2(.0), fwidth(p) + .001, grid);
	stone -= .022 * max(line.x, line.y);
	stone += .058 * max(line.x,line.y) * (1. - smoothstep(.008,.026,max(grid.x,grid.y)));
	vec2 screen = (SCREEN_UV - .5) * vec2(1.22,1.4);
	stone *= max(.24,1. - .91 * dot(screen,screen));
	ALBEDO = stone * .45;
	EMISSION = stone * .55;
}

// The warm key contributes only its shadow, preserving the ground's cool value.
void light() {
	if (LIGHT_IS_DIRECTIONAL && LIGHT_COLOR.r > LIGHT_COLOR.b) {
		DIFFUSE_LIGHT += vec3(ATTENUATION);
	}
}
