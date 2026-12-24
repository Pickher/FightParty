shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D finish : filter_linear_mipmap;
uniform float charge;
uniform float clock;
uniform float pulse;
uniform float age = -1.;
const vec2 CENTER = vec2(-.01, -.135);
varying vec3 local;
varying float burn;

vec3 spin(vec3 v, vec3 axis, float a) {
	return v*cos(a) + sin(a)*cross(axis,v) + axis*dot(v,axis)*(1.-cos(a));
}

void vertex() {
	local = VERTEX;
	local.xz -= CENTER;
	burn = 0.;
	if (age >= 0.) {
		// The deck shares UV2 pivots across each plate. Free satellites
		// sit off the three crown axes and break orbit on their own bones.
		vec2 p = UV2*2.-1.-CENTER;
		float radius = length(p);
		vec2 dir = p / max(.001, radius);
		float alignment = max(dir.y, abs(dir.x)*.8660254 - .5*dir.y);
		bool satellite = radius > .64 && alignment < .995;
		float seed = fract(dot(p, vec2(4.717, 11.325)) + .33);
		float t = max(0., age - .35 - .095*seed);
		float spread = 1.-exp(-2.8*t);
		bool core = radius < .1;
		burn = smoothstep(.78 + seed*.35, 1.38 + seed*.45, age);
		if (!satellite) {
			vec3 pivot = vec3(p.x, .055, p.y);
			vec3 axis = normalize(vec3(-dir.y, seed-.5, dir.x));
			float angle = (1.1 + .85*seed)*t * (seed < .5 ? -1. : 1.);
			float size = core ? 1.-smoothstep(.23,.47,age) : 1.-.46*burn;
			vec3 drift = vec3(dir.x, 0., dir.y)*(.31+.23*seed)*spread;
			drift.y = (.21+.41*seed)*t - (.91+.52*seed)*t*t;
			VERTEX = pivot + spin(local - pivot, axis, angle)*size + drift;
			VERTEX.xz += CENTER;
			NORMAL = spin(NORMAL,axis,angle);
			TANGENT = spin(TANGENT,axis,angle);
			BINORMAL = spin(BINORMAL,axis,angle);
		}
	}
}

void fragment() {
	vec3 color = texture(paint,UV).rgb;
	vec3 orm = texture(finish,UV).rgb;
	vec2 p = local.xz;
	float r = length(p);
	float crystal = smoothstep(.035, .18, color.b-color.r);
	if (!FRONT_FACING) color *= vec3(.28,.18,.15);
	vec3 cyan = vec3(.07,.59,1.25);
	float glow = .51+.18*pulse+.32*charge;
	float ring = sin(28.*r-3.*clock);
	vec3 light = .115*color;
	if (crystal > .0) {
		float a = atan(p.y,p.x);
		float arc = pow(.5+.5*cos(3.*a+clock*2.+ring),3.);
		float energy = .34 + .46*arc + .12*ring + 1.25*(1.-smoothstep(.03,.21,r));
		color = mix(color,vec3(.03,.17,.45),crystal*.78);
		light += crystal*(cyan*glow*energy + vec3(.13,.28,.33)*charge);
	}
	// An outward ripple across the gold ribs links the core and cloak field.
	float ribs = smoothstep(.9,.98,cos(6.*atan(p.y,p.x)));
	float stream = smoothstep(.28,.99,sin(18.*r+18.*clock));
	light += cyan*(.075+.14*pulse)*smoothstep(.91,1.,ring);
	light += cyan*charge*(.076+.49*ribs)*stream*smoothstep(.12,.23,r);
	if (age >= 0.) {
		float noise = fract(52.982 * fract(dot(FRAGCOORD.xy,vec2(.06711056,.00583715))));
		if (burn > noise) discard;
		vec2 uv = p + .013*sin(p.yx*57.) + .005*sin(p.yx*177.);
		float fissure = min(abs(uv.x), abs(abs(uv.x)*.5-.866*abs(uv.y)));
		fissure = min(fissure, abs(length(uv)-.226));
		float cracks = 1.-smoothstep(.002,.018,fissure);
		float flare = smoothstep(.31,.384,age)*(1.-smoothstep(.395,.68,age));
		float heat = smoothstep(.08,.33,age) * (1.-smoothstep(.54,1.28,age));
		light *= 1.-smoothstep(.34,.62,age);
		light += mix(cyan,vec3(1.64,.44,.063),smoothstep(.37,.60,age))*cracks*heat*1.6;
		light += flare*vec3(.14,.29,.52)*(1.-.67*smoothstep(.08,1.05,r));
		color *= 1.-.88*smoothstep(.42,.93,age);
	}
	ALBEDO = color*.87;
	ROUGHNESS = clamp(orm.g*.61+.19,.27,.76);
	METALLIC = min(orm.b*.65,.65);
	NORMAL_MAP = texture(relief,UV).rgb;
	NORMAL_MAP_DEPTH = .89;
	EMISSION = light;
}
